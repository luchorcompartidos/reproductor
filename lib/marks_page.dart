import 'package:flutter/material.dart';

import 'accounts.dart';
import 'library.dart';
import 'library_page.dart';
import 'marks.dart';
import 'player.dart';

Widget _empty(BuildContext context, IconData icon, String text) => Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
        ]),
      ),
    );

/// Fila de algo que ya no está en la biblioteca (se borró, se movió o se quitó la cuenta).
Widget _missing(Mark m, VoidCallback onRemove, {bool folder = false}) => ListTile(
      enabled: false,
      leading: Icon(folder ? Icons.folder_off_outlined : Icons.music_off_outlined),
      title: Text(m.name.isEmpty ? (folder ? 'Carpeta' : 'Canción') : m.name,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('No disponible · ${m.email}', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        tooltip: 'Quitar',
        icon: const Icon(Icons.remove_circle_outline),
        onPressed: onRemove,
      ),
    );

class _Header extends StatelessWidget {
  final String text;
  final List<Track> playable;
  final PlayerController player;
  final List<Widget> extra;
  const _Header(
      {required this.text, required this.playable, required this.player, this.extra = const []});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleSmall)),
          IconButton(
            tooltip: 'Reproducir todo',
            icon: const Icon(Icons.play_arrow),
            onPressed: playable.isEmpty ? null : () => player.playList(playable, 0),
          ),
          IconButton(
            tooltip: 'Aleatorio',
            icon: const Icon(Icons.shuffle),
            onPressed: playable.isEmpty ? null : () => player.playShuffled(playable),
          ),
          ...extra,
        ]),
      );
}

/// Pestaña Recientes: las últimas canciones que sonaron (la más nueva arriba).
class RecentsView extends StatelessWidget {
  final Library library;
  final PlayerController player;
  const RecentsView({super.key, required this.library, required this.player});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: library,
      builder: (context, _) {
        final marks = library.marks!;
        final items = List.of(marks.recents);
        if (items.isEmpty) {
          return _empty(context, Icons.history,
              'Todavía no sonó nada. Acá aparecen las últimas $recentMax canciones que escuches.');
        }
        final tracks = [for (final m in items) library.trackByKey(m.email, m.id)];
        final playable = tracks.whereType<Track>().toList();
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: items.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return _Header(
                text: '${items.length} de $recentMax · deslizá una para quitarla',
                playable: playable,
                player: player,
                extra: [
                  IconButton(
                    tooltip: 'Borrar el historial',
                    icon: const Icon(Icons.delete_sweep_outlined),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Borrar Recientes'),
                          content: const Text('Se borra el historial de este dispositivo. '
                              'No se borra ninguna canción.'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancelar')),
                            FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Borrar')),
                          ],
                        ),
                      );
                      if (ok == true) marks.clearRecents();
                    },
                  ),
                ],
              );
            }
            final m = items[i - 1];
            final t = tracks[i - 1];
            if (t == null) return _missing(m, () => marks.removeRecent(m));
            return Dismissible(
              key: ValueKey('r|${m.key}'),
              onDismissed: (_) => marks.removeRecent(m),
              child: TrackTile(
                library: library,
                track: t,
                showAccount: true,
                onPlay: () => player.playList(playable, playable.indexOf(t)),
              ),
            );
          },
        );
      },
    );
  }
}

/// Pestaña Favoritos: archivos marcados con la estrella.
class FavoritesView extends StatelessWidget {
  final Library library;
  final PlayerController player;
  const FavoritesView({super.key, required this.library, required this.player});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: library,
      builder: (context, _) {
        final marks = library.marks!;
        final items = List.of(marks.favorites);
        if (items.isEmpty) {
          return _empty(
              context,
              Icons.star_border,
              'Todavía no hay favoritos. Tocá la estrella en "Reproduciendo" '
              'o "Agregar a Favoritos" en el detalle de una canción.');
        }
        final tracks = [for (final m in items) library.trackByKey(m.email, m.id)];
        final playable = tracks.whereType<Track>().toList();
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: items.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return _Header(
                text: '${items.length} ${items.length == 1 ? 'favorito' : 'favoritos'}',
                playable: playable,
                player: player,
              );
            }
            final m = items[i - 1];
            final t = tracks[i - 1];
            if (t == null) return _missing(m, () => marks.removeFavorite(m));
            return TrackTile(
              library: library,
              track: t,
              showAccount: true,
              onPlay: () => player.playList(playable, playable.indexOf(t)),
              extra: IconButton(
                tooltip: 'Quitar de Favoritos',
                icon: Icon(Icons.star, color: Theme.of(context).colorScheme.primary),
                onPressed: () => marks.removeFavorite(m),
              ),
            );
          },
        );
      },
    );
  }
}

/// Pestaña Marcadores: carpetas marcadas, para tenerlas a mano.
class BookmarksView extends StatelessWidget {
  final Library library;
  final PlayerController player;
  const BookmarksView({super.key, required this.library, required this.player});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: library,
      builder: (context, _) {
        final marks = library.marks!;
        final items = List.of(marks.bookmarks);
        if (items.isEmpty) {
          return _empty(
              context,
              Icons.bookmark_border,
              'Todavía no hay marcadores. En una carpeta, menú ⋮ → "Agregar a Marcadores", '
              'o mantené apretada una carpeta de la lista → "Agregar a Marcadores".');
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('${items.length} ${items.length == 1 ? 'carpeta' : 'carpetas'}',
                  style: Theme.of(context).textTheme.titleSmall),
            ),
            for (final m in items) _tile(context, marks, m),
          ],
        );
      },
    );
  }

  Widget _tile(BuildContext context, MarksStore marks, Mark m) {
    final Account? a = library.store.accounts.where((x) => x.email == m.email).firstOrNull;
    final idx = a == null ? null : library.indexOf(a);
    final folderId = m.id.isEmpty ? null : m.id;
    final f = folderId == null ? null : idx?.items[folderId];
    if (a == null || idx == null || (folderId != null && f == null)) {
      return _missing(m, () => marks.removeBookmark(m), folder: true);
    }
    final name = folderId == null ? a.title : f!.name;
    final path = folderId == null
        ? '${a.title} · ${a.email}'
        : '${a.title} / ${idx.pathTo(folderId).map((x) => x.name).join(' / ')}';
    final files = folderId == null ? library.countFor(a) : f!.files;
    return ListTile(
      leading: Icon(Icons.folder, color: Color(a.color)),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('$path\n$files ${files == 1 ? 'canción' : 'canciones'}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      isThreeLine: true,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) =>
                FolderPage(library: library, player: player, account: a, folderId: folderId)),
      ),
      trailing: IconButton(
        tooltip: 'Quitar de Marcadores',
        icon: Icon(Icons.bookmark, color: Theme.of(context).colorScheme.primary),
        onPressed: () => marks.removeBookmark(m),
      ),
    );
  }
}
