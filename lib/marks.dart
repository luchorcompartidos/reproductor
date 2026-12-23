import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library.dart';
import 'player.dart';

const _key = 'rep_marks';

/// Cuántas canciones guarda Recientes.
const recentMax = 50;

/// Un archivo o una carpeta recordada: cuenta + id (y el nombre, por si ya no está).
class Mark {
  final String email;
  final String id; // carpeta: '' = arriba de todo de la cuenta
  final String name;
  final int at; // milisegundos (Recientes: cuándo sonó; resto: cuándo se agregó)
  Mark(this.email, this.id, this.name, this.at);

  String get key => '$email|$id';

  Map<String, dynamic> toJson() => {'e': email, 'i': id, 'n': name, 't': at};
  factory Mark.fromJson(Map<String, dynamic> j) => Mark(j['e'] as String, j['i'] as String,
      (j['n'] as String?) ?? '', (j['t'] as num?)?.toInt() ?? 0);
}

/// Recientes (últimas canciones que sonaron), Favoritos (archivos) y Marcadores (carpetas).
/// Se guardan en este dispositivo y valen para todas las cuentas.
class MarksStore extends ChangeNotifier {
  final List<Mark> recents = [];
  final List<Mark> favorites = [];
  final List<Mark> bookmarks = [];
  String? _lastPlayed;

  Future<void> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      List<Mark> read(String k) => [
            for (final m in (j[k] as List? ?? [])) Mark.fromJson(m as Map<String, dynamic>)
          ];
      recents
        ..clear()
        ..addAll(read('r'));
      favorites
        ..clear()
        ..addAll(read('f'));
      bookmarks
        ..clear()
        ..addAll(read('b'));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode({
          'v': 1,
          'r': [for (final m in recents) m.toJson()],
          'f': [for (final m in favorites) m.toJson()],
          'b': [for (final m in bookmarks) m.toJson()],
        }));
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  /// Anota en Recientes cada canción nueva que empieza a sonar.
  void attachPlayer(PlayerController player) {
    player.addListener(() {
      final t = player.current;
      if (t == null) return;
      final k = '${t.account.email}|${t.item.id}';
      if (k == _lastPlayed) return;
      _lastPlayed = k;
      addRecent(t);
    });
  }

  void addRecent(Track t) {
    final m = Mark(t.account.email, t.item.id, t.item.name, _now);
    recents.removeWhere((x) => x.key == m.key);
    recents.insert(0, m);
    if (recents.length > recentMax) recents.removeRange(recentMax, recents.length);
    _save();
  }

  void clearRecents() {
    recents.clear();
    _save();
  }

  void removeRecent(Mark m) {
    recents.removeWhere((x) => x.key == m.key);
    _save();
  }

  bool isFavorite(Track t) => favorites.any((m) => m.key == '${t.account.email}|${t.item.id}');

  void toggleFavorite(Track t) {
    final k = '${t.account.email}|${t.item.id}';
    if (favorites.any((m) => m.key == k)) {
      favorites.removeWhere((m) => m.key == k);
    } else {
      favorites.insert(0, Mark(t.account.email, t.item.id, t.item.name, _now));
    }
    _save();
  }

  /// Agrega o quita varias canciones de una vez (las que ya están así quedan igual).
  void setFavorites(List<Track> tracks, bool on) {
    if (on) {
      final have = {for (final m in favorites) m.key};
      favorites.insertAll(0, [
        for (final t in tracks)
          if (have.add(t.key)) Mark(t.account.email, t.item.id, t.item.name, _now),
      ]);
    } else {
      final keys = {for (final t in tracks) t.key};
      favorites.removeWhere((m) => keys.contains(m.key));
    }
    _save();
  }

  /// Lo mismo con carpetas: (cuenta, id, nombre).
  void setBookmarks(List<(String, String, String)> folders, bool on) {
    if (on) {
      final have = {for (final m in bookmarks) m.key};
      bookmarks.insertAll(0, [
        for (final (email, id, name) in folders)
          if (have.add('$email|$id')) Mark(email, id, name, _now),
      ]);
    } else {
      final keys = {for (final (email, id, _) in folders) '$email|$id'};
      bookmarks.removeWhere((m) => keys.contains(m.key));
    }
    _save();
  }

  void removeRecents(Set<String> keys) {
    recents.removeWhere((m) => keys.contains(m.key));
    _save();
  }

  /// Arrastrar y soltar en Favoritos (índices como los da onReorder).
  void moveFavorite(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= favorites.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    if (newIndex == oldIndex) return;
    final m = favorites.removeAt(oldIndex);
    favorites.insert(newIndex.clamp(0, favorites.length), m);
    _save();
  }

  void removeFavorite(Mark m) {
    favorites.removeWhere((x) => x.key == m.key);
    _save();
  }

  bool isBookmarked(String email, String? folderId) =>
      bookmarks.any((m) => m.key == '$email|${folderId ?? ''}');

  void toggleBookmark(String email, String? folderId, String name) {
    final k = '$email|${folderId ?? ''}';
    if (bookmarks.any((m) => m.key == k)) {
      bookmarks.removeWhere((m) => m.key == k);
    } else {
      bookmarks.insert(0, Mark(email, folderId ?? '', name, _now));
    }
    _save();
  }

  void removeBookmark(Mark m) {
    bookmarks.removeWhere((x) => x.key == m.key);
    _save();
  }

  /// Un archivo o carpeta se renombró: se actualiza el nombre guardado.
  void renameRef(String email, String id, String name) {
    var changed = false;
    for (final list in [recents, favorites, bookmarks]) {
      for (var i = 0; i < list.length; i++) {
        final m = list[i];
        if (m.email == email && m.id == id) {
          list[i] = Mark(email, id, name, m.at);
          changed = true;
        }
      }
    }
    if (changed) _save();
  }

  /// Se movió a otra cuenta: cada 'cuenta|id' viejo pasa a apuntar al nuevo.
  void remap(Map<String, (String, String)> moved) {
    var changed = false;
    for (final list in [recents, favorites, bookmarks]) {
      for (var i = 0; i < list.length; i++) {
        final m = list[i];
        final to = moved[m.key];
        if (to == null) continue;
        list[i] = Mark(to.$1, to.$2, m.name, m.at);
        changed = true;
      }
      // Si el destino ya estaba marcado, queda una sola vez.
      final seen = <String>{};
      list.retainWhere((m) => seen.add(m.key));
    }
    if (changed) _save();
  }

  /// Saca lo de una cuenta que se quitó.
  void forgetAccount(String email) {
    recents.removeWhere((m) => m.email == email);
    favorites.removeWhere((m) => m.email == email);
    bookmarks.removeWhere((m) => m.email == email);
    _save();
  }
}
