import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'audio_ext.dart';
import 'cast_ui.dart';
import 'library.dart';
import 'library_page.dart';
import 'local_files.dart';
import 'nav.dart';
import 'player.dart';
import 'player_page.dart';
import 'playlists_page.dart';
import 'selection.dart';

/// Archivos de audio del dispositivo, mapeados sin subirlos a Google ("archivo Local").
class LocalPage extends StatelessWidget {
  final Library library;
  final PlayerController player;
  const LocalPage({super.key, required this.library, required this.player});

  Future<void> _addFolder(BuildContext context) async {
    final local = library.local!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: 'Carpeta con música de este dispositivo');
      if (dir == null) return;
      final n = await local.addFolder(dir);
      messenger.showSnackBar(SnackBar(
          content: Text(n == 0
              ? 'La carpeta se agregó, pero no tiene audios (o falta permiso para leerla)'
              : 'Carpeta agregada: $n ${n == 1 ? 'canción' : 'canciones'} ($localLabel)')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo agregar la carpeta: $e')));
    }
  }

  Future<void> _addFiles(BuildContext context) async {
    final local = library.local!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: audioExtensions,
      );
      if (r == null) return;
      final n = await local.addFiles([
        for (final f in r.files)
          if (f.path != null) (f.path!, f.name)
      ]);
      messenger.showSnackBar(SnackBar(
          content: Text('Agregados: $n ${n == 1 ? 'archivo' : 'archivos'} ($localLabel)')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudieron agregar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
    final local = library.local!;
    return AnimatedBuilder(
      animation: Listenable.merge([library, local, player.nowPlaying]),
      builder: (context, _) {
        final tracks = library.localTracks
          ..sort((a, b) {
            final f = a.folderId.toLowerCase().compareTo(b.folderId.toLowerCase());
            return f != 0 ? f : a.item.name.toLowerCase().compareTo(b.item.name.toLowerCase());
          });
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          bottomNavigationBar: AppNavBar(player: player),
          appBar: AppBar(
            title: const Text('Archivos locales'),
            actions: [
              CastButton(player: player),
              local.scanning
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(
                      tooltip: 'Actualizar (volver a leer las carpetas)',
                      icon: const Icon(Icons.refresh),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await local.scan();
                        messenger.showSnackBar(SnackBar(
                            content: Text(
                                'Actualizado · ${local.files.length} archivos locales')));
                      },
                    ),
              IconButton(
                tooltip: 'Reproducir todo',
                icon: const Icon(Icons.play_arrow),
                onPressed: tracks.isEmpty ? null : () => player.playList(tracks, 0, source: 'local'),
              ),
              IconButton(
                tooltip: 'Aleatorio',
                icon: const Icon(Icons.shuffle),
                onPressed: tracks.isEmpty ? null : () => player.playShuffled(tracks, source: 'local'),
              ),
              if (library.lists != null)
                IconButton(
                  tooltip: 'Agregar todo a una lista',
                  icon: const Icon(Icons.playlist_add),
                  onPressed:
                      tracks.isEmpty ? null : () => addToPlaylist(context, library.lists!, tracks),
                ),
            ],
          ),
          floatingActionButton: sel.active ? null : FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('Agregar'),
            onPressed: () async {
              final v = await showModalBottomSheet<String>(
                context: context,
                showDragHandle: true,
                builder: (ctx) => SafeArea(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(
                      leading: const Icon(Icons.create_new_folder_outlined),
                      title: const Text('Agregar una carpeta'),
                      subtitle: const Text('Se lee en su lugar; "Actualizar" trae lo nuevo'),
                      onTap: () => Navigator.pop(ctx, 'folder'),
                    ),
                    ListTile(
                      leading: const Icon(Icons.audio_file_outlined),
                      title: const Text('Agregar archivos'),
                      subtitle: const Text('En Android se guarda una copia dentro de la app'),
                      onTap: () => Navigator.pop(ctx, 'files'),
                    ),
                  ]),
                ),
              );
              if (!context.mounted) return;
              if (v == 'folder') await _addFolder(context);
              if (v == 'files') await _addFiles(context);
            },
          ),
          body: SelectionBody(
            sel: sel,
            library: library,
            player: player,
            source: 'local',
            items: [for (final t in tracks) SelItem.track(t)],
            child: ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              Card(
                margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                color: scheme.secondaryContainer,
                child: const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Estos son archivos locales'),
                  subtitle: Text('Están solo en este dispositivo: no se suben a Google ni '
                      'aparecen en otros equipos. Se pueden reproducir y sumar a listas; '
                      'en la biblioteca y en las listas se marcan como "$localLabel".'),
                ),
              ),
              if (local.error != null)
                ListTile(
                  leading: Icon(Icons.error_outline, color: scheme.error),
                  title: Text(local.error!, style: TextStyle(color: scheme.error)),
                ),
              if (local.sources.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text('Ubicaciones agregadas',
                      style: Theme.of(context).textTheme.titleSmall),
                ),
                for (final s in local.sources)
                  ListTile(
                    dense: true,
                    leading: Icon(s.folder ? Icons.folder_outlined : Icons.audio_file_outlined),
                    title: Text(local.displayName(s),
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      tooltip: 'Quitar (no borra el archivo original)',
                      icon: const Icon(Icons.close),
                      onPressed: () => local.removeSource(s),
                    ),
                  ),
                const Divider(),
              ],
              if (tracks.isEmpty && !local.scanning)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Todavía no hay archivos locales. Tocá "Agregar" para elegir '
                      'una carpeta o archivos de audio de este dispositivo.',
                      textAlign: TextAlign.center),
                ),
              if (tracks.isNotEmpty && !sel.active)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: sel.start,
                    icon: const Icon(Icons.checklist),
                    label: const Text('Seleccionar varias'),
                  ),
                ),
              for (var i = 0; i < tracks.length; i++)
                TrackTile(
                  library: library,
                  track: tracks[i],
                  showAccount: false,
                  selection: sel,
                  playing: player.isPlayingFrom('local', tracks[i]),
                  onPlay: () => player.playList(tracks, i, source: 'local'),
                ),
            ],
          )),
        );
      },
    );
  }
}
