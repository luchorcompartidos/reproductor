import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'audio_ext.dart';
import 'uploads.dart';

/// Elige archivos de audio. En la web vienen en memoria; en Android/Windows, con ruta.
Future<List<UploadItem>> pickAudioFiles() async {
  final r = await FilePicker.platform.pickFiles(
    allowMultiple: true,
    type: FileType.custom,
    allowedExtensions: audioExtensions,
    withData: kIsWeb,
  );
  if (r == null) return const [];
  return [
    for (final f in r.files)
      if (isAudioName(f.name) && (f.path != null || f.bytes != null))
        UploadItem(f.name, f.size, path: kIsWeb ? null : f.path, bytes: kIsWeb ? f.bytes : null),
  ];
}

/// Elige una carpeta del equipo (no disponible en la web).
Future<String?> pickFolder(String title) async {
  if (kIsWeb) return null;
  return FilePicker.platform.getDirectoryPath(dialogTitle: title);
}
