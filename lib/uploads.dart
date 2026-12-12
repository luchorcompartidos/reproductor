import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'accounts.dart';
import 'audio_ext.dart';
import 'auth/auth.dart' as auth;
import 'config.dart';
import 'drive_index.dart' show folderMime;
import 'local_io/local_io.dart' as io;

/// La cuenta se conectó solo con permiso de lectura: para subir hay que darle escritura.
class NeedsWritePermission implements Exception {
  @override
  String toString() => 'Falta el permiso para subir archivos a esta cuenta';
}

class UploadCancelled implements Exception {}

/// Un audio para subir: del equipo (ruta) o, en la web, en memoria.
class UploadItem {
  final String name;
  final int size;
  final String relDir; // subcarpeta a crear ('' = la carpeta elegida)
  final String? path;
  final Uint8List? bytes;
  UploadItem(this.name, this.size, {this.relDir = '', this.path, this.bytes});

  Stream<List<int>> open() =>
      bytes != null ? Stream<List<int>>.value(bytes!) : io.openRead(path!);
}

/// Los audios de una carpeta del equipo, con su estructura de subcarpetas.
/// La carpeta elegida también se crea en Drive (con su nombre).
Future<List<UploadItem>> folderItems(String folder) async {
  final root = io.baseName(folder);
  return [
    for (final e in await io.listAudio(folder))
      UploadItem(e.name, e.size,
          relDir: e.relDir.isEmpty ? root : '$root/${e.relDir}', path: e.path),
  ];
}

/// Pide a Google el permiso de escritura para la cuenta (mismo flujo que "Agregar cuenta").
/// En Windows vuelve con el acceso; en Android y la web llega después a la pantalla principal.
Future<bool> requestWritePermission(AccountStore store, Account a) async {
  final r = await auth.signInNewAccount(scope: Config.writeScope, hint: a.email);
  if (r == null) return false;
  await store.addFromAuth(r);
  return true;
}

class Uploader {
  final AccountStore store;
  final Account account;
  bool cancelled = false;
  final Map<String, String> _folders = {}; // ruta relativa → id en Drive

  Uploader(this.store, this.account);

  Future<Map<String, String>> _headers() async =>
      {'Authorization': 'Bearer ${await store.tokenFor(account)}'};

  Never _fail(http.Response res, String what) {
    final b = res.body;
    if (res.statusCode == 401) throw NeedsReconnect();
    if (res.statusCode == 403 &&
        (b.contains('insufficient') || b.contains('INSUFFICIENT') ||
            b.contains('appNotAuthorized'))) {
      throw NeedsWritePermission();
    }
    throw Exception('$what: Drive respondió ${res.statusCode} ${b.length > 300 ? b.substring(0, 300) : b}');
  }

  /// Busca la subcarpeta por nombre dentro de [parent]; si no está, la crea.
  Future<String> _folder(String parent, String name) async {
    final esc = name.replaceAll('\\', '\\\\').replaceAll("'", "\\'");
    final q = await http.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'q': "name = '$esc' and '$parent' in parents and mimeType = '$folderMime' and trashed = false",
          'fields': 'files(id)',
          'pageSize': '1',
        }),
        headers: await _headers());
    if (q.statusCode == 200) {
      final files = (jsonDecode(q.body)['files'] as List?) ?? const [];
      if (files.isNotEmpty) return (files.first as Map)['id'] as String;
    }
    final res = await http.post(
      Uri.parse('https://www.googleapis.com/drive/v3/files?fields=id'),
      headers: {...await _headers(), 'Content-Type': 'application/json; charset=UTF-8'},
      body: jsonEncode({'name': name, 'mimeType': folderMime, 'parents': [parent]}),
    );
    if (res.statusCode != 200) _fail(res, 'No se pudo crear la carpeta "$name"');
    return jsonDecode(res.body)['id'] as String;
  }

  Future<String> _dirFor(String parentId, String rel) async {
    if (rel.isEmpty) return parentId;
    final cached = _folders[rel];
    if (cached != null) return cached;
    final i = rel.lastIndexOf('/');
    final up = i < 0 ? parentId : await _dirFor(parentId, rel.substring(0, i));
    final id = await _folder(up, i < 0 ? rel : rel.substring(i + 1));
    return _folders[rel] = id;
  }

  /// Sube un archivo (subida reanudable: sirve para archivos grandes).
  Future<void> _one(String parentId, UploadItem it) async {
    final mime = audioMime(it.name);
    final start = await http.post(
      Uri.parse('https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id'),
      headers: {
        ...await _headers(),
        'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Type': mime,
        'X-Upload-Content-Length': '${it.size}',
      },
      body: jsonEncode({'name': it.name, 'mimeType': mime, 'parents': [parentId]}),
    );
    if (start.statusCode != 200) _fail(start, 'No se pudo empezar a subir "${it.name}"');
    final loc = start.headers['location'];
    if (loc == null) throw Exception('Drive no indicó dónde subir "${it.name}"');
    final req = http.StreamedRequest('PUT', Uri.parse(loc))
      ..headers['Content-Type'] = mime
      ..contentLength = it.size;
    final client = http.Client();
    try {
      final sent = client.send(req);
      try {
        await for (final chunk in it.open()) {
          if (cancelled) throw UploadCancelled();
          req.sink.add(chunk);
        }
      } finally {
        await req.sink.close();
      }
      final res = await http.Response.fromStream(await sent);
      if (res.statusCode != 200 && res.statusCode != 201) {
        _fail(res, 'No se pudo subir "${it.name}"');
      }
    } finally {
      client.close();
    }
  }

  /// Sube todo a la carpeta [parentId]; [onStep] recibe (hechos, total, nombre).
  Future<int> run(String parentId, List<UploadItem> items,
      void Function(int done, int total, String name) onStep) async {
    var done = 0;
    for (final it in items) {
      if (cancelled) throw UploadCancelled();
      onStep(done, items.length, it.name);
      await _one(await _dirFor(parentId, it.relDir), it);
      done++;
    }
    onStep(done, items.length, '');
    return done;
  }
}
