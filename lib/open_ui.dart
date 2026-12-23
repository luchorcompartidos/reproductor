import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'accounts.dart';
import 'drive_index.dart';
import 'library.dart';
import 'library_page.dart';
import 'local_io/local_io.dart' as io;
import 'local_page.dart';

/// Abrir la carpeta de una canción (en la app, en Google Drive o en el explorador de
/// archivos) y copiar enlaces o rutas.

String driveFileLink(String id) => 'https://drive.google.com/file/d/$id/view';

/// Enlace directo a una carpeta de Drive (null = agrupación propia de la app, sin enlace).
String? driveFolderLink(String? id) => id == null || id.isEmpty || id.startsWith('__')
    ? null
    : 'https://drive.google.com/drive/folders/$id';

/// Enlace a la carpeta que contiene [it] (null si Drive no la informa: compartidos sueltos).
String? driveParentLink(Library library, Account a, DriveItem it) =>
    driveFolderLink(library.indexOf(a)?.parentOf[it.id]) ?? driveFolderLink(it.parent);

/// Abre [link] en Google Drive con la cuenta [a] (en el navegador puede haber varias).
Future<void> openInDrive(BuildContext context, Account a, String link) async {
  final messenger = ScaffoldMessenger.of(context);
  final uri = Uri.parse(link).replace(queryParameters: {'authuser': a.email});
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok) {
    messenger.showSnackBar(const SnackBar(
        content: Text('No se pudo abrir Google Drive. Probá con «Copiar enlace».')));
  }
}

Future<void> copyText(BuildContext context, String text, String done) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(SnackBar(content: Text(done)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('No se pudo copiar: $e')));
  }
}

/// Abre una carpeta de una cuenta dentro de la app.
void openFolderInApp(BuildContext context, Library library, Account a, String folderId) {
  final player = library.player;
  if (player == null) return;
  Navigator.push(
    context,
    MaterialPageRoute<void>(
        builder: (_) =>
            FolderPage(library: library, player: player, account: a, folderId: folderId)),
  );
}

/// Abre una carpeta de este dispositivo dentro de la app.
void openLocalFolderInApp(BuildContext context, Library library, String dir) {
  final player = library.player;
  if (player == null) return;
  Navigator.push(
    context,
    MaterialPageRoute<void>(
        builder: (_) => LocalFolderPage(library: library, player: player, dir: dir)),
  );
}

/// Abre una carpeta de este dispositivo en el explorador de archivos (en Windows, con
/// [file] señalado). Si no se puede, deja la ruta copiada.
Future<void> openInExplorer(BuildContext context, String dir, {String? file}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await io.openFolder(dir, file: file)) return;
  var copied = true;
  try {
    await Clipboard.setData(ClipboardData(text: dir));
  } catch (_) {
    copied = false;
  }
  messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text('No se pudo abrir el explorador de archivos en esa carpeta.'
          '${copied ? ' La ruta quedó copiada.' : ''}')));
}

/// Botones del detalle de una canción: abrir su carpeta y copiar enlaces o rutas.
class LocationActions extends StatelessWidget {
  final Library library;
  final Track track;

  /// Pantalla desde la que se abrió el detalle (el detalle se cierra al elegir).
  final BuildContext host;
  const LocationActions(
      {super.key, required this.library, required this.track, required this.host});

  @override
  Widget build(BuildContext context) {
    final t = track;
    final it = t.item;
    final a = t.account;

    Widget button(IconData icon, String label, VoidCallback action) => FilledButton.tonalIcon(
          onPressed: () {
            Navigator.pop(context);
            action();
          },
          icon: Icon(icon),
          label: Text(label),
        );

    final buttons = <Widget>[];
    if (t.isLocal) {
      final dir = it.parent ?? '';
      if (dir.isEmpty) return const SizedBox.shrink();
      buttons.add(button(Icons.folder_open, 'Abrir carpeta en Reproductor',
          () => openLocalFolderInApp(host, library, dir)));
      // Las copias que guarda la app en Android están en su espacio privado.
      if (!io.isKeptCopy(it.id)) {
        buttons.addAll([
          button(Icons.open_in_new, 'Abrir carpeta en el explorador de archivos',
              () => openInExplorer(host, dir, file: it.id)),
          button(Icons.copy, 'Copiar ruta del archivo',
              () => copyText(host, it.id, 'Ruta del archivo copiada')),
          button(Icons.copy_all, 'Copiar ruta de la carpeta',
              () => copyText(host, dir, 'Ruta de la carpeta copiada')),
        ]);
      }
    } else {
      final parent = library.indexOf(a)?.parentOf[it.id];
      final folder = driveParentLink(library, a, it);
      final file = driveFileLink(it.id);
      if (parent != null) {
        buttons.add(button(Icons.folder_open, 'Abrir carpeta en Reproductor',
            () => openFolderInApp(host, library, a, parent)));
      }
      if (folder != null) {
        buttons.add(button(Icons.drive_folder_upload_outlined, 'Abrir carpeta en Google Drive',
            () => openInDrive(host, a, folder)));
      }
      buttons.add(button(Icons.open_in_new, 'Abrir archivo en Google Drive',
          () => openInDrive(host, a, file)));
      if (folder != null) {
        buttons.add(button(Icons.link, 'Copiar enlace de la carpeta',
            () => copyText(host, folder, 'Enlace de la carpeta copiado')));
      }
      buttons.add(button(Icons.link, 'Copiar enlace del archivo',
          () => copyText(host, file, 'Enlace del archivo copiado')));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 16),
      Text(t.isLocal ? 'Ubicación en este dispositivo' : 'Ubicación y enlaces',
          style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: buttons),
    ]);
  }
}

/// Opciones de una carpeta de este dispositivo (mantener apretada).
Future<void> showLocalFolderActions(BuildContext context, Library library, String dir) async {
  final v = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(io.baseName(dir), maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(dir),
          ),
          ListTile(
            leading: const Icon(Icons.folder_open),
            title: const Text('Abrir carpeta en Reproductor'),
            onTap: () => Navigator.pop(ctx, 'open'),
          ),
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: const Text('Abrir en el explorador de archivos'),
            onTap: () => Navigator.pop(ctx, 'explorer'),
          ),
          ListTile(
            leading: const Icon(Icons.copy),
            title: const Text('Copiar ruta de la carpeta'),
            onTap: () => Navigator.pop(ctx, 'copy'),
          ),
        ]),
      ),
    ),
  );
  if (!context.mounted) return;
  if (v == 'open') openLocalFolderInApp(context, library, dir);
  if (v == 'explorer') await openInExplorer(context, dir);
  if (v == 'copy') await copyText(context, dir, 'Ruta de la carpeta copiada');
}
