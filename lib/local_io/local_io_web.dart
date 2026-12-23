
/// Web: el navegador no deja volver a abrir un archivo del equipo después.
const bool localSupported = false;
const bool foldersSupported = false;

class LocalEntry {
  final String path;
  final String name;
  final int size;
  final int modified;
  final String dir;
  final String relDir;
  LocalEntry(this.path, this.name, this.size, this.modified, this.dir, this.relDir);
}

Future<bool> ensureReadPermission() async => true;

Future<List<LocalEntry>> listAudio(String folder) async => const [];

Future<LocalEntry?> statFile(String path) async => null;

Future<String> keepCopy(String path, String name) async => path;

Future<void> deleteKept(String path) async {}

Future<bool> openFolder(String dir, {String? file}) async => false;

bool isKeptCopy(String path) => false;

Stream<List<int>> openRead(String path) => throw UnsupportedError('web');

String dirName(String path) => '';

String baseName(String path) => path;

