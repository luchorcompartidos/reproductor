import 'package:flutter/material.dart';

import 'accounts.dart';
import 'library.dart';
import 'library_page.dart';
import 'marks.dart';
import 'ops_ui.dart';
import 'player.dart';
import 'selection.dart';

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
Widget _missing(Mark m, VoidCallback onRemove, {bool folder = false, Widget? handle}) => ListTile(
      enabled: false,
      leading: Icon(folder ? Icons.folder_off_outlined : Icons.music_off_outlined),
      title: Text(m.name.isEmpty ? (folder ? 'Carpeta' : 'Canción') : m.name,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('No disponible · ${m.email}', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Quitar',
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: onRemove,
        ),
        if (handle != null) handle,
      ]),
    );

class _Header extends StatelessWidget {
  final String text;
  final List<Track> playable;
  final PlayerController player;
  final String source;
  final Selection sel;
  final List<Widget> extra;
  const _Header(
      {required this.text,
      required this.playable,
      required this.player,
      required this.source,
      required this.sel,
      this.extra = const []});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleSmall)),
          IconButton(
            tooltip: 'Reproducir todo',
            icon: const Icon(Icons.play_arrow),
            onPressed: playable.isEmpty ? null : () => player.playList(playable, 0, source: source),
          ),
          IconButton(
            tooltip: 'Aleatorio',
            icon: const Icon(Icons.shuffle),
            onPressed: playable.isEmpty ? null : () => player.playShuffled(playable, source: source),
          ),
          IconButton(
            tooltip: 'Seleccionar varias',
            icon: const Icon(Icons.checklist),
            onPressed: playable.isEmpty ? null : sel.start,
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
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
    return AnimatedBuilder(
      animation: Listenable.merge([library, player.nowPlaying]),
      builder: (context, _) {
        final marks = library.marks!;
        final items = List.of(marks.recents);
        if (items.isEmpty) {
          return _empty(context, Icons.history,
              'Todavía no sonó nada. Acá aparecen las últimas $recentMax canciones que escuches.');
        }
        final tracks = [for (final m in items) library.trackByKey(m.email, m.id)];
        final playable = tracks.whereType<Track>().toList();
        return SelectionBody(
            sel: sel,
            library: library,
            player: player,
            source: 'recents',
            items: [for (final t in playable) SelItem.track(t)],
            extra: [
              SelAction(Icons.history_toggle_off, 'Quitar de Recientes',
                  (chosen) => marks.removeRecents({for (final i in chosen) '${i.email}|${i.id}'})),
            ],
            child: ListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: items.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return _Header(
                text: '${items.length} de $recentMax · deslizá una para quitarla',
                playable: playable,
                player: player,
                source: 'recents',
                sel: sel,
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
              direction: sel.active ? DismissDirection.none : DismissDirection.horizontal,
              onDismissed: (_) => marks.removeRecent(m),
              child: TrackTile(
                library: library,
                track: t,
                showAccount: true,
                onPlay: () => player.playList(playable, playable.indexOf(t),
                    source: 'recents'),
                selection: sel,
                playing: player.isPlayingFrom('recents', t),
              ),
            );
          },
        ));
      },
    );
  }
}

/// Pestaña Favoritos: archivos marcados con la estrella. Se ordenan arrastrando con ≡.
class FavoritesView extends StatelessWidget {
  final Library library;
  final PlayerController player;
  const FavoritesView({super.key, required this.library, required this.player});

  @override
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
    return AnimatedBuilder(
      animation: Listenable.merge([library, player.nowPlaying]),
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
        return SelectionBody(
            sel: sel,
            library: library,
            player: player,
            source: 'favs',
            items: [for (final t in playable) SelItem.track(t)],
            child: ReorderableListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          buildDefaultDragHandles: false,
          header: _Header(
            text: '${items.length} ${items.length == 1 ? 'favorito' : 'favoritos'}',
            playable: playable,
            player: player,
            source: 'favs',
            sel: sel,
          ),
          itemCount: items.length,
          onReorder: marks.moveFavorite,
          itemBuilder: (context, i) {
            final m = items[i];
            final t = tracks[i];
            final key = ValueKey('f|${m.key}');
            final handle = ReorderableDragStartListener(
              index: i,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                child: Icon(Icons.drag_handle),
              ),
            );
            if (t == null) {
              return KeyedSubtree(
                key: key,
                child: _missing(m, () => marks.removeFavorite(m),
                    handle: sel.active ? null : handle),
              );
            }
            return TrackTile(
              key: key,
              library: library,
              track: t,
              showAccount: true,
              onPlay: () => player.playList(playable, playable.indexOf(t),
                    source: 'favs'),
                selection: sel,
                playing: player.isPlayingFrom('favs', t),
              extra: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Quitar de Favoritos',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => marks.removeFavorite(m),
                ),
                handle,
              ]),
            );
          },
        ));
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
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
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
        return SelectionBody(
          sel: sel,
          library: library,
          player: player,
          items: items.map(_selItem).whereType<SelItem>().toList(),
          child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(children: [
                Expanded(
                  child: Text('${items.length} ${items.length == 1 ? 'carpeta' : 'carpetas'}',
                      style: Theme.of(context).textTheme.titleSmall),
                ),
                IconButton(
                  tooltip: 'Seleccionar varias',
                  icon: const Icon(Icons.checklist),
                  onPressed: sel.start,
                ),
              ]),
            ),
            for (final m in items) _tile(context, sel, marks, m),
          ],
        ));
      },
    );
  }

  /// La carpeta marcada (o la cuenta entera), si sigue en la biblioteca.
  SelItem? _selItem(Mark m) {
    final a = library.store.accounts.where((x) => x.email == m.email).firstOrNull;
    final idx = a == null ? null : library.indexOf(a);
    if (a == null || idx == null) return null;
    if (m.id.isEmpty) return SelItem.folder(a, null, a.title);
    final f = idx.items[m.id];
    return f == null ? null : SelItem.folder(a, m.id, f.name);
  }

  Widget _tile(BuildContext context, Selection sel, MarksStore marks, Mark m) {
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
    final item = SelItem.folder(a, folderId, name);
    return RowHighlight(
      selected: sel.has(item),
      child: ListTile(
      leading: rowLeading(context, Icon(Icons.folder, color: Color(a.color)),
          selecting: sel.active, selected: sel.has(item), size: 24),
      onLongPress: sel.active
          ? () => sel.toggle(item)
          : f == null
              ? () => sel.start(item)
              : () => showFolderActions(context, library, a, f, onSelect: () => sel.start(item)),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: folderSubtitle(
          library, a.email, folderId, '$path\n$files ${files == 1 ? 'canción' : 'canciones'}',
          maxLines: 2),
      isThreeLine: true,
      onTap: sel.active ? () => sel.toggle(item) : () => Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) =>
                FolderPage(library: library, player: player, account: a, folderId: folderId)),
      ),
      trailing: sel.active ? null : IconButton(
        tooltip: 'Quitar de Marcadores',
        icon: const Icon(Icons.bookmark_remove_outlined),
        onPressed: () => marks.removeBookmark(m),
      ),
      ),
    );
  }
}
