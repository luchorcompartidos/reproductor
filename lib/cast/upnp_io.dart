import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cast_common.dart';
import 'discovery_io.dart' show xmlUnescape;

/// Parlantes y TV con UPnP / DLNA (por ejemplo Sonos): control por SOAP
/// (AVTransport para reproducir y RenderingControl para el volumen).
class UpnpSession implements RemoteSession {
  @override
  final CastDevice device;
  final _client = http.Client();

  RemoteState _state = RemoteState.idle;
  Duration _pos = Duration.zero;
  Duration? _dur;
  bool _wantPlay = false; // la app pidió que suene
  bool _sawPlaying = false; // ya sonó desde la última carga
  bool _loading = false;
  Duration? _pendingSeek;
  String? _error;
  bool _busy = false;
  int _fails = 0; // consultas seguidas sin respuesta

  UpnpSession(this.device);

  static const _av = 'urn:schemas-upnp-org:service:AVTransport:1';
  static const _rc = 'urn:schemas-upnp-org:service:RenderingControl:1';

  static Future<UpnpSession> connect(CastDevice d) async {
    final s = UpnpSession(d);
    // Prueba de que responde.
    await s._soap(d.avControl!, _av, 'GetTransportInfo', {'InstanceID': '0'});
    return s;
  }

  /// Por si el dispositivo informó el control sin host (o quedó guardado así).
  Uri _abs(String url) {
    final u = Uri.parse(url);
    if (u.hasScheme && u.host.isNotEmpty) return u;
    return Uri(scheme: 'http', host: device.host, port: device.port).resolveUri(u);
  }

  Future<String> _soap(String url, String service, String action, Map<String, String> args) async {
    final body = StringBuffer()
      ..write('<?xml version="1.0" encoding="utf-8"?>')
      ..write('<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
          's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>')
      ..write('<u:$action xmlns:u="$service">');
    args.forEach((k, v) => body.write('<$k>${_esc(v)}</$k>'));
    body.write('</u:$action></s:Body></s:Envelope>');
    final res = await _client
        .post(_abs(url),
            headers: {
              'Content-Type': 'text/xml; charset="utf-8"',
              'SOAPACTION': '"$service#$action"',
            },
            body: utf8.encode(body.toString()))
        .timeout(const Duration(seconds: 8));
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (res.statusCode != 200) {
      final code = _val(text, 'errorCode');
      final desc = _val(text, 'errorDescription');
      throw Exception('${device.name} rechazó $action'
          '${code != null ? ' (error $code${desc != null ? ': $desc' : ''})' : ' (${res.statusCode})'}');
    }
    return text;
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String? _val(String xml, String tag) {
    final m = RegExp('<(?:\\w+:)?$tag(?:\\s[^>]*)?>([\\s\\S]*?)</(?:\\w+:)?$tag>').firstMatch(xml);
    return m == null ? null : xmlUnescape(m.group(1)!.trim());
  }

  static String _hms(Duration d) {
    final h = d.inHours, m = d.inMinutes.remainder(60), s = d.inSeconds.remainder(60);
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  static Duration? _parseHms(String? s) {
    if (s == null || s.isEmpty || s.startsWith('NOT')) return null;
    final p = s.split(':');
    if (p.length != 3) return null;
    final sec = double.tryParse(p[2]) ?? 0;
    return Duration(
        hours: int.tryParse(p[0]) ?? 0,
        minutes: int.tryParse(p[1]) ?? 0,
        milliseconds: (sec * 1000).round());
  }

  String _didl(RemoteMedia m) {
    final proto = 'http-get:*:${m.mime}:*';
    return '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
        '<item id="1" parentID="0" restricted="1">'
        '<dc:title>${_esc(m.title)}</dc:title>'
        '<dc:creator>${_esc(m.artist)}</dc:creator>'
        '<upnp:artist>${_esc(m.artist)}</upnp:artist>'
        '<upnp:album>${_esc(m.album)}</upnp:album>'
        '${m.coverUrl != null ? '<upnp:albumArtURI>${_esc(m.coverUrl!)}</upnp:albumArtURI>' : ''}'
        '<upnp:class>object.item.audioItem.musicTrack</upnp:class>'
        '<res protocolInfo="$proto"${m.duration != null ? ' duration="${_hms(m.duration!)}.000"' : ''}>${_esc(m.url)}</res>'
        '</item></DIDL-Lite>';
  }

  @override
  Future<void> load(RemoteMedia m, {Duration? at}) async {
    _loading = true;
    _sawPlaying = false;
    _wantPlay = true;
    _state = RemoteState.loading;
    _pos = at ?? Duration.zero;
    _dur = null;
    _error = null;
    _pendingSeek = (at != null && at > const Duration(seconds: 1)) ? at : null;
    try {
      // Algunos equipos no aceptan una canción nueva sin detener la anterior.
      try {
        await _soap(device.avControl!, _av, 'Stop', {'InstanceID': '0'});
      } catch (_) {}
      await _soap(device.avControl!, _av, 'SetAVTransportURI', {
        'InstanceID': '0',
        'CurrentURI': m.url,
        'CurrentURIMetaData': _didl(m),
      });
      await _soap(device.avControl!, _av, 'Play', {'InstanceID': '0', 'Speed': '1'});
    } catch (_) {
      _loading = false;
      _state = RemoteState.error;
      rethrow;
    }
  }

  @override
  Future<void> play() async {
    _wantPlay = true;
    await _soap(device.avControl!, _av, 'Play', {'InstanceID': '0', 'Speed': '1'});
  }

  @override
  Future<void> pause() async {
    _wantPlay = false;
    await _soap(device.avControl!, _av, 'Pause', {'InstanceID': '0'});
    _state = RemoteState.paused;
  }

  @override
  Future<void> seek(Duration d) async {
    _pos = d;
    await _soap(device.avControl!, _av, 'Seek',
        {'InstanceID': '0', 'Unit': 'REL_TIME', 'Target': _hms(d)});
  }

  @override
  Future<void> stop() async {
    _wantPlay = false;
    _loading = false;
    await _soap(device.avControl!, _av, 'Stop', {'InstanceID': '0'});
    _state = RemoteState.idle;
  }

  @override
  Future<RemoteStatus> status() async {
    if (_busy) return RemoteStatus(_state, _pos, _dur, _error);
    _busy = true;
    try {
      final ti = await _soap(device.avControl!, _av, 'GetTransportInfo', {'InstanceID': '0'});
      final pi = await _soap(device.avControl!, _av, 'GetPositionInfo', {'InstanceID': '0'});
      final st = _val(ti, 'CurrentTransportState') ?? '';
      _pos = _parseHms(_val(pi, 'RelTime')) ?? _pos;
      final d = _parseHms(_val(pi, 'TrackDuration'));
      if (d != null && d > Duration.zero) _dur = d;
      switch (st) {
        case 'PLAYING':
          _state = RemoteState.playing;
          _sawPlaying = true;
          _loading = false;
          final ps = _pendingSeek;
          if (ps != null) {
            _pendingSeek = null;
            unawaited(seek(ps).catchError((Object _) {}));
          }
        case 'PAUSED_PLAYBACK':
        case 'PAUSED_RECORDING':
          _state = RemoteState.paused;
          _loading = false;
        case 'TRANSITIONING':
          _state = RemoteState.loading;
        case 'STOPPED':
        case 'NO_MEDIA_PRESENT':
          if (_sawPlaying && _wantPlay) {
            // Se detuvo solo: terminó la canción.
            _state = RemoteState.finished;
            _sawPlaying = false;
          } else if (!_loading) {
            _state = RemoteState.idle;
          }
      }
      _fails = 0;
      final ts = _val(ti, 'CurrentTransportStatus');
      if (ts != null && ts != 'OK') {
        _state = RemoteState.error;
        _error = '${device.name} no pudo reproducir la canción ($ts)';
      }
    } catch (e) {
      // Un corte suelto de la WiFi no corta la transmisión; tres seguidos, sí.
      if (++_fails >= 3) {
        _state = RemoteState.error;
        _error = 'Se perdió la conexión con ${device.name}';
      }
    } finally {
      _busy = false;
    }
    return RemoteStatus(_state, _pos, _dur, _state == RemoteState.error ? _error : null);
  }

  @override
  Future<double?> volume() async {
    final rc = device.rcControl;
    if (rc == null) return null;
    try {
      final r = await _soap(rc, _rc, 'GetVolume', {'InstanceID': '0', 'Channel': 'Master'});
      final v = int.tryParse(_val(r, 'CurrentVolume') ?? '');
      return v == null ? null : v / 100;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setVolume(double v) async {
    final rc = device.rcControl;
    if (rc == null) return;
    await _soap(rc, _rc, 'SetVolume',
        {'InstanceID': '0', 'Channel': 'Master', 'DesiredVolume': '${(v * 100).round().clamp(0, 100)}'});
  }

  @override
  Future<void> close() async {
    try {
      await stop();
    } catch (_) {}
    _client.close();
  }
}
