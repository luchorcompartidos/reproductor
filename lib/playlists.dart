import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart';
import 'library.dart';

const _localKey = 'rep_playlists';
const _mainKey = 'rep_main_account';
const _sortKey = 'rep_playlists_sort'; // criterio de orden (solo en este equipo)
const _remoteName = 'listas.json'; // carpeta oculta de la app (appDataFolder)
const backupName = 'Reproductor - listas (respaldo).json'; // copia visible en Mi unidad

/// Una canción de una lista: cuenta + archivo (y el nombre, por si ya no está).
class PlaylistItem {
  final String email;
  final String id;
  final String name;
  PlaylistItem(this.email, this.id, this.name);

  Map<String, dynamic> toJson() => {'e': email, 'i': id, 'n': name};
  factory PlaylistItem.fromJson(Map<String, dynamic> j) =>
      PlaylistItem(j['e'] as String, j['i'] as String, (j['n'] as String?) ?? '');
}

class Playlist {
  final String id;
  String name;
  List<PlaylistItem> items;
  int updated; // milisegundos: gana la versión más nueva al sincronizar
  bool deleted;
  int pos; // orden manual (arrastrar y soltar)
  int fav; // milisegundos en que se marcó como Favorita (0 = no es favorita)
  int created; // milisegundos de creación
  int modified; // última vez que cambió el nombre o las canciones

  Playlist(this.id, this.name, this.items, this.updated,
      {this.deleted = false, this.pos = 0, this.fav = 0, int? created, int? modified})
      : created = created ?? _createdFromId(id),
        modified = modified ?? updated;

  bool get isFavorite => fav > 0;

  /// Las listas viejas no guardaban la creación: el id empieza con los milisegundos
  /// en base 36 (8 caracteres).
  static int _createdFromId(String id) {
    if (id.length < 8) return 0;
    return int.tryParse(id.substring(0, 8), radix: 36) ?? 0;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'u': updated,
        if (deleted) 'del': 1,
        'p': pos,
        if (fav > 0) 'f': fav,
        'c': created,
        'm': modified,
        'items': [for (final i in items) i.toJson()],
      };

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        j['id'] as String,
        (j['name'] as String?) ?? 'Lista',
        [
          for (final i in (j['items'] as List? ?? []))
            PlaylistItem.fromJson(i as Map<String, dynamic>)
        ],
        (j['u'] as num?)?.toInt() ?? 0,
        deleted: j['del'] == 1,
        pos: (j['p'] as num?)?.toInt() ?? 0,
        fav: (j['f'] as num?)?.toInt() ?? 0,
        created: (j['c'] as num?)?.toInt(),
        modified: (j['m'] as num?)?.toInt(),
      );
}

/// Criterios de orden de la pestaña Listas. Las Favoritas van siempre arriba,
/// en su propio orden (la recién marcada primero, o como se arrastren).
enum PlaylistSort {
  manual('Manual (arrastrar)'),
  nameAsc('Nombre (A-Z)'),
  nameDesc('Nombre (Z-A)'),
  newest('Más nuevas primero'),
  oldest('Más viejas primero'),
  modified('Modificadas recientemente'),
  mostSongs('Más canciones'),
  fewestSongs('Menos canciones');

  final String label;
  const PlaylistSort(this.label);
}

class _NoPermission implements Exception {}

/// Listas de reproducción: se guardan en el equipo y se sincronizan con la
/// carpeta oculta de la cuenta principal, más una copia visible de respaldo.
class PlaylistStore extends ChangeNotifier {
  final AccountStore store;
  final Map<String, Playlist> _all = {};
  String? _mainEmail;
  Timer? _debounce;
  bool syncing = false;
  DateTime? lastSync;
  String? syncError;
  final _rnd = Random();
  PlaylistSort sort = PlaylistSort.nameAsc;

  PlaylistStore(this.store);

  /// Todas las listas en el orden en que se muestran: Favoritas arriba y el resto
  /// según el criterio elegido.
  List<Playlist> get playlists => [...favorites, ...others];

  /// Favoritas: la recién marcada primero, o como se hayan arrastrado ([reorderFavorites]).
  List<Playlist> get favorites =>
      _all.values.where((p) => !p.deleted && p.isFavorite).toList()
        ..sort((a, b) => b.fav.compareTo(a.fav));

  /// Las que no son favoritas, según [sort].
  List<Playlist> get others {
    int byName(Playlist a, Playlist b) =>
        normalizeName(a.name).compareTo(normalizeName(b.name));
    int Function(Playlist, Playlist) cmp = switch (sort) {
      PlaylistSort.manual => (a, b) => a.pos.compareTo(b.pos),
      PlaylistSort.nameAsc => byName,
      PlaylistSort.nameDesc => (a, b) => byName(b, a),
      PlaylistSort.newest => (a, b) => b.created.compareTo(a.created),
      PlaylistSort.oldest => (a, b) => a.created.compareTo(b.created),
      PlaylistSort.modified => (a, b) => b.modified.compareTo(a.modified),
      PlaylistSort.mostSongs => (a, b) => b.items.length.compareTo(a.items.length),
      PlaylistSort.fewestSongs => (a, b) => a.items.length.compareTo(b.items.length),
    };
    return _all.values.where((p) => !p.deleted && !p.isFavorite).toList()
      ..sort((a, b) {
        final c = cmp(a, b);
        return c != 0 ? c : byName(a, b);
      });
  }

  Future<void> setSort(PlaylistSort s) async {
    sort = s;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(_sortKey, s.name);
  }

  /// Marca o desmarca una lista como Favorita.
  void toggleFavorite(Playlist p) {
    p.fav = p.isFavorite ? 0 : DateTime.now().millisecondsSinceEpoch;
    _touch(p, content: false);
  }

  /// Arrastrar y soltar entre las Favoritas (índices de [favorites]). Las mismas marcas de
  /// tiempo se reparten en el orden nuevo: una que se marque después sigue entrando arriba.
  void reorderFavorites(int oldIndex, int newIndex) {
    final list = favorites;
    if (oldIndex < 0 || oldIndex >= list.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    if (newIndex == oldIndex) return;
    final times = [for (final p in list) p.fav];
    final it = list.removeAt(oldIndex);
    list.insert(newIndex.clamp(0, list.length), it);
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var k = 0; k < list.length; k++) {
      // Siempre en baja, aunque dos se hayan marcado en el mismo milisegundo.
      if (k > 0 && times[k] >= times[k - 1]) times[k] = times[k - 1] - 1;
      if (list[k].fav != times[k]) {
        list[k]
          ..fav = times[k]
          ..updated = now;
      }
    }
    notifyListeners();
    _saveLocal();
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), sync);
  }

  /// Arrastrar y soltar entre las que no son favoritas (índices de [others]).
  /// Si el criterio no era Manual, el orden que se veía pasa a ser el manual.
  /// Devuelve true si cambió el criterio a Manual.
  bool reorder(int oldIndex, int newIndex) {
    final list = others;
    if (oldIndex < 0 || oldIndex >= list.length) return false;
    if (newIndex > oldIndex) newIndex -= 1;
    final it = list.removeAt(oldIndex);
    list.insert(newIndex.clamp(0, list.length), it);
    final now = DateTime.now().millisecondsSinceEpoch;
    var changed = false;
    for (var k = 0; k < list.length; k++) {
      if (list[k].pos != k) {
        list[k]
          ..pos = k
          ..updated = now;
        changed = true;
      }
    }
    final switched = sort != PlaylistSort.manual;
    if (switched) {
      setSort(PlaylistSort.manual);
    } else {
      notifyListeners();
    }
    if (changed) {
      _saveLocal();
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 2), sync);
    }
    return switched;
  }

  Playlist? byId(String id) {
    final p = _all[id];
    return (p == null || p.deleted) ? null : p;
  }

  Account? get mainAccount {
    for (final a in store.accounts) {
      if (a.email == _mainEmail) return a;
    }
    return store.accounts.isEmpty ? null : store.accounts.first;
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _mainEmail = prefs.getString(_mainKey);
    final sk = prefs.getString(_sortKey);
    sort = PlaylistSort.values.firstWhere((v) => v.name == sk, orElse: () => sort);
    final raw = prefs.getString(_localKey);
    if (raw != null) {
      try {
        _all
          ..clear()
          ..addAll(_decode(raw));
      } catch (_) {}
    }
    notifyListeners();
  }

  Map<String, Playlist> _decode(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return {
      for (final p in (j['playlists'] as List? ?? []))
        (p as Map<String, dynamic>)['id'] as String: Playlist.fromJson(p)
    };
  }

  String _encode() {
    final list = _all.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return jsonEncode({'v': 1, 'playlists': [for (final p in list) p.toJson()]});
  }

  Future<void> _saveLocal() async {
    await (await SharedPreferences.getInstance()).setString(_localKey, _encode());
  }

  void _touch(Playlist p, {bool content = true}) {
    p.updated = DateTime.now().millisecondsSinceEpoch;
    if (content) p.modified = p.updated;
    _saveLocal();
    notifyListeners();
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), sync);
  }

  String _newId() =>
      '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${_rnd.nextInt(1 << 30).toRadixString(36)}';

  Playlist create(String name) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final maxPos = _all.values
        .where((p) => !p.deleted)
        .fold<int>(-1, (m, p) => p.pos > m ? p.pos : m);
    final p = Playlist(_newId(), name.trim().isEmpty ? 'Lista nueva' : name.trim(), [], 0,
        pos: maxPos + 1, created: now); // en el orden manual va al final
    _all[p.id] = p;
    _touch(p);
    return p;
  }

  void rename(Playlist p, String name) {
    if (name.trim().isEmpty) return;
    p.name = name.trim();
    _touch(p);
  }

  void delete(Playlist p) {
    p.deleted = true;
    p.items = [];
    _touch(p);
  }

  /// Agrega canciones (sin repetir las que ya están). Devuelve cuántas agregó.
  int addTracks(Playlist p, List<Track> tracks) {
    final have = {for (final i in p.items) '${i.email}|${i.id}'};
    var n = 0;
    for (final t in tracks) {
      final k = '${t.account.email}|${t.item.id}';
      if (have.add(k)) {
        p.items.add(PlaylistItem(t.account.email, t.item.id, t.title));
        n++;
      }
    }
    if (n > 0) _touch(p);
    return n;
  }

  void removeAt(Playlist p, int index) {
    if (index < 0 || index >= p.items.length) return;
    p.items.removeAt(index);
    _touch(p);
  }

  /// Quita varias canciones de una vez ([keys]: 'cuenta|id').
  void removeItems(Playlist p, Set<String> keys) {
    final before = p.items.length;
    p.items.removeWhere((i) => keys.contains('${i.email}|${i.id}'));
    if (p.items.length != before) _touch(p);
  }

  void move(Playlist p, int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;
    final it = p.items.removeAt(oldIndex);
    p.items.insert(newIndex, it);
    _touch(p);
  }

  /// Un archivo se renombró: si la lista mostraba el nombre del archivo, se actualiza.
  void renameRef(String email, String id, String oldTitle, String newTitle) {
    for (final p in _all.values) {
      if (p.deleted) continue;
      var changed = false;
      for (var k = 0; k < p.items.length; k++) {
        final i = p.items[k];
        if (i.email == email && i.id == id && i.name == oldTitle) {
          p.items[k] = PlaylistItem(email, id, newTitle);
          changed = true;
        }
      }
      if (changed) _touch(p);
    }
  }

  /// Se movió a otra cuenta: cada 'cuenta|id' viejo pasa a apuntar al nuevo.
  void remap(Map<String, (String, String)> moved) {
    for (final p in _all.values) {
      if (p.deleted) continue;
      var changed = false;
      for (var k = 0; k < p.items.length; k++) {
        final i = p.items[k];
        final to = moved['${i.email}|${i.id}'];
        if (to == null) continue;
        p.items[k] = PlaylistItem(to.$1, to.$2, i.name);
        changed = true;
      }
      if (changed) _touch(p);
    }
  }

  Future<void> setMain(Account a) async {
    _mainEmail = a.email;
    await (await SharedPreferences.getInstance()).setString(_mainKey, a.email);
    notifyListeners();
    await sync();
  }

  // ------------------------------------------------------------------ sincronización

  /// Trae lo guardado en Drive (carpeta oculta y respaldo), combina por lista
  /// (gana la más nueva) y sube el resultado si cambió.
  Future<void> sync() async {
    final a = mainAccount;
    if (a == null || syncing) return;
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      final token = await store.tokenFor(a);
      final appId = await _find(token, "name = '$_remoteName'", appData: true);
      final backupId = await _find(token, "name = '$backupName' and trashed = false");
      String? remote;
      for (final id in [appId, backupId]) {
        if (id == null) continue;
        final raw = await _download(token, id);
        if (raw == null) continue;
        try {
          for (final p in _decode(raw).values) {
            final mine = _all[p.id];
            if (mine == null || p.updated > mine.updated) _all[p.id] = p;
          }
          remote ??= raw;
        } catch (_) {}
      }
      final merged = _encode();
      await _saveLocal();
      notifyListeners();
      if (appId == null || remote == null || remote != merged) {
        await _upload(token, appId, merged, appData: true);
      }
      final backupRaw = backupId == null ? null : await _download(token, backupId);
      if (backupId == null || backupRaw != merged) {
        await _upload(token, backupId, merged, appData: false);
      }
      lastSync = DateTime.now();
    } on NeedsReconnect {
      syncError = '${a.title}: hay que volver a conectar la cuenta';
    } on _NoPermission {
      syncError = '${a.title} no tiene permiso para guardar las listas. Volvé a conectarla '
          'aceptando todos los permisos (solo toca los archivos de esta app).';
    } catch (e) {
      syncError = 'No se pudieron sincronizar las listas: $e';
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  static void _check(http.Response res) {
    if (res.statusCode == 401) throw NeedsReconnect();
    if (res.statusCode == 403 && res.body.contains('insufficient')) throw _NoPermission();
    if (res.statusCode >= 300) {
      throw Exception('Drive respondió ${res.statusCode}');
    }
  }

  static Future<String?> _find(String token, String q, {bool appData = false}) async {
    final res = await http.get(
      Uri.https('www.googleapis.com', '/drive/v3/files', {
        'q': q,
        'spaces': appData ? 'appDataFolder' : 'drive',
        'fields': 'files(id,modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'pageSize': '1',
      }),
      headers: {'Authorization': 'Bearer $token'},
    );
    _check(res);
    final files = (jsonDecode(res.body) as Map<String, dynamic>)['files'] as List? ?? [];
    return files.isEmpty ? null : (files.first as Map<String, dynamic>)['id'] as String;
  }

  static Future<String?> _download(String token, String id) async {
    final res = await http.get(
      Uri.parse('https://www.googleapis.com/drive/v3/files/$id?alt=media'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (res.statusCode == 404) return null;
    _check(res);
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  /// Actualiza el archivo [id] o, si no existe, lo crea.
  static Future<void> _upload(String token, String? id, String content,
      {required bool appData}) async {
    if (id != null) {
      final res = await http.patch(
        Uri.parse('https://www.googleapis.com/upload/drive/v3/files/$id?uploadType=media'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=UTF-8',
        },
        body: utf8.encode(content),
      );
      if (res.statusCode != 404) {
        _check(res);
        return;
      }
    }
    final boundary = 'rep${DateTime.now().microsecondsSinceEpoch}';
    final meta = {
      'name': appData ? _remoteName : backupName,
      'mimeType': 'application/json',
      if (appData) 'parents': ['appDataFolder'],
    };
    final body = '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '${jsonEncode(meta)}\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$content\r\n'
        '--$boundary--';
    final res = await http.post(
      Uri.parse('https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      body: utf8.encode(body),
    );
    _check(res);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

String normalizeName(String s) => s.toLowerCase();
