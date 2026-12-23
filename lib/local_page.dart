import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'audio_ext.dart';
import 'cast_ui.dart';
import 'library.dart';
import 'library_page.dart';
import 'local_files.dart';
import 'local_io/local_io.dart' as io;
import 'nav.dart';
import 'open_ui.dart';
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
                    onTap: s.folder ? () => openLocalFolderInApp(context, library, s.path) : null,
                    onLongPress:
                        s.folder ? () => showLocalFolderActions(context, library, s.path) : null,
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

/// Una carpeta de este dispositivo: sus subcarpetas con audio y sus canciones.
class LocalFolderPage extends StatelessWidget {
  final Library library;
  final PlayerController player;
  final String dir;
  const LocalFolderPage(
      {super.key, required this.library, required this.player, required this.dir});

  @override
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
    final sep = dir.contains('\\') ? '\\' : '/';
    // Sin la barra final, salvo la raíz de una unidad ("D:\").
    final here = dir.length > 3 && dir.endsWith(sep) ? dir.substring(0, dir.length - 1) : dir;
    final prefix = here.endsWith(sep) ? here : '$here$sep';
    final source = 'localdir|$here';
    final kept = io.isKeptCopy(prefix);
    int byName(Track a, Track b) =>
        a.item.name.toLowerCase().compareTo(b.item.name.toLowerCase());
    return AnimatedBuilder(
      animation: Listenable.merge([library, library.local, player.nowPlaying]),
      builder: (context, _) {
        final songs = <Track>[];
        final below = <Track>[];
        final subs = <String, int>{}; // subcarpeta → canciones (a cualquier nivel)
        for (final t in library.localTracks) {
          if (t.folderId == here) {
            songs.add(t);
          } else if (t.folderId.startsWith(prefix)) {
            below.add(t);
            final name = t.folderId.substring(prefix.length).split(sep).first;
            subs[name] = (subs[name] ?? 0) + 1;
          }
        }
        songs.sort(byName);
        below.sort((a, b) {
          final f = a.folderId.toLowerCase().compareTo(b.folderId.toLowerCase());
          return f != 0 ? f : byName(a, b);
        });
        final all = [...songs, ...below];
        final names = subs.keys.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        final base = io.baseName(here);
        return Scaffold(
          bottomNavigationBar: AppNavBar(player: player),
          appBar: AppBar(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(kept ? 'Archivos agregados sueltos' : (base.isEmpty ? here : base),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(kept ? localLabel : '$localLabel · $here',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall),
            ]),
            actions: [
              CastButton(player: player),
              IconButton(
                tooltip: 'Reproducir todo (con subcarpetas)',
                icon: const Icon(Icons.play_arrow),
                onPressed: all.isEmpty ? null : () => player.playList(all, 0, source: source),
              ),
              IconButton(
                tooltip: 'Aleatorio (con subcarpetas)',
                icon: const Icon(Icons.shuffle),
                onPressed: all.isEmpty ? null : () => player.playShuffled(all, source: source),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'select') sel.start();
                  if (v == 'list') addToPlaylist(context, library.lists!, all);
                  if (v == 'explorer') openInExplorer(context, here);
                  if (v == 'copy') copyText(context, here, 'Ruta de la carpeta copiada');
                },
                itemBuilder: (_) => [
                  if (songs.isNotEmpty)
                    const PopupMenuItem(value: 'select', child: Text('Seleccionar varias')),
                  if (library.lists != null && all.isNotEmpty)
                    const PopupMenuItem(value: 'list', child: Text('Agregar todo a una lista')),
                  if (!kept) ...[
                    const PopupMenuItem(
                        value: 'explorer', child: Text('Abrir en el explorador de archivos')),
                    const PopupMenuItem(value: 'copy', child: Text('Copiar ruta de la carpeta')),
                  ],
                ],
              ),
            ],
          ),
          body: all.isEmpty
              ? const Center(child: Text('No hay canciones en esta carpeta.'))
              : SelectionBody(
                  sel: sel,
                  library: library,
                  player: player,
                  source: source,
                  items: [for (final t in songs) SelItem.track(t)],
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      for (final n in names)
                        ListTile(
                          enabled: !sel.active,
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(n, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${subs[n]} ${subs[n] == 1 ? 'canción' : 'canciones'}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => openLocalFolderInApp(context, library, '$prefix$n'),
                          onLongPress: () =>
                              showLocalFolderActions(context, library, '$prefix$n'),
                        ),
                      if (names.isNotEmpty && songs.isNotEmpty) const Divider(),
                      for (var i = 0; i < songs.length; i++)
                        TrackTile(
                          library: library,
                          track: songs[i],
                          showAccount: false,
                          selection: sel,
                          playing: player.isPlayingFrom(source, songs[i]),
                          onPlay: () => player.playList(songs, i, source: source),
                        ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
