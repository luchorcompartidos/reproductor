import 'cast_ui.dart';
import 'package:flutter/material.dart';

import 'library.dart';
import 'library_page.dart';
import 'offline_page.dart';
import 'nav.dart';
import 'player.dart';
import 'two_line_title.dart';
import 'player_page.dart';
import 'playlists.dart';
import 'selection.dart';

String _two(int n) => n.toString().padLeft(2, '0');

Future<String?> _askName(BuildContext context, {String title = 'Lista nueva', String initial = ''}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Nombre de la lista'),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Guardar')),
      ],
    ),
  );
}

/// Elegir (o crear) una lista y agregarle [tracks]. Devuelve false si se canceló.
Future<bool> addToPlaylist(
    BuildContext context, PlaylistStore lists, List<Track> tracks) async {
  if (tracks.isEmpty) return false;
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
                tracks.length == 1
                    ? 'Agregar "${tracks.first.title}" a…'
                    : 'Agregar ${tracks.length} canciones a…',
                style: Theme.of(ctx).textTheme.titleMedium),
          ),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Lista nueva…'),
            onTap: () => Navigator.pop(ctx, 'new'),
          ),
          for (final p in lists.playlists)
            ListTile(
              leading: Icon(p.isFavorite ? Icons.star : Icons.queue_music,
                  color: p.isFavorite ? Colors.amber : null),
              title: Text(p.name),
              subtitle: Text('${p.items.length} canciones'),
              onTap: () => Navigator.pop(ctx, p),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return false;
  Playlist? target;
  if (choice == 'new') {
    final name = await _askName(context);
    if (name == null) return false;
    target = lists.create(name);
  } else if (choice is Playlist) {
    target = choice;
  }
  if (target == null) return false;
  final n = lists.addTracks(target, tracks);
  messenger.showSnackBar(SnackBar(
      content: Text(n == 0
          ? 'Ya estaban en "${target.name}"'
          : 'Agregadas a "${target.name}": $n')));
  return true;
}

/// Pestaña Listas.
class PlaylistsView extends StatelessWidget {
  final PlaylistStore lists;
  final Library library;
  final PlayerController player;
  const PlaylistsView(
      {super.key, required this.lists, required this.library, required this.player});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([lists, library]),
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final main = lists.mainAccount;
        final l = lists.lastSync;
        final status = main == null
            ? 'Conectá una cuenta para guardar las listas en Drive.'
            : lists.syncing
                ? 'Sincronizando con ${main.title}…'
                : (lists.syncError ??
                    'Se guardan en ${main.title} (carpeta oculta + "$backupName")'
                        '${l == null ? '' : ' · sincronizado ${_two(l.hour)}:${_two(l.minute)}'}');
        final favs = lists.favorites;
        final rest = lists.others;
        final manual = lists.sort == PlaylistSort.manual;

        Widget card(Playlist p, int dragIndex) => Card(
              key: ValueKey(p.id),
              child: ListTile(
                contentPadding: const EdgeInsets.only(left: 16, right: 4),
                leading: const Icon(Icons.queue_music),
                title: Text(p.name),
                subtitle: Text('${p.items.length} '
                    '${p.items.length == 1 ? 'canción' : 'canciones'}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: p.isFavorite ? 'Quitar de Favoritas' : 'Marcar como Favorita',
                    icon: Icon(p.isFavorite ? Icons.star : Icons.star_border,
                        color: p.isFavorite ? Colors.amber : null),
                    onPressed: () => lists.toggleFavorite(p),
                  ),
                  IconButton(
                    tooltip: 'Reproducir',
                    icon: const Icon(Icons.play_arrow),
                    onPressed: () {
                      final tracks = resolve(library, p);
                      if (tracks.isNotEmpty) player.playList(tracks, 0, source: 'list|${p.id}');
                    },
                  ),
                  ReorderableDragStartListener(
                    index: dragIndex,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                      child: Icon(Icons.drag_handle),
                    ),
                  ),
                ]),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => PlaylistPage(
                        lists: lists, library: library, player: player, playlistId: p.id),
                  ),
                ),
              ),
            );

        Widget label(String text) => Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
              child: Text(text,
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            );

        Widget dragged(Widget child, int _, Animation<double> __) =>
            Material(elevation: 6, color: Colors.transparent, child: child);

        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              sliver: SliverList.list(children: [
                Row(children: [
                  Icon(lists.syncError != null ? Icons.sync_problem : Icons.cloud_done_outlined,
                      size: 18,
                      color: lists.syncError != null ? scheme.error : scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(status,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: lists.syncError != null ? scheme.error : null)),
                  ),
                ]),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final name = await _askName(context);
                        if (name == null) return;
                        lists.create(name);
                      },
                      icon: const Icon(Icons.playlist_add),
                      label: const Text('Nueva lista'),
                    ),
                    PopupMenuButton<PlaylistSort>(
                      tooltip: 'Ordenar listas',
                      initialValue: lists.sort,
                      onSelected: lists.setSort,
                      itemBuilder: (_) => [
                        for (final s in PlaylistSort.values)
                          CheckedPopupMenuItem(
                              value: s, checked: s == lists.sort, child: Text(s.label)),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.sort, size: 20),
                          const SizedBox(width: 6),
                          Text(lists.sort.label),
                          const Icon(Icons.arrow_drop_down),
                        ]),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (favs.isEmpty && rest.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Todavía no hay listas. Creá una acá, o desde cualquier canción, álbum o '
                      'carpeta con "Agregar a lista".',
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (favs.isNotEmpty) label('Favoritas'),
              ]),
            ),
            // Favoritas y el resto se arrastran cada una dentro de su grupo.
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverReorderableList(
                itemCount: favs.length,
                proxyDecorator: dragged,
                onReorder: lists.reorderFavorites,
                itemBuilder: (context, i) => card(favs[i], i),
              ),
            ),
            if (favs.isNotEmpty && rest.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverToBoxAdapter(child: label('Listas')),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              sliver: SliverReorderableList(
                itemCount: rest.length,
                proxyDecorator: dragged,
                onReorder: (a, b) {
                  if (lists.reorder(a, b) && !manual) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Orden cambiado a «Manual (arrastrar)»')));
                  }
                },
                itemBuilder: (context, i) => card(rest[i], i),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Canciones de la lista que siguen en la biblioteca.
List<Track> resolve(Library library, Playlist p) => [
      for (final i in p.items) library.trackByKey(i.email, i.id),
    ].whereType<Track>().toList();

class PlaylistPage extends StatelessWidget {
  final PlaylistStore lists;
  final Library library;
  final PlayerController player;
  final String playlistId;
  const PlaylistPage(
      {super.key,
      required this.lists,
      required this.library,
      required this.player,
      required this.playlistId});

  @override
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
    return AnimatedBuilder(
      animation: Listenable.merge([lists, library, player.nowPlaying]),
      builder: (context, _) {
        final p = lists.byId(playlistId);
        if (p == null) {
          return Scaffold(
            bottomNavigationBar: AppNavBar(player: player),
            appBar: AppBar(actions: [CastButton(player: player)]),
            body: const Center(child: Text('Esta lista ya no existe.')),
          );
        }
        final items = p.items;
        final source = 'list|$playlistId';
        final tracks = [for (final i in items) library.trackByKey(i.email, i.id)];
        final playable = tracks.whereType<Track>().toList();
        return Scaffold(
            bottomNavigationBar: AppNavBar(player: player),
          appBar: AppBar(
            title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              CastButton(player: player),
              IconButton(
                tooltip: 'Reproducir',
                icon: const Icon(Icons.play_arrow),
                onPressed: playable.isEmpty ? null : () => player.playList(playable, 0, source: source),
              ),
              IconButton(
                tooltip: 'Aleatorio',
                icon: const Icon(Icons.shuffle),
                onPressed: playable.isEmpty ? null : () => player.playShuffled(playable, source: source),
              ),
              ...[downloadAllButton(context, library, playable)].whereType<Widget>(),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'select') {
                    sel.start();
                  } else if (v == 'fav') {
                    lists.toggleFavorite(p);
                  } else if (v == 'rename') {
                    final name = await _askName(context, title: 'Renombrar', initial: p.name);
                    if (name != null) lists.rename(p, name);
                  } else if (v == 'delete') {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Borrar lista'),
                        content: Text('¿Borrar "${p.name}"? Las canciones no se borran de Drive.'),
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
                    if (ok == true) {
                      lists.delete(p);
                      if (context.mounted) Navigator.pop(context);
                    }
                  }
                },
                itemBuilder: (_) => [
                  if (items.isNotEmpty)
                    const PopupMenuItem(value: 'select', child: Text('Seleccionar varias')),
                  PopupMenuItem(
                      value: 'fav',
                      child: Text(p.isFavorite ? 'Quitar de Favoritas' : 'Marcar como Favorita')),
                  const PopupMenuItem(value: 'rename', child: Text('Renombrar')),
                  const PopupMenuItem(value: 'delete', child: Text('Borrar lista')),
                ],
              ),
            ],
          ),
          body: items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Lista vacía. Agregá canciones desde la Biblioteca con '
                      '"Agregar a lista" (en el detalle de una canción, un álbum o una carpeta).',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : SelectionBody(
                  sel: sel,
                  library: library,
                  player: player,
                  source: source,
                  items: [for (var i = 0; i < items.length; i++) _selItem(items[i], tracks[i])],
                  extra: [
                    SelAction(
                        Icons.playlist_remove,
                        'Quitar de la lista',
                        (chosen) => lists.removeItems(
                            p, {for (final i in chosen) '${i.email}|${i.id}'})),
                  ],
                  child: ReorderableListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: items.length,
                  buildDefaultDragHandles: false,
                  onReorder: (a, b) => lists.move(p, a, b),
                  itemBuilder: (context, i) {
                    final t = tracks[i];
                    final key = ValueKey('${items[i].email}|${items[i].id}|$i');
                    final item = _selItem(items[i], t);
                    final selected = sel.has(item);
                    if (t == null) {
                      return RowHighlight(
                        key: key,
                        selected: selected,
                        child: ListTile(
                        enabled: sel.active,
                        onTap: () => sel.toggle(item),
                        leading: rowLeading(context, const Icon(Icons.music_off_outlined),
                            selecting: sel.active, selected: selected, size: 24),
                        title: Text(items[i].name.isEmpty ? 'Canción' : items[i].name),
                        subtitle: Text('No disponible (${items[i].email})'),
                        trailing: sel.active ? null : IconButton(
                          tooltip: 'Quitar de la lista',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => lists.removeAt(p, i),
                        ),
                        ),
                      );
                    }
                    final pos = playable.indexOf(t);
                    final playing = player.isPlayingFrom(source, t);
                    void play() =>
                        player.playList(playable, pos < 0 ? 0 : pos, source: source);
                    return RowHighlight(
                      key: key,
                      playing: playing,
                      selected: selected,
                      child: ListTile(
                      leading: rowLeading(
                          context, CoverImage(library: library, track: t, size: 40),
                          selecting: sel.active, selected: selected, playing: playing),
                      title: TwoLineTitle(t.title),
                      subtitle: trackSubtitle(
                          library, t, '${t.artist} · ${t.album}\n${library.locationOf(t)}',
                          maxLines: 2),
                      isThreeLine: true,
                      onTap: sel.active ? () => sel.toggle(item) : play,
                      onLongPress: sel.active
                          ? () => sel.toggle(item)
                          : () => showTrackSheet(context, library, t,
                              onPlay: play, onSelect: () => sel.start(item)),
                      trailing: sel.active ? null : Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'Quitar de la lista',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => lists.removeAt(p, i),
                        ),
                        ReorderableDragStartListener(
                          index: i,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            child: Icon(Icons.drag_handle),
                          ),
                        ),
                      ]),
                      ),
                    );
                  },
                )),
        );
      },
    );
  }

  SelItem _selItem(PlaylistItem i, Track? t) =>
      t != null ? SelItem.track(t) : SelItem.missing(i.email, i.id, i.name);
}
