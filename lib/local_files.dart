import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart';
import 'audio_ext.dart';
import 'drive_index.dart';
import 'local_io/local_io.dart' as io;

/// Cuenta ficticia de los archivos del equipo: no es de Google, no se sube ni se sincroniza.
const localEmail = 'local';
const localLabel = 'archivo Local';

final localAccount = Account(
  email: localEmail,
  name: 'Archivos locales',
  nickname: localLabel,
  color: 0xFF5F6368,
  expiry: DateTime.fromMillisecondsSinceEpoch(0),
);

/// Lo que se mapeó: una carpeta (se lee en su lugar) o un archivo suelto.
class LocalSource {
  final String path;
  final bool folder;
  LocalSource(this.path, this.folder);

  Map<String, dynamic> toJson() => {'p': path, 'f': folder ? 1 : 0};
  factory LocalSource.fromJson(Map<String, dynamic> j) =>
      LocalSource(j['p'] as String, j['f'] == 1);
}

/// Un archivo local listo para la biblioteca.
class LocalFile {
  final DriveItem item; // id = ruta completa del archivo
  final String folderName;
  final String? artistDir;
  LocalFile(this.item, this.folderName, this.artistDir);
}

/// Archivos de audio del equipo, mapeados sin subirlos a Google ("archivo Local").
class LocalStore extends ChangeNotifier {
  static const _key = 'rep_local_sources';
  final List<LocalSource> sources = [];
  List<LocalFile> files = const [];
  bool scanning = false;
  String? error;

  bool get supported => io.localSupported;
  bool get foldersSupported => io.foldersSupported;

  Future<void> load() async {
    if (!supported) return;
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    sources.clear();
    if (raw != null) {
      for (final j in jsonDecode(raw) as List) {
        sources.add(LocalSource.fromJson(j as Map<String, dynamic>));
      }
    }
  }

  Future<void> _save() async {
    await (await SharedPreferences.getInstance())
        .setString(_key, jsonEncode([for (final s in sources) s.toJson()]));
  }

  /// Vuelve a leer las carpetas mapeadas (archivos nuevos, borrados o movidos).
  Future<void> scan() async {
    if (!supported || scanning) return;
    scanning = true;
    error = null;
    notifyListeners();
    try {
      if (sources.any((s) => s.folder) && !await io.ensureReadPermission()) {
        error = 'Falta el permiso para leer la música del dispositivo';
      }
      final out = <String, LocalFile>{};
      for (final s in sources) {
        if (s.folder) {
          final root = io.baseName(s.path);
          for (final e in await io.listAudio(s.path)) {
            final parts = e.relDir.isEmpty ? <String>[] : e.relDir.split('/');
            final folderName = parts.isEmpty ? root : parts.last;
            final artist = parts.isEmpty ? null : (parts.length == 1 ? root : parts[parts.length - 2]);
            out[e.path] = LocalFile(_item(e), folderName, artist);
          }
        } else {
          final e = await io.statFile(s.path);
          if (e != null) out[e.path] = LocalFile(_item(e), '', null);
        }
      }
      files = out.values.toList();
    } catch (e) {
      error = '$e';
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  DriveItem _item(io.LocalEntry e) => DriveItem(
      e.path, e.name, audioMime(e.name), e.size, 0, e.dir, e.modified, null, false, true);

  /// Mapea una carpeta. Devuelve cuántos audios tiene.
  Future<int> addFolder(String path) async {
    if (!await io.ensureReadPermission()) {
      throw Exception('Sin permiso para leer la música del dispositivo');
    }
    if (!sources.any((s) => s.folder && s.path == path)) {
      sources.add(LocalSource(path, true));
      await _save();
    }
    await scan();
    return files.where((f) => f.item.id.startsWith(path)).length;
  }

  /// Mapea archivos sueltos (en Android se guarda una copia dentro de la app).
  Future<int> addFiles(List<(String path, String name)> picked) async {
    var n = 0;
    for (final (path, name) in picked) {
      if (!isAudioName(name)) continue;
      final kept = await io.keepCopy(path, name);
      if (!sources.any((s) => s.path == kept)) {
        sources.add(LocalSource(kept, false));
        n++;
      }
    }
    await _save();
    await scan();
    return n;
  }

  Future<void> removeSource(LocalSource s) async {
    sources.remove(s);
    if (!s.folder) await io.deleteKept(s.path);
    await _save();
    await scan();
  }

  /// Saca un archivo suelto o, si viene de una carpeta, avisa que hay que quitar la carpeta.
  LocalSource? sourceOf(String path) {
    for (final s in sources) {
      if (s.path == path) return s;
    }
    for (final s in sources) {
      if (s.folder && path.startsWith(s.path)) return s;
    }
    return null;
  }

  String displayName(LocalSource s) =>
      s.folder ? s.path : (io.isKeptCopy(s.path) ? io.baseName(s.path) : s.path);
}
