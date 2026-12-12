import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'accounts.dart';
import 'drive_index.dart';
import 'library.dart';

/// A la cuenta le falta el permiso para modificar archivos de Drive.
class WriteDenied implements Exception {
  final Account account;
  WriteDenied(this.account);
  @override
  String toString() => 'Falta el permiso para modificar archivos de ${account.title}';
}

class TransferCancelled implements Exception {}

/// Algo que se va a pasar a la otra cuenta. [dir]: carpetas (desde el destino elegido)
/// donde va; si es una carpeta, se crea adentro de [dir] con su nombre.
class TransferEntry {
  final DriveItem item;
  final List<String> dir;
  TransferEntry(this.item, this.dir);
}

/// Lo que hay que copiar para mover a otra cuenta (leído de Drive en el momento).
class TransferPlan {
  final DriveItem top;
  final List<TransferEntry> entries;
  final List<String> blocked; // lo que no se puede pasar (y por qué)
  TransferPlan(this.top, this.entries, this.blocked);

  int get files => entries.where((e) => !e.item.isFolder).length;
  int get folders => entries.where((e) => e.item.isFolder).length;
  int get bytes => entries.fold(0, (s, e) => s + (e.item.isFolder ? 0 : e.item.size));
}

String _q(String s) => s.replaceAll('\\', '\\\\').replaceAll("'", "\\'");

/// Renombrar, mover dentro de una cuenta y pasar a otra cuenta, actualizando al instante
/// la biblioteca, las listas, Favoritos, Marcadores, Recientes y las descargas.
class DriveOps {
  final Library library;
  DriveOps(this.library);

  AccountStore get store => library.store;

  Future<Map<String, String>> _h(Account a) async =>
      {'Authorization': 'Bearer ${await store.tokenFor(a)}'};

  static bool _denied(http.Response res) {
    final b = res.body;
    return res.statusCode == 403 &&
        (b.contains('insufficient') ||
            b.contains('INSUFFICIENT') ||
            b.contains('appNotAuthorized'));
  }

  static Never _fail(Account a, http.Response res, String what) {
    if (res.statusCode == 401) throw NeedsReconnect();
    if (_denied(res)) throw WriteDenied(a);
    final b = res.body;
    throw Exception(
        '$what: Drive respondió ${res.statusCode} ${b.length > 300 ? b.substring(0, 300) : b}');
  }

  Future<Map<String, dynamic>> _patch(Account a, String id, Map<String, dynamic> body,
      {Map<String, String> query = const {}, required String what}) async {
    final res = await http.patch(
      Uri.https('www.googleapis.com', '/drive/v3/files/$id', {'fields': fileFields, ...query}),
      headers: {...await _h(a), 'Content-Type': 'application/json; charset=UTF-8'},
      body: jsonEncode(body),
    );
    if (res.statusCode != 200) _fail(a, res, what);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  /// Comprueba que la cuenta pueda modificar ese archivo o carpeta (sin cambiar nada).
  Future<void> checkWrite(Account a, String id) =>
      _patch(a, id, const {}, what: 'No se pudo comprobar el permiso');

  // ------------------------------------------------------------------ misma cuenta

  Future<void> rename(Account a, DriveItem it, String newName) async {
    final j = await _patch(a, it.id, {'name': newName}, what: 'No se pudo renombrar');
    final now = DriveItem.fromApi(j);
    await library.applyChanges(a, put: [now]);
    library.marks?.renameRef(a.email, it.id, now.name);
    if (!it.isFolder) {
      library.lists?.renameRef(a.email, it.id, trackTitle(it.name), trackTitle(now.name));
    }
  }

  /// Mueve dentro de la misma cuenta (los ids no cambian: listas y marcas siguen andando).
  Future<void> moveWithin(Account a, DriveItem it, String toParent) async {
    final j = await _patch(a, it.id, const {},
        query: {
          'addParents': toParent,
          if (it.parent != null) 'removeParents': it.parent!,
        },
        what: 'No se pudo mover');
    await library.applyChanges(a, put: [DriveItem.fromApi(j)]);
  }

  // ------------------------------------------------------------------ entre cuentas

  Future<List<DriveItem>> _children(Account a, String folderId) async {
    final out = <DriveItem>[];
    String? page;
    do {
      final res = await http.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'q': "'$folderId' in parents and trashed = false",
          'fields': 'nextPageToken,files($fileFields)',
          'pageSize': '1000',
          if (page != null) 'pageToken': page,
        }),
        headers: await _h(a),
      );
      if (res.statusCode != 200) _fail(a, res, 'No se pudo leer la carpeta');
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      for (final f in (j['files'] as List? ?? [])) {
        out.add(DriveItem.fromApi(f as Map<String, dynamic>));
      }
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  /// Lee de Drive todo lo que hay que pasar (incluye lo que no es audio, para que la
  /// carpeta llegue completa). Marca lo que no se puede copiar.
  Future<TransferPlan> plan(Account from, DriveItem top) async {
    final entries = <TransferEntry>[];
    final blocked = <String>[];
    void check(DriveItem it, String path) {
      if (!it.mine) blocked.add('$path (no es de esta cuenta: está compartido con vos)');
      if (!it.isFolder && it.mime.startsWith('application/vnd.google-apps.')) {
        blocked.add('$path (documento o acceso directo de Google: no se puede descargar)');
      }
    }

    check(top, top.name);
    entries.add(TransferEntry(top, const []));
    if (top.isFolder) {
      final pending = <(String, List<String>)>[(top.id, [top.name])];
      while (pending.isNotEmpty) {
        final (id, dir) = pending.removeAt(0);
        for (final c in await _children(from, id)) {
          check(c, [...dir, c.name].join(' / '));
          entries.add(TransferEntry(c, dir));
          if (c.isFolder) pending.add((c.id, [...dir, c.name]));
        }
      }
    }
    return TransferPlan(top, entries, blocked);
  }

  Future<DriveItem> _folderIn(Account to, String parent, String name) async {
    final q = await http.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'q': "name = '${_q(name)}' and '$parent' in parents and "
              "mimeType = '$folderMime' and trashed = false",
          'fields': 'files($fileFields)',
          'pageSize': '1',
        }),
        headers: await _h(to));
    if (q.statusCode == 200) {
      final files = (jsonDecode(q.body)['files'] as List?) ?? const [];
      if (files.isNotEmpty) return DriveItem.fromApi(files.first as Map<String, dynamic>);
    }
    final res = await http.post(
      Uri.https('www.googleapis.com', '/drive/v3/files', {'fields': fileFields}),
      headers: {...await _h(to), 'Content-Type': 'application/json; charset=UTF-8'},
      body: jsonEncode({'name': name, 'mimeType': folderMime, 'parents': [parent]}),
    );
    if (res.statusCode != 200) _fail(to, res, 'No se pudo crear la carpeta "$name"');
    return DriveItem.fromApi(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Si ya quedó copiado (mismo nombre y tamaño) en un intento anterior, se reusa.
  Future<DriveItem?> _existing(Account to, String parent, DriveItem f) async {
    final res = await http.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'q': "name = '${_q(f.name)}' and '$parent' in parents and trashed = false",
          'fields': 'files($fileFields)',
          'pageSize': '10',
        }),
        headers: await _h(to));
    if (res.statusCode != 200) return null;
    for (final x in (jsonDecode(res.body)['files'] as List? ?? const [])) {
      final it = DriveItem.fromApi(x as Map<String, dynamic>);
      if (it.isFolder || it.size != f.size) continue;
      if (it.md5 != null && f.md5 != null && it.md5 != f.md5) continue;
      return it;
    }
    return null;
  }

  /// Baja el archivo de [from] y lo sube a [to] a la vez (sin guardarlo entero).
  Future<DriveItem> _copy(Account from, DriveItem f, Account to, String parent,
      bool Function() cancelled, void Function(int bytes) onBytes) async {
    final mime = f.mime.isEmpty ? 'application/octet-stream' : f.mime;
    final start = await http.post(
      Uri.https('www.googleapis.com', '/upload/drive/v3/files',
          {'uploadType': 'resumable', 'fields': fileFields}),
      headers: {
        ...await _h(to),
        'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Type': mime,
        'X-Upload-Content-Length': '${f.size}',
      },
      body: jsonEncode({
        'name': f.name,
        'mimeType': mime,
        'parents': [parent],
        if (f.modified > 0) 'modifiedTime': f.modifiedAt.toUtc().toIso8601String(),
      }),
    );
    if (start.statusCode != 200) _fail(to, start, 'No se pudo empezar a subir "${f.name}"');
    final loc = start.headers['location'];
    if (loc == null) throw Exception('Drive no indicó dónde subir "${f.name}"');

    final down = http.Client();
    final up = http.Client();
    try {
      final get = http.Request(
          'GET', Uri.parse('https://www.googleapis.com/drive/v3/files/${f.id}?alt=media'))
        ..headers.addAll(await _h(from));
      final src = await down.send(get);
      if (src.statusCode != 200) {
        _fail(from, await http.Response.fromStream(src), 'No se pudo bajar "${f.name}"');
      }
      final req = http.StreamedRequest('PUT', Uri.parse(loc))
        ..headers['Content-Type'] = mime
        ..contentLength = f.size;
      final sent = up.send(req);
      try {
        await for (final chunk in src.stream) {
          if (cancelled()) throw TransferCancelled();
          req.sink.add(chunk);
          onBytes(chunk.length);
        }
      } finally {
        await req.sink.close();
      }
      final res = await http.Response.fromStream(await sent);
      if (res.statusCode != 200 && res.statusCode != 201) {
        _fail(to, res, 'No se pudo subir "${f.name}"');
      }
      return DriveItem.fromApi(jsonDecode(res.body) as Map<String, dynamic>);
    } finally {
      down.close();
      up.close();
    }
  }

  /// Pasa todo a la carpeta [destId] de [to] y, si sale todo bien, manda el original a la
  /// papelera de [from] y actualiza listas, Favoritos, Marcadores, Recientes y descargas.
  /// Si se corta, el original queda como estaba (al reintentar, no repite lo ya copiado).
  Future<void> moveAcross(Account from, TransferPlan plan, Account to, String destId,
      {required bool Function() cancelled,
      required void Function(int doneBytes, int totalBytes, String name) onStep}) async {
    final folderIds = <String, String>{'': destId}; // carpetas en destino (ruta → id)
    final created = <DriveItem>[];
    final moved = <String, (String, String)>{}; // 'cuenta|id' viejo → (cuenta, id) nuevo
    final total = plan.bytes;
    var done = 0;

    Future<String> dirId(List<String> dir) async {
      final k = dir.join('\u0000');
      final have = folderIds[k];
      if (have != null) return have;
      final parent = await dirId(dir.sublist(0, dir.length - 1));
      final f = await _folderIn(to, parent, dir.last);
      created.add(f);
      return folderIds[k] = f.id;
    }

    for (final e in plan.entries) {
      if (cancelled()) throw TransferCancelled();
      final it = e.item;
      if (it.isFolder) {
        final path = [...e.dir, it.name];
        final id = await dirId(path);
        moved['${from.email}|${it.id}'] = (to.email, id);
        continue;
      }
      onStep(done, total, it.name);
      final parent = await dirId(e.dir);
      final copy = await _existing(to, parent, it) ??
          await _copy(from, it, to, parent, cancelled, (n) {
            done += n;
            onStep(done, total, it.name);
          });
      done = _sumUntil(plan, e); // también cuenta lo reusado de un intento anterior
      created.add(copy);
      moved['${from.email}|${it.id}'] = (to.email, copy.id);
      onStep(done, total, it.name);
    }

    // Todo copiado: el original va a la papelera de la cuenta de origen.
    await _patch(from, plan.top.id, {'trashed': true}, what: 'No se pudo mandar a la papelera');

    await library.applyChanges(to, put: created);
    await library.applyChanges(from, remove: [plan.top.id]);
    library.lists?.remap(moved);
    library.marks?.remap(moved);
    await library.offline?.remap(moved);
    onStep(total, total, '');
  }

  /// Bytes de todos los archivos hasta [e] inclusive (para que el avance no se descuadre).
  static int _sumUntil(TransferPlan plan, TransferEntry e) {
    var s = 0;
    for (final x in plan.entries) {
      if (!x.item.isFolder) s += x.item.size;
      if (identical(x, e)) break;
    }
    return s;
  }
}
