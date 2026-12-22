import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import 'accounts.dart';
import 'cast/cast.dart' as cast;
import 'library.dart';
import 'platform/platform.dart' as platform;

enum Repeat { off, all, one }

/// Reproductor: cola propia (para pedir un token vigente en cada canción),
/// aleatorio y repetir.
/// Android y Windows: streaming desde Drive con el token de la cuenta.
/// Web: el navegador no puede mandar el token al reproductor, así que primero
/// descarga la canción completa y después la reproduce.
class PlayerController extends ChangeNotifier {
  final Library library;
  final AudioPlayer _player = AudioPlayer();
  final _rnd = Random();

  List<Track> _queue = [];
  List<int> _order = []; // orden de reproducción (índices de _queue)
  int _pos = -1;
  int _seq = 0; // para descartar cargas viejas si se cambia de canción rápido
  String? _blobUrl;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlaybackEvent>? _eventSub;
  DateTime _loadedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _retried = false; // un reintento con acceso nuevo si falla la conexión
  bool _local = false; // la canción actual suena desde una descarga

  // Transmitir: con un dispositivo conectado, la música suena allá y la app
  // solo manda las órdenes (y le sirve el audio por la WiFi).
  cast.RemoteSession? _remote;
  Timer? _remoteTimer;
  cast.RemoteStatus _rs = cast.RemoteStatus.idle;
  final _remotePos = StreamController<Duration>.broadcast();
  late final Stream<Duration> _remotePosStream = _remotePos.stream;
  int _finishedSeq = -1; // carga cuyo final ya se atendió
  bool _remoteWant = false; // se pidió que suene en el dispositivo
  bool connecting = false;

  /// Volumen del dispositivo al que se transmite (0 a 1; null sin transmitir o
  /// si no se pudo leer). Lo usan la hoja de transmisión y las teclas de volumen
  /// de Android (vía el servicio de audio).
  final castVolume = ValueNotifier<double?>(null);
  double? _volTarget; // último volumen pedido, todavía sin mandar
  bool _volSending = false;
  DateTime _volChangedAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _volPoll = 0;

  /// Duraciones ya conocidas (sonaron en este equipo o se midieron): los parlantes
  /// UPnP como Sonos a veces no la informan y sin ella no se puede mover la barra.
  final Map<String, Duration> _durs = {};
  String _dk(Track t) => '${t.account.email}/${t.item.id}';

  /// Desde qué pantalla se dio reproducir (carpeta, lista, álbum…): ahí se señala lo que suena.
  String? source;

  /// Lo que suena y desde dónde. Avisa solo cuando cambia (no con cada avance), para que
  /// las listas no se redibujen de más.
  final nowPlaying = ValueNotifier<({String? source, String track})?>(null);

  @override
  void notifyListeners() {
    final t = current;
    nowPlaying.value = t == null ? null : (source: source, track: t.key);
    super.notifyListeners();
  }

  /// [t] es la canción actual y se dio reproducir desde [from].
  bool isPlayingFrom(String from, Track t) =>
      source == from && current?.key == t.key;

  bool shuffle = false;
  Repeat repeat = Repeat.off;
  bool loading = false;
  String? error;

  PlayerController(this.library) {
    _stateSub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        _onCompleted();
      }
      notifyListeners();
    });
    _durSub = _player.durationStream.listen((d) {
      final t = current;
      if (d != null && d > Duration.zero && t != null && !casting) _durs[_dk(t)] = d;
      notifyListeners();
    });
    // Error de conexión a mitad de canción (por ejemplo, acceso vencido):
    // se vuelve a cargar una vez, con acceso nuevo, desde el mismo punto.
    _eventSub = _player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace _) {
      if (current == null || loading) return;
      if (!_retried) {
        _retried = true;
        _load(at: _player.position);
      } else {
        error = 'Se cortó la conexión con Drive: $e';
        notifyListeners();
      }
    });
  }

  /// El reproductor de audio (lo usa el servicio de segundo plano de Android).
  AudioPlayer get audio => _player;

  /// Hay una canción después de la actual (o se repite la cola).
  bool get hasNext => _pos < _order.length - 1 || repeat == Repeat.all;

  Track? get current =>
      (_pos >= 0 && _pos < _order.length) ? _queue[_order[_pos]] : null;
  bool get playing => casting
      ? (_rs.state == cast.RemoteState.playing ||
          (_remoteWant && _rs.state == cast.RemoteState.loading))
      : _player.playing;
  Duration? get duration {
    if (!casting) return _player.duration;
    final d = _rs.duration;
    if (d != null && d > Duration.zero) return d;
    final t = current;
    return t == null ? null : _durs[_dk(t)];
  }
  Duration get position => casting ? _rs.position : _player.position;
  Stream<Duration> get positionStream => casting ? _remotePosStream : _player.positionStream;

  /// Hay un dispositivo conectado (Chromecast, Nest, Sonos…).
  bool get casting => _remote != null;
  cast.CastDevice? get castDevice => _remote?.device;
  cast.RemoteSession? get castSession => _remote;

  /// Pasa la reproducción al dispositivo [d] desde el mismo punto.
  Future<void> startCasting(cast.CastDevice d) async {
    if (connecting) return;
    connecting = true;
    error = null;
    notifyListeners();
    try {
      final old = _remote;
      if (old != null) {
        _remote = null;
        _remoteTimer?.cancel();
        await old.close().catchError((Object _) {});
      }
      final s = await cast.connectCastDevice(d);
      final wasPlaying = _player.playing;
      final at = _player.position;
      await _player.pause();
      _remote = s;
      _rs = cast.RemoteStatus(cast.RemoteState.paused, at, _player.duration);
      _remoteTimer = Timer.periodic(const Duration(seconds: 1), (_) => _pollRemote());
      connecting = false;
      refreshCastVolume();
      notifyListeners();
      if (current != null) await _load(at: at, play: wasPlaying);
    } catch (e) {
      connecting = false;
      error = 'No se pudo conectar con ${d.name}: $e';
      notifyListeners();
    }
  }

  /// Deja de transmitir; la canción sigue en este equipo desde el mismo punto (en pausa).
  Future<void> stopCasting() async {
    final s = _remote;
    if (s == null) return;
    final at = _rs.position;
    _remote = null;
    _remoteTimer?.cancel();
    _remoteWant = false;
    _rs = cast.RemoteStatus.idle;
    castVolume.value = null;
    _volTarget = null;
    notifyListeners();
    await s.close().catchError((Object _) {});
    if (current != null) await _load(at: at, play: false);
  }

  Future<void> _pollRemote() async {
    final s = _remote;
    if (s == null) return;
    final st = await s.status();
    if (_remote != s) return;
    _rs = st;
    _remotePos.add(st.position);
    // Cada 5 s se relee el volumen, por si se cambió desde el parlante o su app.
    if (++_volPoll % 5 == 0) refreshCastVolume();
    if (st.state == cast.RemoteState.finished && _finishedSeq != _seq && !loading) {
      _finishedSeq = _seq;
      _remoteWant = false;
      notifyListeners();
      await _onCompleted();
      return;
    }
    if (st.state == cast.RemoteState.error) {
      // Conexión perdida: se deja de transmitir y se avisa.
      final msg = st.error ?? 'Se perdió la conexión con ${s.device.name}';
      await stopCasting();
      error = msg;
    }
    notifyListeners();
  }

  /// Lee el volumen del dispositivo (salvo que se esté cambiando ahora).
  Future<void> refreshCastVolume() async {
    final s = _remote;
    if (s == null || _volSending || _volTarget != null) return;
    if (DateTime.now().difference(_volChangedAt) < const Duration(seconds: 3)) return;
    try {
      final v = await s.volume();
      if (_remote == s && v != null && !_volSending && _volTarget == null) {
        castVolume.value = v.clamp(0.0, 1.0);
      }
    } catch (_) {}
  }

  /// Cambia el volumen del dispositivo. Se muestra al instante y se manda
  /// de a un pedido por vez (siempre el último valor), para no saturar el parlante.
  void setCastVolume(double v) {
    if (_remote == null) return;
    v = v.clamp(0.0, 1.0);
    castVolume.value = v;
    _volTarget = v;
    _volChangedAt = DateTime.now();
    if (!_volSending) _sendVolume();
  }

  /// Sube o baja el volumen un paso (teclas de volumen de Android).
  Future<void> stepCastVolume(int direction, {double step = 0.05}) async {
    if (_remote == null || direction == 0) return;
    var base = castVolume.value;
    if (base == null) {
      await refreshCastVolume();
      base = castVolume.value ?? 0.5;
    }
    setCastVolume(base + direction * step);
  }

  Future<void> _sendVolume() async {
    _volSending = true;
    try {
      while (_volTarget != null) {
        final s = _remote;
        final v = _volTarget!;
        _volTarget = null;
        if (s == null) break;
        await s.setVolume(v).catchError((Object _) {});
      }
    } finally {
      _volSending = false;
      _volChangedAt = DateTime.now();
    }
  }

  /// Audio y tapa de la canción [t], para que los pida el dispositivo.
  Future<(String, String?)> _castUrls(Track t) {
    final name = t.item.name;
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 ? name.substring(dot + 1).toLowerCase() : 'mp3';
    final cover = t.hasCover ? library.tags.coverUri(t.item.id) : null;
    final src = cast.MediaSource(
      localPath: library.playablePath(t),
      remote: () async {
        final token = await library.store.tokenFor(t.account);
        return (
          Uri.parse('https://www.googleapis.com/drive/v3/files/${t.item.id}'
              '?alt=media&supportsAllDrives=true'),
          {'Authorization': 'Bearer $token'}
        );
      },
      mime: castMime(t.item.mime, ext),
      ext: ext,
      coverPath: cover != null && cover.scheme == 'file' ? cover.toFilePath() : null,
    );
    return cast.serveForCast(src, _remote!.device);
  }
  int get queuePosition => _pos;

  /// La cola en el orden en que va a sonar.
  List<Track> get upcoming => [for (final i in _order) _queue[i]];

  /// Reproduce [tracks] empezando por [start].
  /// Con aleatorio activado, empieza por [start] y el resto se mezcla.
  /// [source]: pantalla desde la que se pidió.
  Future<void> playList(List<Track> tracks, int start, {String? source}) async {
    if (tracks.isEmpty) return;
    this.source = source;
    _queue = List.of(tracks);
    final first = start.clamp(0, tracks.length - 1);
    if (shuffle) {
      final rest = [for (var i = 0; i < _queue.length; i++) if (i != first) i]..shuffle(_rnd);
      _order = [first, ...rest];
      _pos = 0;
    } else {
      _order = [for (var i = 0; i < _queue.length; i++) i];
      _pos = first;
    }
    await _load();
  }

  /// Toda la lista en orden aleatorio.
  Future<void> playShuffled(List<Track> tracks, {String? source}) async {
    if (tracks.isEmpty) return;
    this.source = source;
    shuffle = true;
    _queue = List.of(tracks);
    _order = [for (var i = 0; i < _queue.length; i++) i]..shuffle(_rnd);
    _pos = 0;
    await _load();
  }

  /// Suma [tracks] al final de la cola (si no hay nada en la cola, empieza a reproducirlas).
  int addToQueue(List<Track> tracks, {String? source}) {
    if (tracks.isEmpty) return 0;
    if (current == null) {
      unawaited(playList(tracks, 0, source: source));
      return tracks.length;
    }
    final from = _queue.length;
    _queue.addAll(tracks);
    _order.addAll([for (var i = from; i < _queue.length; i++) i]);
    notifyListeners();
    return tracks.length;
  }

  Future<void> playAt(int orderPosition) async {
    if (orderPosition < 0 || orderPosition >= _order.length) return;
    _pos = orderPosition;
    await _load();
  }

  Future<void> togglePlay() => playing ? pause() : resume();

  Future<void> pause() async {
    final r = _remote;
    if (r != null) {
      _remoteWant = false;
      await _remoteCall(r.pause);
      _rs = cast.RemoteStatus(cast.RemoteState.paused, _rs.position, _rs.duration);
      notifyListeners();
      return;
    }
    await _player.pause();
    notifyListeners();
  }

  Future<void> _remoteCall(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> resume() async {
    if (current == null) return;
    final r = _remote;
    if (r != null) {
      final st = _rs.state;
      if (st == cast.RemoteState.idle || st == cast.RemoteState.finished ||
          st == cast.RemoteState.error) {
        await _load(at: st == cast.RemoteState.finished ? Duration.zero : _rs.position);
        return;
      }
      _remoteWant = true;
      await _remoteCall(r.play);
      notifyListeners();
      return;
    }
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    // Sin fuente cargada, o cargada hace mucho (el acceso a Drive dura ~1 hora):
    // se vuelve a cargar con acceso nuevo desde el mismo punto.
    final stale = !kIsWeb &&
        !_local &&
        DateTime.now().difference(_loadedAt) > const Duration(minutes: 45);
    if (_player.processingState == ProcessingState.idle || stale) {
      await _load(at: _player.position);
      return;
    }
    unawaited(_player.play());
    notifyListeners();
  }

  Future<void> next({bool auto = false}) async {
    if (_order.isEmpty) return;
    if (_pos < _order.length - 1) {
      _pos++;
    } else if (repeat == Repeat.all) {
      if (shuffle) _order.shuffle(_rnd);
      _pos = 0;
    } else {
      if (auto) {
        if (_remote == null) {
          await _player.pause();
          await _player.seek(Duration.zero);
        }
        notifyListeners();
      }
      return;
    }
    await _load();
  }

  Future<void> previous() async {
    if (_order.isEmpty) return;
    if (position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    if (_pos > 0) {
      _pos--;
    } else if (repeat == Repeat.all) {
      _pos = _order.length - 1;
    } else {
      await seek(Duration.zero);
      return;
    }
    await _load();
  }

  /// Mide la duración abriendo (sin reproducir) el mismo audio que se manda al parlante.
  Future<void> _measure(Track t, String url) async {
    final probe = AudioPlayer();
    try {
      final d = await probe.setUrl(url).timeout(const Duration(seconds: 20));
      if (d != null && d > Duration.zero) {
        _durs[_dk(t)] = d;
        notifyListeners();
      }
    } catch (_) {
      // Sin duración: la barra queda quieta, pero los botones de ±10 s siguen andando.
    } finally {
      unawaited(probe.dispose());
    }
  }

  /// Adelanta o atrasa [delta] (negativo = atrás), dentro de la canción.
  Future<void> skipBy(Duration delta) async {
    var to = position + delta;
    if (to < Duration.zero) to = Duration.zero;
    final d = duration;
    if (d != null && to > d) to = d - const Duration(seconds: 1);
    await seek(to);
  }

  Future<void> seek(Duration d) async {
    final r = _remote;
    if (r != null) {
      _rs = cast.RemoteStatus(_rs.state, d, _rs.duration);
      _remotePos.add(d);
      await _remoteCall(() => r.seek(d));
      return;
    }
    await _player.seek(d);
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    if (_order.isNotEmpty && _pos >= 0) {
      final cur = _order[_pos];
      if (shuffle) {
        final rest = [for (var i = 0; i < _queue.length; i++) if (i != cur) i]..shuffle(_rnd);
        _order = [cur, ...rest];
        _pos = 0;
      } else {
        _order = [for (var i = 0; i < _queue.length; i++) i];
        _pos = cur;
      }
    }
    notifyListeners();
  }

  void cycleRepeat() {
    repeat = Repeat.values[(repeat.index + 1) % Repeat.values.length];
    notifyListeners();
  }

  Future<void> stop() async {
    _seq++;
    final r = _remote;
    if (r != null) {
      _remoteWant = false;
      await r.stop().catchError((Object _) {});
    }
    await _player.stop();
    _queue = [];
    _order = [];
    _pos = -1;
    loading = false;
    error = null;
    _freeBlob();
    notifyListeners();
  }

  Future<void> _onCompleted() async {
    if (repeat == Repeat.one) {
      if (_remote != null) {
        await _load();
        return;
      }
      await _player.seek(Duration.zero);
      unawaited(_player.play());
      return;
    }
    await next(auto: true);
  }

  void _freeBlob() {
    final b = _blobUrl;
    if (b != null) platform.revokeBlobUrl(b);
    _blobUrl = null;
  }

  Future<void> _load({Duration? at, bool play = true}) async {
    final t = current;
    if (t == null) return;
    final seq = ++_seq;
    if (at == null) _retried = false;
    loading = true;
    error = null;
    notifyListeners();
    final r = _remote;
    if (r != null) {
      try {
        await _player.pause();
        final (url, cover) = await _castUrls(t);
        if (seq != _seq) return;
        _remoteWant = true;
        _rs = cast.RemoteStatus(cast.RemoteState.loading, at ?? Duration.zero, null);
        await r.load(
            cast.RemoteMedia(
              url: url,
              mime: castMime(t.item.mime, url.substring(url.lastIndexOf('.') + 1)),
              title: t.title,
              artist: t.artist,
              album: t.album,
              coverUrl: cover,
              duration: _durs[_dk(t)],
            ),
            at: at);
        if (seq != _seq) return;
        if (_durs[_dk(t)] == null) unawaited(_measure(t, url));
        if (!play) {
          _remoteWant = false;
          await r.pause().catchError((Object _) {});
        }
        loading = false;
        notifyListeners();
      } catch (e) {
        if (seq != _seq) return;
        loading = false;
        _remoteWant = false;
        error = e is NeedsReconnect
            ? '${t.account.title}: hay que volver a conectar la cuenta'
            : 'No se pudo transmitir "${t.title}": $e';
        notifyListeners();
      }
      return;
    }
    try {
      // Sin stop(): así el servicio de segundo plano no se corta entre canciones.
      await _player.pause();
      // Descargada: suena el archivo del equipo (no hace falta conexión).
      final local = kIsWeb ? null : library.playablePath(t);
      if (local != null) {
        await _player.setAudioSource(AudioSource.file(local), initialPosition: at);
        if (seq != _seq) return;
        _local = true;
        _loadedAt = DateTime.now();
        loading = false;
        notifyListeners();
        if (play) unawaited(_player.play());
        return;
      }
      _local = false;
      final token = await library.store.tokenFor(t.account);
      if (seq != _seq) return;
      final url = Uri.parse(
          'https://www.googleapis.com/drive/v3/files/${t.item.id}?alt=media&supportsAllDrives=true');
      if (kIsWeb) {
        final res = await http.get(url, headers: {'Authorization': 'Bearer $token'});
        if (seq != _seq) return;
        if (res.statusCode == 401) throw NeedsReconnect();
        if (res.statusCode != 200) throw Exception('Drive respondió ${res.statusCode}');
        _freeBlob();
        final blob = platform.blobUrl(res.bodyBytes, t.item.mime);
        _blobUrl = blob;
        await _player.setAudioSource(AudioSource.uri(Uri.parse(blob)), initialPosition: at);
      } else {
        await _player.setAudioSource(
            AudioSource.uri(url, headers: {'Authorization': 'Bearer $token'}),
            initialPosition: at);
      }
      if (seq != _seq) return;
      _loadedAt = DateTime.now();
      loading = false;
      notifyListeners();
      if (play) unawaited(_player.play());
    } catch (e) {
      if (seq != _seq) return;
      loading = false;
      error = e is NeedsReconnect
          ? '${t.account.title}: hay que volver a conectar la cuenta'
          : 'No se pudo reproducir "${t.title}": $e';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _durSub?.cancel();
    _eventSub?.cancel();
    _remoteTimer?.cancel();
    _remote?.close();
    _remotePos.close();
    castVolume.dispose();
    nowPlaying.dispose();
    _player.dispose();
    _freeBlob();
    super.dispose();
  }
}

/// Tipo de audio que entienden Chromecast y Sonos (Drive a veces no lo sabe).
String castMime(String driveMime, String ext) {
  if (driveMime.startsWith('audio/') && driveMime != 'audio/x-m4a') return driveMime;
  return switch (ext) {
    'mp3' => 'audio/mpeg',
    'm4a' || 'mp4' || 'aac' => 'audio/mp4',
    'flac' => 'audio/flac',
    'ogg' || 'oga' || 'opus' => 'audio/ogg',
    'wav' => 'audio/wav',
    'webm' => 'audio/webm',
    _ => driveMime.isEmpty ? 'audio/mpeg' : driveMime,
  };
}
