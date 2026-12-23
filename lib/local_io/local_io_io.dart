import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../audio_ext.dart';

const bool localSupported = true;
const bool foldersSupported = true;

/// Un archivo de audio del equipo.
class LocalEntry {
  final String path;
  final String name;
  final int size;
  final int modified;
  final String dir; // carpeta que lo contiene (ruta completa)
  final String relDir; // carpeta relativa a la que se eligió ('' = la misma)
  LocalEntry(this.path, this.name, this.size, this.modified, this.dir, this.relDir);
}

/// Android: pide permiso para leer la música del teléfono (carpetas elegidas).
Future<bool> ensureReadPermission() async {
  if (!Platform.isAndroid) return true;
  // Android 13 o más: "Música y audio". Hasta Android 12: almacenamiento.
  final audio = await Permission.audio.request();
  if (audio.isGranted) return true;
  final storage = await Permission.storage.request();
  return storage.isGranted;
}

String dirName(String path) => File(path).parent.path;

String baseName(String path) {
  final i = path.lastIndexOf(RegExp(r'[\\/]'));
  return i < 0 ? path : path.substring(i + 1);
}

/// Todos los audios de una carpeta (y sus subcarpetas).
Future<List<LocalEntry>> listAudio(String folder) async {
  final root = Directory(folder);
  if (!await root.exists()) return const [];
  final out = <LocalEntry>[];
  final sep = Platform.pathSeparator;
  await for (final e in root.list(recursive: true, followLinks: false).handleError((_) {})) {
    if (e is! File || !isAudioName(e.path)) continue;
    try {
      final st = await e.stat();
      final dir = e.parent.path;
      var rel = dir.length > root.path.length ? dir.substring(root.path.length) : '';
      while (rel.startsWith(sep) || rel.startsWith('/')) {
        rel = rel.substring(1);
      }
      out.add(LocalEntry(e.path, baseName(e.path), st.size,
          st.modified.millisecondsSinceEpoch, dir, rel.replaceAll('\\', '/')));
    } catch (_) {}
  }
  return out;
}

Future<LocalEntry?> statFile(String path) async {
  final f = File(path);
  if (!await f.exists()) return null;
  final st = await f.stat();
  return LocalEntry(path, baseName(path), st.size, st.modified.millisecondsSinceEpoch,
      f.parent.path, '');
}

Future<Directory> _keptDir() async {
  final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}locales');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Android: el selector de archivos entrega una copia temporal; se guarda una
/// copia propia de la app para que siga disponible. En Windows se usa el original.
Future<String> keepCopy(String path, String name) async {
  if (!Platform.isAndroid) return path;
  final d = await _keptDir();
  var target = '${d.path}${Platform.pathSeparator}$name';
  var n = 1;
  while (await File(target).exists()) {
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    target = '${d.path}${Platform.pathSeparator}$stem ($n)$ext';
    n++;
  }
  await File(path).copy(target);
  return target;
}

/// Solo en Android hay copias propias: en Windows, una carpeta del usuario llamada
/// "locales" no se toca (en Android, tampoco las del almacenamiento: /storage/…).
bool isKeptCopy(String path) =>
    Platform.isAndroid && !path.startsWith('/storage/') && path.contains('/locales/');

Future<void> deleteKept(String path) async {
  if (!isKeptCopy(path)) return;
  try {
    await File(path).delete();
  } catch (_) {}
}

const _canal = MethodChannel('reproductor/navegador');

/// Abre [dir] en el explorador de archivos del equipo (Windows: con [file] señalado).
/// false = no se pudo (en Android depende del gestor de archivos instalado).
Future<bool> openFolder(String dir, {String? file}) async {
  try {
    if (Platform.isAndroid) {
      return await _canal.invokeMethod<bool>('abrirCarpeta', {'ruta': dir}) ?? false;
    }
    if (!Platform.isWindows) return false;
    final d = dir.replaceAll('/', r'\');
    if (!await Directory(d).exists()) return false;
    if (file != null && await File(file).exists()) {
      await Process.start('explorer.exe', ['/select,', file.replaceAll('/', r'\')]);
    } else {
      await Process.start('explorer.exe', [d]);
    }
    return true;
  } catch (_) {
    return false;
  }
}

Stream<List<int>> openRead(String path) => File(path).openRead();

