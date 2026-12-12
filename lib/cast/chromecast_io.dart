import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'cast_common.dart';

/// Google Cast (Chromecast, Google Nest, TV con Chromecast) usando el
/// «Receptor de medios predeterminado» de Google. Protocolo CASTV2:
/// conexión TLS al puerto 8009 con mensajes protobuf que llevan JSON.
class ChromecastSession implements RemoteSession {
  @override
  final CastDevice device;
  final SecureSocket _sock;
  final _buf = BytesBuilder(copy: false);
  final _waiting = <int, Completer<Map<String, dynamic>>>{};
  final _receiverStatus = StreamController<Map<String, dynamic>>.broadcast();
  Timer? _ping;
  int _req = 1;
  bool _closed = false;
  String? _error;

  String? _transportId;
  String? _sessionId;
  int? _mediaSessionId;

  // Último estado recibido del dispositivo (la posición avanza sola mientras suena).
  RemoteState _state = RemoteState.idle;
  double _pos = 0;
  double? _dur;
  DateTime _at = DateTime.now();
  DateTime _lastAsk = DateTime.fromMillisecondsSinceEpoch(0);
  double? _volume;
  bool _loading = false;

  static const _nsConn = 'urn:x-cast:com.google.cast.tp.connection';
  static const _nsBeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const _nsRecv = 'urn:x-cast:com.google.cast.receiver';
  static const _nsMedia = 'urn:x-cast:com.google.cast.media';
  static const _appId = 'CC1AD845'; // receptor de medios predeterminado
  static const _sender = 'sender-0';

  ChromecastSession._(this.device, this._sock);

  static Future<ChromecastSession> connect(CastDevice d) async {
    final s = await SecureSocket.connect(d.host, d.port,
        onBadCertificate: (_) => true, // el certificado del Chromecast es propio
        timeout: const Duration(seconds: 6));
    final c = ChromecastSession._(d, s);
    s.listen(c._onData, onError: (Object e) => c._fail('$e'), onDone: () => c._fail(null));
    c._send(_nsConn, 'receiver-0', {'type': 'CONNECT'});
    c._ping = Timer.periodic(const Duration(seconds: 5), (_) {
      c._send(_nsBeat, 'receiver-0', {'type': 'PING'});
    });
    try {
      await c._ensureApp();
    } catch (_) {
      await c.close();
      rethrow;
    }
    return c;
  }

  void _fail(String? e) {
    if (_closed) return;
    _closed = true;
    _error = e == null ? 'Se cortó la conexión con ${device.name}' : 'Conexión con ${device.name}: $e';
    _state = RemoteState.error;
    _ping?.cancel();
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.completeError(Exception(_error));
    }
    _waiting.clear();
  }

  // ---------- Mensajes ----------

  void _send(String ns, String dest, Map<String, dynamic> payload) {
    if (_closed) return;
    final msg = _encode(_sender, dest, ns, jsonEncode(payload));
    final len = ByteData(4)..setUint32(0, msg.length);
    _sock.add(len.buffer.asUint8List());
    _sock.add(msg);
  }

  Future<Map<String, dynamic>> _ask(String ns, String dest, Map<String, dynamic> payload,
      {Duration timeout = const Duration(seconds: 10)}) {
    if (_closed) return Future.error(Exception(_error ?? 'Sin conexión'));
    final id = _req++;
    final c = Completer<Map<String, dynamic>>();
    _waiting[id] = c;
    _send(ns, dest, {...payload, 'requestId': id});
    return c.future.timeout(timeout, onTimeout: () {
      _waiting.remove(id);
      throw TimeoutException('${device.name} no respondió');
    });
  }

  void _onData(Uint8List data) {
    _buf.add(data);
    var bytes = _buf.takeBytes();
    var o = 0;
    while (bytes.length - o >= 4) {
      final len = ByteData.sublistView(bytes, o, o + 4).getUint32(0);
      if (bytes.length - o - 4 < len) break;
      final msg = _decode(Uint8List.sublistView(bytes, o + 4, o + 4 + len));
      o += 4 + len;
      if (msg != null) _onMessage(msg.$1, msg.$2, msg.$3);
    }
    if (o < bytes.length) _buf.add(Uint8List.fromList(bytes.sublist(o)));
  }

  void _onMessage(String ns, String source, String json) {
    Map<String, dynamic> p;
    try {
      p = jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final type = p['type'];
    if (ns == _nsBeat && type == 'PING') {
      _send(_nsBeat, source, {'type': 'PONG'});
      return;
    }
    if (ns == _nsConn && type == 'CLOSE') {
      if (source == _transportId) {
        // Otra app tomó el dispositivo (o lo apagaron desde el control remoto).
        _transportId = null;
        _mediaSessionId = null;
        _state = RemoteState.idle;
      }
      return;
    }
    if (ns == _nsRecv && type == 'RECEIVER_STATUS') {
      final vol = (p['status'] as Map?)?['volume'] as Map?;
      final lvl = vol?['level'];
      if (lvl is num) _volume = lvl.toDouble();
      _receiverStatus.add(p);
    }
    if (ns == _nsMedia && type == 'MEDIA_STATUS') _applyMedia(p);
    if (ns == _nsMedia && (type == 'LOAD_FAILED' || type == 'LOAD_CANCELLED' || type == 'INVALID_REQUEST')) {
      _state = RemoteState.error;
      _error = '${device.name} no pudo abrir la canción ($type)';
    }
    final id = p['requestId'];
    if (id is int && id != 0) _waiting.remove(id)?.complete(p);
  }

  void _applyMedia(Map<String, dynamic> p) {
    final list = p['status'] as List?;
    if (list == null || list.isEmpty) {
      // Sin canción cargada: si estábamos sonando, terminó.
      if (!_loading && _mediaSessionId != null && _state == RemoteState.playing) {
        _state = RemoteState.finished;
      }
      return;
    }
    final s = list.first as Map;
    _mediaSessionId = s['mediaSessionId'] as int? ?? _mediaSessionId;
    final t = s['currentTime'];
    if (t is num) {
      _pos = t.toDouble();
      _at = DateTime.now();
    }
    final d = (s['media'] as Map?)?['duration'];
    if (d is num && d > 0) _dur = d.toDouble();
    switch (s['playerState']) {
      case 'PLAYING':
        _state = RemoteState.playing;
        _loading = false;
      case 'PAUSED':
        _state = RemoteState.paused;
        _loading = false;
      case 'BUFFERING':
        _state = RemoteState.loading;
      case 'IDLE':
        if (_loading) break;
        final r = s['idleReason'];
        if (r == 'FINISHED') {
          _state = RemoteState.finished;
        } else if (r == 'ERROR') {
          _state = RemoteState.error;
          _error = '${device.name} no pudo reproducir la canción';
        } else {
          _state = RemoteState.idle;
        }
    }
  }

  /// Abre el receptor de medios en el dispositivo (o usa el que ya está abierto).
  Future<void> _ensureApp() async {
    if (_transportId != null) return;
    final st = await _ask(_nsRecv, 'receiver-0', {'type': 'GET_STATUS'});
    if (_takeApp(st)) return;
    final waitApp = _receiverStatus.stream
        .firstWhere(_takeApp)
        .timeout(const Duration(seconds: 25));
    _send(_nsRecv, 'receiver-0', {'type': 'LAUNCH', 'appId': _appId, 'requestId': _req++});
    try {
      await waitApp;
    } on TimeoutException {
      throw Exception('${device.name} no abrió el reproductor de Google Cast');
    } on StateError {
      throw Exception(_error ?? 'Se cortó la conexión con ${device.name}');
    }
  }

  bool _takeApp(Map<String, dynamic> st) {
    final apps = (st['status'] as Map?)?['applications'] as List?;
    if (apps == null) return false;
    for (final a in apps) {
      if (a is Map && a['appId'] == _appId && a['transportId'] != null) {
        _transportId = a['transportId'] as String;
        _sessionId = a['sessionId'] as String?;
        _send(_nsConn, _transportId!, {'type': 'CONNECT'});
        return true;
      }
    }
    return false;
  }

  // ---------- RemoteSession ----------

  @override
  Future<void> load(RemoteMedia m, {Duration? at}) async {
    await _ensureApp();
    _loading = true;
    _state = RemoteState.loading;
    _pos = (at?.inMilliseconds ?? 0) / 1000;
    _dur = null;
    _at = DateTime.now();
    _error = null;
    try {
      final r = await _ask(
          _nsMedia,
          _transportId!,
          {
            'type': 'LOAD',
            'sessionId': _sessionId,
            'autoplay': true,
            'currentTime': _pos,
            'media': {
              'contentId': m.url,
              'contentUrl': m.url,
              'streamType': 'BUFFERED',
              'contentType': m.mime,
              'metadata': {
                'metadataType': 3, // música
                'title': m.title,
                'artist': m.artist,
                'albumName': m.album,
                if (m.coverUrl != null)
                  'images': [
                    {'url': m.coverUrl}
                  ],
              },
            },
          },
          timeout: const Duration(seconds: 30));
      if (r['type'] != 'MEDIA_STATUS') {
        _loading = false;
        _state = RemoteState.error;
        throw Exception('${device.name} no pudo abrir la canción (${r['type']})');
      }
    } catch (_) {
      _loading = false;
      rethrow;
    }
  }

  Future<void> _media(String type, [Map<String, dynamic> extra = const {}]) async {
    final id = _mediaSessionId;
    final tr = _transportId;
    if (id == null || tr == null) return;
    await _ask(_nsMedia, tr, {'type': type, 'mediaSessionId': id, ...extra});
  }

  @override
  Future<void> play() => _media('PLAY');

  @override
  Future<void> pause() => _media('PAUSE');

  @override
  Future<void> seek(Duration d) => _media('SEEK', {'currentTime': d.inMilliseconds / 1000});

  @override
  Future<void> stop() async {
    await _media('STOP');
    _state = RemoteState.idle;
  }

  @override
  Future<RemoteStatus> status() async {
    if (_closed) return RemoteStatus(RemoteState.error, _position(), _durD(), _error);
    // Cada 3 s se pide el estado (además de los avisos que manda solo el dispositivo).
    final tr = _transportId;
    if (tr != null && DateTime.now().difference(_lastAsk) > const Duration(seconds: 3)) {
      _lastAsk = DateTime.now();
      unawaited(_ask(_nsMedia, tr, {'type': 'GET_STATUS'}).then((_) {}, onError: (Object _) {}));
    }
    return RemoteStatus(_state, _position(), _durD(), _state == RemoteState.error ? _error : null);
  }

  Duration _position() {
    var p = _pos;
    if (_state == RemoteState.playing) {
      p += DateTime.now().difference(_at).inMilliseconds / 1000;
    }
    if (_dur != null && p > _dur!) p = _dur!;
    return Duration(milliseconds: (p * 1000).round());
  }

  Duration? _durD() => _dur == null ? null : Duration(milliseconds: (_dur! * 1000).round());

  @override
  Future<double?> volume() async => _volume;

  @override
  Future<void> setVolume(double v) async {
    _volume = v.clamp(0.0, 1.0);
    _send(_nsRecv, 'receiver-0', {
      'type': 'SET_VOLUME',
      'volume': {'level': _volume},
      'requestId': _req++,
    });
  }

  @override
  Future<void> close() async {
    if (!_closed) {
      try {
        if (_sessionId != null) {
          _send(_nsRecv, 'receiver-0', {'type': 'STOP', 'sessionId': _sessionId, 'requestId': _req++});
        }
        if (_transportId != null) _send(_nsConn, _transportId!, {'type': 'CLOSE'});
        _send(_nsConn, 'receiver-0', {'type': 'CLOSE'});
        await _sock.flush();
      } catch (_) {}
    }
    _closed = true;
    _ping?.cancel();
    await _receiverStatus.close();
    try {
      await _sock.close();
    } catch (_) {}
    _sock.destroy();
  }
}

// ---------- protobuf de CastMessage (solo los campos que se usan) ----------

void _varint(BytesBuilder b, int v) {
  while (v >= 0x80) {
    b.addByte((v & 0x7F) | 0x80);
    v >>= 7;
  }
  b.addByte(v);
}

void _str(BytesBuilder b, int field, String s) {
  final bytes = utf8.encode(s);
  b.addByte((field << 3) | 2);
  _varint(b, bytes.length);
  b.add(bytes);
}

Uint8List _encode(String source, String dest, String ns, String json) {
  final b = BytesBuilder();
  b.add([0x08, 0x00]); // protocol_version = CASTV2_1_0
  _str(b, 2, source);
  _str(b, 3, dest);
  _str(b, 4, ns);
  b.add([0x28, 0x00]); // payload_type = STRING
  _str(b, 6, json);
  return b.toBytes();
}

/// (namespace, origen, json) o null si no es texto.
(String, String, String)? _decode(Uint8List d) {
  var o = 0;
  int readVar() {
    var r = 0, shift = 0;
    while (true) {
      final x = d[o++];
      r |= (x & 0x7F) << shift;
      if (x & 0x80 == 0) return r;
      shift += 7;
    }
  }

  String? ns, src, json;
  try {
    while (o < d.length) {
      final key = readVar();
      final field = key >> 3, wire = key & 7;
      if (wire == 0) {
        readVar();
      } else if (wire == 2) {
        final len = readVar();
        final bytes = Uint8List.sublistView(d, o, o + len);
        o += len;
        switch (field) {
          case 2:
            src = utf8.decode(bytes, allowMalformed: true);
          case 4:
            ns = utf8.decode(bytes, allowMalformed: true);
          case 6:
            json = utf8.decode(bytes, allowMalformed: true);
        }
      } else {
        return null;
      }
    }
  } catch (_) {
    return null;
  }
  if (ns == null || src == null || json == null) return null;
  return (ns, src, json);
}
