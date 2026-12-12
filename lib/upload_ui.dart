import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'accounts.dart';
import 'auth_help.dart';
import 'library.dart';
import 'local_io/local_io.dart' as io;
import 'pickers.dart';
import 'uploads.dart';

/// "Subir aquí": elige audios (archivos o una carpeta) y los sube a [parentId] de [a].
Future<void> startUpload(BuildContext context, Library library, Account a, String parentId,
    String parentName) async {
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text('Subir a "$parentName"', style: Theme.of(ctx).textTheme.titleMedium),
          subtitle: Text('${a.title} · solo archivos de audio'),
        ),
        ListTile(
          leading: const Icon(Icons.audio_file_outlined),
          title: const Text('Elegir archivos de audio'),
          onTap: () => Navigator.pop(ctx, 'files'),
        ),
        if (!kIsWeb)
          ListTile(
            leading: const Icon(Icons.drive_folder_upload_outlined),
            title: const Text('Elegir una carpeta'),
            subtitle: const Text('Se crea con su nombre y sus subcarpetas; solo se suben los audios'),
            onTap: () => Navigator.pop(ctx, 'folder'),
          ),
      ]),
    ),
  );
  if (choice == null) return;

  List<UploadItem> items;
  try {
    if (choice == 'files') {
      items = await pickAudioFiles();
    } else {
      final dir = await pickFolder('Carpeta para subir');
      if (dir == null) return;
      if (!await io.ensureReadPermission()) {
        messenger.showSnackBar(const SnackBar(
            content: Text('Sin permiso para leer la música del dispositivo')));
        return;
      }
      items = await folderItems(dir);
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('No se pudieron elegir los archivos: $e')));
    return;
  }
  if (items.isEmpty) {
    messenger.showSnackBar(
        const SnackBar(content: Text('No se encontraron archivos de audio para subir')));
    return;
  }
  if (!context.mounted) return;
  final total = items.fold<int>(0, (s, i) => s + i.size);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Subir a Google Drive'),
      content: Text('${items.length} ${items.length == 1 ? 'audio' : 'audios'} '
          '(${formatBytes(total)}) a "$parentName" de ${a.title}.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Subir')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await _runUpload(context, library, a, parentId, parentName, items, allowGrant: true);
}

Future<void> _runUpload(BuildContext context, Library library, Account a, String parentId,
    String parentName, List<UploadItem> items,
    {required bool allowGrant}) async {
  final messenger = ScaffoldMessenger.of(context);
  final up = Uploader(library.store, a);
  final status = ValueNotifier<(int, int, String)>((0, items.length, ''));
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Subiendo…'),
      content: ValueListenableBuilder<(int, int, String)>(
        valueListenable: status,
        builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
          LinearProgressIndicator(value: v.$2 == 0 ? null : v.$1 / v.$2),
          const SizedBox(height: 12),
          Text('${v.$1} de ${v.$2}${v.$3.isEmpty ? '' : '\n${v.$3}'}',
              maxLines: 3, overflow: TextOverflow.ellipsis),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => up.cancelled = true, child: const Text('Cancelar')),
      ],
    ),
  );
  Object? error;
  var done = 0;
  try {
    done = await up.run(parentId, items, (d, t, n) {
      done = d;
      status.value = (d, t, n);
    });
  } catch (e) {
    error = e;
  }
  nav.pop();
  status.dispose();

  if (done > 0) {
    // Lo subido aparece al leer los cambios de la cuenta.
    library.refresh(a).then((_) {}, onError: (_) {});
  }
  if (error == null) {
    messenger.showSnackBar(SnackBar(
        content: Text('Se ${done == 1 ? 'subió 1 audio' : 'subieron $done audios'} '
            'a "$parentName". Ya aparecen en la biblioteca.')));
    return;
  }
  if (error is UploadCancelled) {
    messenger.showSnackBar(SnackBar(content: Text('Subida cancelada ($done subidos)')));
    return;
  }
  if (error is NeedsWritePermission && allowGrant && context.mounted) {
    final grant = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.lock_open),
        title: const Text('Falta permiso para subir'),
        content: Text('${a.title} se conectó solo para escuchar. Para subir música, '
            'Google tiene que darle permiso para modificar archivos de Drive. '
            'Se abre Google: elegí ${a.email} y aceptá el permiso.'
            '${kIsWeb ? '\n\nAl volver, tocá Subir otra vez.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Dar permiso')),
        ],
      ),
    );
    if (grant != true) return;
    try {
      final back = await requestWritePermission(library.store, a);
      if (back && context.mounted) {
        // Windows: el permiso vuelve enseguida y se sigue con lo que faltaba.
        await _runUpload(context, library, a, parentId, parentName, items.sublist(done),
            allowGrant: false);
      } else if (!kIsWeb && context.mounted) {
        // Android: Google sigue en el navegador; por si Chrome no muestra la cuenta.
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Esperando a Google…'),
            content: const Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Aceptá el permiso en el navegador y tocá "Volver al Reproductor". '
                  'Después, tocá Subir otra vez.'),
              SizedBox(height: 12),
              AuthHelp(),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido')),
            ],
          ),
        );
      } else {
        messenger.showSnackBar(const SnackBar(
            content: Text('Cuando vuelvas de Google, tocá Subir otra vez.')));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo dar el permiso: $e')));
    }
    return;
  }
  final msg = error is NeedsWritePermission
      ? 'Google sigue sin dar permiso para subir a ${a.title}. Probá "Volver a conectar" la cuenta.'
      : error is NeedsReconnect
          ? '${a.title}: hay que volver a conectar la cuenta'
          : '$error';
  messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text('Se subieron $done de ${items.length}. $msg')));
}
