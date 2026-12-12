import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'cast_common.dart';
import 'discovery_io.dart';

/// Servidor chico dentro de la app: el parlante no puede entrar a Drive con la
/// cuenta, así que pide el audio a la app por la red WiFi y la app lo trae de
/// Drive (con el acceso vigente) o del archivo descargado.
class CastMediaServer {
  CastMediaServer._();
  static final instance = CastMediaServer._();

  HttpServer? _server;
  final _routes = <String, MediaSource>{};
  final _order = <String>[];
  final _rnd = Random.secure();
  final _client = http.Client();

  Future<int> _port() async {
    final s = _server ??= await HttpServer.bind(InternetAddress.anyIPv4, 0);
    if (!_listening) {
      _listening = true;
      s.listen(_handle, onError: (Object _) {});
    }
    return s.port;
  }

  bool _listening = false;

  String _token() {
    const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
    return List.generate(24, (_) => chars[_rnd.nextInt(chars.length)]).join();
  }

  /// Dirección (http://IP-de-este-equipo:puerto/...) que el dispositivo [d] puede abrir.
  Future<(String, String?)> serve(MediaSource src, CastDevice d) async {
    final port = await _port();
    final ip = await _ipFor(d.host);
    final tk = _token();
    _routes[tk] = src;
    _order.add(tk);
    // Solo quedan disponibles las últimas canciones mandadas.
    while (_order.length > 6) {
      _routes.remove(_order.removeAt(0));
    }
    final ext = src.ext.isEmpty ? 'mp3' : src.ext;
    final audio = 'http://$ip:$port/m/$tk/audio.$ext';
    final cover = src.coverPath == null ? null : 'http://$ip:$port/c/$tk/cover.jpg';
    return (audio, cover);
  }

  /// La IP de este equipo que está en la misma red que el dispositivo.
  Future<String> _ipFor(String host) async {
    final mine = await localIPv4();
    if (mine.isEmpty) throw Exception('Este equipo no está conectado a una red WiFi o local');
    final hp = host.split('.');
    int score(InternetAddress a) {
      final p = a.address.split('.');
      var n = 0;
      while (n < 4 && n < hp.length && p[n] == hp[n]) {
        n++;
      }
      return n;
    }

    final sorted = [...mine]..sort((a, b) => score(b).compareTo(score(a)));
    return sorted.first.address;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      res.headers.set('Access-Control-Allow-Origin', '*');
      res.headers.set('Access-Control-Allow-Headers', 'Range');
      res.headers.set('Access-Control-Expose-Headers', 'Content-Length, Content-Range');
      if (req.method == 'OPTIONS') {
        res.statusCode = 204;
        await res.close();
        return;
      }
      final seg = req.uri.pathSegments;
      final src = seg.length >= 2 ? _routes[seg[1]] : null;
      if (src == null || (req.method != 'GET' && req.method != 'HEAD')) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      final head = req.method == 'HEAD';
      if (seg[0] == 'c' && src.coverPath != null) {
        await _file(req, File(src.coverPath!), 'image/jpeg', head);
      } else if (seg[0] == 'm' && src.localPath != null) {
        await _file(req, File(src.localPath!), src.mime, head);
      } else if (seg[0] == 'm' && src.remote != null) {
        await _proxy(req, src, head);
      } else {
        res.statusCode = HttpStatus.notFound;
        await res.close();
      }
    } catch (_) {
      try {
        res.statusCode = HttpStatus.badGateway;
        await res.close();
      } catch (_) {}
    }
  }

  /// "bytes=inicio-fin" → (inicio, fin) dentro de [size].
  (int, int)? _range(String? h, int size) {
    if (h == null) return null;
    final m = RegExp(r'bytes=(\d*)-(\d*)').firstMatch(h);
    if (m == null) return null;
    final a = m.group(1)!, b = m.group(2)!;
    int start, end;
    if (a.isEmpty) {
      final n = int.tryParse(b) ?? 0;
      start = max(0, size - n);
      end = size - 1;
    } else {
      start = int.parse(a);
      end = b.isEmpty ? size - 1 : min(int.parse(b), size - 1);
    }
    if (start > end || start >= size) return null;
    return (start, end);
  }

  Future<void> _file(HttpRequest req, File f, String mime, bool head) async {
    final res = req.response;
    final size = await f.length();
    res.headers.contentType = ContentType.parse(mime);
    res.headers.set('Accept-Ranges', 'bytes');
    final r = _range(req.headers.value('range'), size);
    if (r != null) {
      res.statusCode = HttpStatus.partialContent;
      res.headers.set('Content-Range', 'bytes ${r.$1}-${r.$2}/$size');
      res.contentLength = r.$2 - r.$1 + 1;
      if (!head) await res.addStream(f.openRead(r.$1, r.$2 + 1));
    } else {
      res.contentLength = size;
      if (!head) await res.addStream(f.openRead());
    }
    await res.close();
  }

  Future<void> _proxy(HttpRequest req, MediaSource src, bool head) async {
    final res = req.response;
    final (uri, headers) = await src.remote!();
    final up = http.Request('GET', uri)..headers.addAll(headers);
    final range = req.headers.value('range');
    // HEAD: solo hace falta el tamaño, se pide un byte.
    if (head) {
      up.headers['Range'] = 'bytes=0-0';
    } else if (range != null) {
      up.headers['Range'] = range;
    }
    final r = await _client.send(up);
    if (r.statusCode != 200 && r.statusCode != 206) {
      await r.stream.drain<void>();
      res.statusCode = r.statusCode == 416 ? 416 : HttpStatus.badGateway;
      await res.close();
      return;
    }
    res.headers.contentType = ContentType.parse(src.mime);
    res.headers.set('Accept-Ranges', 'bytes');
    final cr = r.headers['content-range'];
    if (head) {
      await r.stream.drain<void>();
      res.statusCode = HttpStatus.ok;
      final total = cr == null ? null : int.tryParse(cr.split('/').last);
      if (total != null) res.contentLength = total;
    } else {
      res.statusCode = r.statusCode;
      if (cr != null) res.headers.set('Content-Range', cr);
      final len = r.contentLength;
      if (len != null) res.contentLength = len;
      try {
        await res.addStream(r.stream);
      } catch (_) {
        // El parlante cortó la conexión (por ejemplo, al adelantar): no es un error.
      }
    }
    await res.close();
  }
}
