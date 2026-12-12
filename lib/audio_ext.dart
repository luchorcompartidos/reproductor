/// Extensiones de audio que se aceptan para subir o mapear como "archivo Local".
const audioExtensions = [
  'mp3', 'm4a', 'aac', 'flac', 'ogg', 'oga', 'opus', 'wav', 'wma', 'aif', 'aiff', 'alac', 'mka', 'ape', 'wv',
];

String extOf(String name) {
  final i = name.lastIndexOf('.');
  return i > 0 ? name.substring(i + 1).toLowerCase() : '';
}

bool isAudioName(String name) => audioExtensions.contains(extOf(name));

/// Tipo de archivo para Drive y para el reproductor.
String audioMime(String name) => switch (extOf(name)) {
      'mp3' => 'audio/mpeg',
      'm4a' || 'alac' => 'audio/mp4',
      'aac' => 'audio/aac',
      'flac' => 'audio/flac',
      'ogg' || 'oga' => 'audio/ogg',
      'opus' => 'audio/opus',
      'wav' => 'audio/wav',
      'wma' => 'audio/x-ms-wma',
      'aif' || 'aiff' => 'audio/aiff',
      'mka' => 'audio/x-matroska',
      'ape' => 'audio/ape',
      'wv' => 'audio/wavpack',
      _ => 'audio/mpeg',
    };
