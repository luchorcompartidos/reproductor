import 'cast_ui.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'accounts.dart';
import 'drive_index.dart';
import 'library.dart';
import 'offline_page.dart';
import 'nav.dart';
import 'open_ui.dart';
import 'ops_ui.dart';
import 'player.dart';
import 'two_line_title.dart';
import 'upload_ui.dart';
import 'local_files.dart';
import 'local_page.dart';
import 'player_page.dart';
import 'selection.dart';
import 'playlists_page.dart';

int _byName(DriveItem a, DriveItem b) => normalize(a.name).compareTo(normalize(b.name));

String _two(int n) => n.toString().padLeft(2, '0');

String _date(DateTime d) {
  final l = d.toLocal();
  return '${_two(l.day)}/${_two(l.month)}/${l.year}';
}

/// Pestaña Biblioteca: búsqueda, vista por carpetas y lista de todas las canciones.
class LibraryView extends StatefulWidget {
  final Library library;
  final PlayerController player;
  const LibraryView({super.key, required this.library, required this.player});

  @override
  State<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<LibraryView> {
  final _search = TextEditingController();
  String _query = '';
  int _mode = 0; // 0 = carpetas, 1 = artistas, 2 = álbumes, 3 = todas

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SelectionScope(builder: _content);
  }

  Widget _content(BuildContext context, Selection sel) {
    final lib = widget.library;
    return AnimatedBuilder(
      animation: Listenable.merge([lib, widget.player.nowPlaying]),
      builder: (context, _) {
        final accounts = lib.store.accounts;
        final searching = _query.trim().isNotEmpty;
        final status = <Widget>[
          for (final a in accounts)
            if (lib.progressOf(a) != null)
              _StatusLine(
                icon: const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                text: 'Leyendo la música de ${a.title}… ${lib.progressOf(a)} elementos',
              )
            else if (lib.errors[a.email] != null)
              _StatusLine(
                icon: Icon(Icons.error_outline, size: 18, color: Theme.of(context).colorScheme.error),
                text: '${a.title}: ${lib.errors[a.email]}',
              ),
          if (lib.tags.running && lib.tags.total > 0)
            _StatusLine(
              icon: const SizedBox(
                  width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              text: 'Leyendo artistas, álbumes y carátulas… '
                  '${lib.tags.done} de ${lib.tags.total}',
            ),
        ];

        Widget content;
        var selectable = const <SelItem>[];
        final source = searching ? 'search|${_query.trim()}' : 'all';
        final hasLocal = lib.hasLocal;
        if (accounts.isEmpty && !hasLocal) {
          content = const _Empty(
              text: 'Todavía no hay cuentas. Conectá una en la pestaña "Cuentas" '
                  'y su música aparece acá.');
        } else if (searching || _mode == 3) {
          final list = searching ? lib.search(_query) : lib.tracks;
          if (sel.active) selectable = [for (final t in list) SelItem.track(t)];
          content = list.isEmpty
              ? _Empty(
                  text: searching
                      ? 'No hay canciones que coincidan con "$_query".'
                      : (lib.busy ? 'Leyendo la música…' : 'No se encontraron canciones.'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: list.length + 1,
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return _PlayBar(
                        count: list.length,
                        onPlay: () => widget.player.playList(list, 0, source: source),
                        onShuffle: () => widget.player.playShuffled(list, source: source),
                        onSelect: sel.start,
                      );
                    }
                    return TrackTile(
                      library: lib,
                      track: list[i - 1],
                      showAccount: true,
                      selection: sel,
                      playing: widget.player.isPlayingFrom(source, list[i - 1]),
                      onPlay: () => widget.player.playList(list, i - 1, source: source),
                    );
                  },
                );
        } else if (_mode == 1) {
          final artists = lib.artists;
          content = artists.isEmpty
              ? const _Empty(text: 'Todavía no hay artistas.')
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: artists.length,
                  itemBuilder: (context, i) {
                    final ar = artists[i];
                    final cover = ar.albums
                        .map((a) => a.coverTrack)
                        .whereType<Track>()
                        .firstOrNull;
                    return ListTile(
                      leading: CoverImage(library: lib, track: cover, size: 48, round: true),
                      title: Text(ar.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${ar.albums.length} '
                          '${ar.albums.length == 1 ? 'álbum' : 'álbumes'} · '
                          '${ar.songCount} ${ar.songCount == 1 ? 'canción' : 'canciones'}'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                            builder: (_) => ArtistPage(
                                library: lib, player: widget.player, name: ar.name)),
                      ),
                    );
                  },
                );
        } else if (_mode == 2) {
          final albums = lib.albums;
          content = albums.isEmpty
              ? const _Empty(text: 'Todavía no hay álbumes.')
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: albums.length,
                  itemBuilder: (context, i) =>
                      AlbumTile(library: lib, player: widget.player, album: albums[i]),
                );
        } else {
          content = ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              for (final a in accounts)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Color(a.color),
                    foregroundColor: Colors.white,
                    child: Text(a.title.isEmpty ? '?' : a.title[0].toUpperCase()),
                  ),
                  title: Text(a.title),
                  subtitle: folderSubtitle(
                      lib,
                      a.email,
                      null,
                      lib.indexOf(a) == null
                          ? (lib.progressOf(a) != null ? 'Leyendo…' : 'Sin leer todavía')
                          : '${lib.countFor(a)} canciones'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: lib.indexOf(a) == null
                      ? null
                      : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => FolderPage(
                                    library: lib,
                                    player: widget.player,
                                    account: a,
                                    folderId: null)),
                          ),
                ),
              if (hasLocal)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Color(localAccount.color),
                    foregroundColor: Colors.white,
                    child: const Icon(Icons.smartphone, size: 20),
                  ),
                  title: const Text('Archivos locales'),
                  subtitle: Text(lib.local!.files.isEmpty
                      ? 'De este dispositivo, sin subir a Google · tocá para agregar'
                      : '${lib.local!.files.length} canciones · $localLabel'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => LocalPage(library: lib, player: widget.player)),
                  ),
                ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: TextField(
                controller: _search,
                onChanged: (v) {
                  sel.clear();
                  setState(() => _query = v);
                },
                decoration: InputDecoration(
                  hintText: 'Buscar canción, artista, álbum o carpeta',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Borrar',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            sel.clear();
                            setState(() {
                              _search.clear();
                              _query = '';
                            });
                          },
                        ),
                ),
              ),
            ),
            if (!searching && (accounts.isNotEmpty || hasLocal))
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Carpetas')),
                    ButtonSegment(value: 1, label: Text('Artistas')),
                    ButtonSegment(value: 2, label: Text('Álbumes')),
                    ButtonSegment(value: 3, label: Text('Todas')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) {
                    sel.clear();
                    setState(() => _mode = s.first);
                  },
                ),
              ),
            ...status,
            if (!lib.persists && accounts.isNotEmpty)
              const _StatusLine(
                icon: Icon(Icons.info_outline, size: 18),
                text: 'En la web la música se vuelve a leer cada vez que abrís la página.',
              ),
            Expanded(
              child: SelectionBody(
                sel: sel,
                library: lib,
                player: widget.player,
                items: selectable,
                source: source,
                child: content,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Una carpeta de una cuenta (folderId null = las dos de arriba de todo).
class FolderPage extends StatelessWidget {
  final Library library;
  final PlayerController player;
  final Account account;
  final String? folderId;
  const FolderPage(
      {super.key,
      required this.library,
      required this.player,
      required this.account,
      this.folderId});

  /// Esta carpeta sola, o con todo lo de adentro (Reproducir todo).
  String get _source => 'folder|${account.email}|${folderId ?? ''}';
  String get _tree => 'tree|${account.email}|${folderId ?? ''}';

  /// Lo que suena se eligió desde acá: en esta carpeta, o con «Reproducir todo» en esta
  /// o en una de más arriba.
  bool _playsFromHere(AccountIndex idx) {
    final src = player.source;
    if (src == null) return false;
    if (src == _source || src == _tree || src == 'tree|${account.email}|') return true;
    final id = folderId;
    return id != null && idx.pathTo(id).any((f) => src == 'tree|${account.email}|${f.id}');
  }

  List<Track> _allSongs() => songsUnder(library, account, folderId);

  @override
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
    return AnimatedBuilder(
      animation: Listenable.merge([library, player.nowPlaying]),
      builder: (context, _) {
        final idx = library.indexOf(account);
        if (idx == null) {
          return Scaffold(
            bottomNavigationBar: AppNavBar(player: player),
            appBar: AppBar(actions: [CastButton(player: player)], title: Text(account.title)),
            body: const _Empty(text: 'La música de esta cuenta no está disponible.'),
          );
        }
        final id = folderId;
        final entries = id == null
            ? [idx.items[idx.rootId], idx.items[otherId]].whereType<DriveItem>().toList()
            : List<DriveItem>.of(idx.children[id] ?? const <DriveItem>[]);
        final folders = entries.where((e) => e.isFolder && e.files > 0).toList()..sort(_byName);
        final songs = entries.where(isAudioItem).toList()..sort(_byName);
        final songTracks = [for (final s in songs) library.trackFor(account, s)];
        final title = id == null ? account.title : (idx.items[id]?.name ?? '');
        final path = id == null
            ? account.email
            : '${account.title} / ${idx.pathTo(id).map((f) => f.name).join(' / ')}';
        final here = _playsFromHere(idx);
        final now = here ? player.current : null;
        // Carpetas de adentro que contienen lo que suena (con «Reproducir todo»).
        final nowParent = now == null || now.account.email != account.email
            ? null
            : idx.parentOf[now.item.id];
        final nowPath = nowParent == null
            ? const <String>{}
            : {for (final f in idx.pathTo(nowParent)) f.id};
        final marked = library.marks?.isBookmarked(account.email, id) == true;

        return Scaffold(
            bottomNavigationBar: AppNavBar(player: player),
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  if (marked)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(Icons.bookmark,
                          size: 18, color: Theme.of(context).colorScheme.primary),
                    ),
                  Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ]),
                Text(path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
            actions: [
              CastButton(player: player),
              library.progressOf(account) != null
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(
                      tooltip: 'Actualizar esta cuenta',
                      icon: const Icon(Icons.refresh),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final msg = await library.refresh(account);
                        messenger.showSnackBar(SnackBar(content: Text('Actualizado · $msg')));
                      },
                    ),
              IconButton(
                tooltip: 'Reproducir todo (con subcarpetas)',
                icon: const Icon(Icons.play_arrow),
                onPressed: () => player.playList(_allSongs(), 0, source: _tree),
              ),
              IconButton(
                tooltip: 'Aleatorio (con subcarpetas)',
                icon: const Icon(Icons.shuffle),
                onPressed: () => player.playShuffled(_allSongs(), source: _tree),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'select') sel.start();
                  if (v == 'mark') library.marks!.toggleBookmark(account.email, id, title);
                  final self = id == null ? null : idx.items[id];
                  if (v == 'rename' && self != null) renameEntry(context, library, account, self);
                  if (v == 'move' && self != null) {
                    final nav = Navigator.of(context);
                    if (await moveEntry(context, library, account, self)) nav.pop();
                  }
                  if (v == 'drive') openInDrive(context, account, driveFolderLink(id)!);
                  if (v == 'link') {
                    copyText(context, driveFolderLink(id)!, 'Enlace de la carpeta copiado');
                  }
                  if (v == 'list') addToPlaylist(context, library.lists!, _allSongs());
                  if (v == 'down') downloadAll(context, library, _allSongs());
                },
                itemBuilder: (_) => [
                  if (folders.isNotEmpty || songs.isNotEmpty)
                    const PopupMenuItem(value: 'select', child: Text('Seleccionar varios')),
                  if (library.marks != null)
                    PopupMenuItem(
                        value: 'mark',
                        child: Text(marked ? 'Quitar de Marcadores' : 'Agregar a Marcadores')),
                  if (library.lists != null)
                    const PopupMenuItem(value: 'list', child: Text('Agregar todo a una lista')),
                  if (id != null && idx.items[id] != null && canEdit(library, account, idx.items[id]!)) ...[
                    const PopupMenuItem(value: 'rename', child: Text('Renombrar carpeta')),
                    const PopupMenuItem(
                        value: 'move', child: Text('Mover carpeta (a otra carpeta o cuenta)')),
                  ],
                  if (driveFolderLink(id) != null) ...[
                    const PopupMenuItem(value: 'drive', child: Text('Abrir en Google Drive')),
                    const PopupMenuItem(
                        value: 'link', child: Text('Copiar enlace de Google Drive')),
                  ],
                  if (library.offline?.supported == true)
                    const PopupMenuItem(
                        value: 'down', child: Text('Descargar / quitar descargas')),
                ],
              ),
            ],
          ),
          floatingActionButton: (id == otherId || id == trashId || sel.active)
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => startUpload(context, library, account, id ?? idx.rootId,
                      id == null ? 'Mi unidad' : title),
                  icon: const Icon(Icons.upload),
                  label: const Text('Subir aquí'),
                ),
          body: (folders.isEmpty && songs.isEmpty)
              ? const _Empty(text: 'No hay canciones en esta carpeta.')
              : SelectionBody(
                  sel: sel,
                  library: library,
                  player: player,
                  source: _source,
                  items: [
                    for (final f in folders) SelItem.folder(account, f.id, f.name),
                    for (final t in songTracks) SelItem.track(t),
                  ],
                  child: ListView(
                  padding: const EdgeInsets.only(bottom: 88),
                  children: [
                    for (final f in folders)
                      _folderTile(context, sel, f, playing: nowPath.contains(f.id)),
                    if (folders.isNotEmpty && songs.isNotEmpty) const Divider(),
                    for (var i = 0; i < songTracks.length; i++)
                      TrackTile(
                        library: library,
                        track: songTracks[i],
                        showAccount: false,
                        selection: sel,
                        playing: now?.key == songTracks[i].key,
                        onPlay: () => player.playList(songTracks, i, source: _source),
                      ),
                  ],
                )),
        );
      },
    );
  }

  Widget _folderTile(BuildContext context, Selection sel, DriveItem f, {required bool playing}) {
    final item = SelItem.folder(account, f.id, f.name);
    return RowHighlight(
      playing: playing,
      selected: sel.has(item),
      child: ListTile(
        leading: rowLeading(context, Icon(Icons.folder, color: Color(account.color)),
            selecting: sel.active, selected: sel.has(item), size: 24),
        title: Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: folderSubtitle(library, account.email, f.id,
            '${f.files} ${f.files == 1 ? 'canción' : 'canciones'}'),
        trailing: sel.active
            ? null
            : playing
                ? Icon(Icons.equalizer, color: Theme.of(context).colorScheme.primary)
                : const Icon(Icons.chevron_right),
        onLongPress: sel.active
            ? () => sel.toggle(item)
            : () => showFolderActions(context, library, account, f,
                onSelect: () => sel.start(item)),
        onTap: sel.active
            ? () => sel.toggle(item)
            : () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => FolderPage(
                          library: library, player: player, account: account, folderId: f.id)),
                ),
      ),
    );
  }
}

/// Subtítulo de una fila con la marca siempre visible en el extremo derecho de su última
/// línea: estrella de Favorito (canciones) o Marcador (carpetas), llena o vacía.
class MarkedSubtitle extends StatelessWidget {
  final String text;
  final int maxLines;
  final bool marked;
  final bool folder;
  const MarkedSubtitle(
      {super.key,
      required this.text,
      required this.marked,
      this.maxLines = 1,
      this.folder = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 6),
        Tooltip(
          message: folder
              ? (marked ? 'En Marcadores' : 'No está en Marcadores')
              : (marked ? 'En Favoritos' : 'No está en Favoritos'),
          child: Icon(
            folder
                ? (marked ? Icons.bookmark : Icons.bookmark_border)
                : (marked ? Icons.star : Icons.star_border),
            size: 18,
            color: marked ? scheme.primary : scheme.outline,
          ),
        ),
      ],
    );
  }
}

/// Subtítulo de una canción con su estrella de Favorito.
Widget trackSubtitle(Library library, Track t, String text, {int maxLines = 1}) =>
    MarkedSubtitle(
        text: text, maxLines: maxLines, marked: library.marks?.isFavorite(t) == true);

/// Subtítulo de una carpeta con su marca de Marcadores (folderId null = la cuenta entera).
Widget folderSubtitle(Library library, String email, String? folderId, String text,
        {int maxLines = 1}) =>
    MarkedSubtitle(
        text: text,
        maxLines: maxLines,
        folder: true,
        marked: library.marks?.isBookmarked(email, folderId) == true);

class TrackTile extends StatelessWidget {
  final Library library;
  final Track track;
  final bool showAccount;
  final VoidCallback onPlay;

  /// Dentro de un álbum: número de pista en lugar de la carátula.
  final bool hideCover;

  /// Segunda línea con la cuenta y la carpeta (por defecto, cuando se mezclan cuentas).
  final bool? showLocation;

  /// Botón extra a la derecha (por ejemplo, quitar de Recientes o Favoritos).
  final Widget? extra;

  /// Selección múltiple de la pantalla (null = no tiene).
  final Selection? selection;

  /// Es la que suena, y se dio reproducir desde esta pantalla.
  final bool playing;
  const TrackTile(
      {super.key,
      required this.library,
      required this.track,
      required this.showAccount,
      required this.onPlay,
      this.hideCover = false,
      this.showLocation,
      this.selection,
      this.playing = false,
      this.extra});

  @override
  Widget build(BuildContext context) {
    final it = track.item;
    final details = '${track.isLocal ? '$localLabel · ' : ''}${trackFormat(it)} · ${formatBytes(it.size)}';
    final hasArtist = track.tag?.artist != null || track.tag?.albumArtist != null;
    final number = track.tag?.track;
    final location = showLocation ?? showAccount;
    final sel = selection;
    final item = SelItem.track(track);
    final selecting = sel?.active == true;
    final selected = sel?.has(item) == true;
    void sheet() => showTrackSheet(context, library, track,
        onPlay: onPlay, onSelect: sel == null ? null : () => sel.start(item));
    final leading = showAccount
          ? CoverImage(library: library, track: track, size: 40)
          : (number != null && !showAccount && hideCover
              ? SizedBox(
                  width: 32,
                  child: Text('$number',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium),
                )
              : CoverImage(library: library, track: track, size: 40));
    return RowHighlight(
      playing: playing,
      selected: selected,
      child: ListTile(
      leading: rowLeading(context, leading,
          selecting: selecting,
          selected: selected,
          playing: playing,
          size: !showAccount && hideCover && number != null ? 32 : 40),
      title: TwoLineTitle(track.title),
      subtitle: trackSubtitle(
        library,
        track,
        '${showAccount ? '${track.artist} · ${track.album}' : (hasArtist && !hideCover ? '${track.artist} · $details' : details)}'
        '${location ? '\n${library.locationOf(track)}' : ''}',
        maxLines: location ? 2 : 1,
      ),
      isThreeLine: location,
      onTap: selecting ? () => sel!.toggle(item) : onPlay,
      onLongPress: selecting ? () => sel!.toggle(item) : sheet,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        OfflineBadge(library: library, track: track),
        if (extra != null && !selecting) extra!,
        if (!selecting)
          IconButton(
            tooltip: 'Detalle',
            icon: const Icon(Icons.info_outline),
            onPressed: sheet,
          ),
      ]),
      ),
    );
  }
}

/// Detalle de una canción.
/// [onSelect]: entra en selección múltiple con esta canción marcada (si la pantalla la tiene).
void showTrackSheet(BuildContext context, Library library, Track t,
    {VoidCallback? onPlay, VoidCallback? onSelect}) {
  final it = t.item;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    // Sin esto la hoja se corta a 9/16 de la pantalla y los últimos botones quedan tapados.
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              CoverImage(library: library, track: t, size: 72),
              const SizedBox(width: 16),
              Expanded(child: Text(t.title, style: Theme.of(ctx).textTheme.titleLarge)),
            ]),
            const SizedBox(height: 12),
            if (t.tag != null) ...[
              _Row(label: 'Artista', value: t.artist),
              _Row(label: 'Álbum', value: t.album),
              if (t.tag?.year != null) _Row(label: 'Año', value: t.tag!.year!),
              if (t.tag?.track != null) _Row(label: 'Pista', value: '${t.tag!.track}'),
            ],
            t.isLocal
                ? const _Row(label: 'Origen', value: '$localLabel (solo en este dispositivo)')
                : _Row(label: 'Cuenta', value: '${t.account.title} (${t.account.email})'),
            _Row(label: 'Carpeta', value: library.pathOf(t)),
            _Row(label: 'Archivo', value: it.name),
            _Row(label: 'Formato', value: '${trackFormat(it)} · ${formatBytes(it.size)}'),
            if (it.modified > 0) _Row(label: 'Modificado', value: _date(it.modifiedAt)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onPlay != null)
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      onPlay();
                    },
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Reproducir'),
                  ),
                if (onSelect != null)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      onSelect();
                    },
                    icon: const Icon(Icons.checklist),
                    label: const Text('Seleccionar'),
                  ),
                if (library.marks != null)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      library.marks!.toggleFavorite(t);
                    },
                    icon: Icon(library.marks!.isFavorite(t) ? Icons.star : Icons.star_border),
                    label: Text(library.marks!.isFavorite(t)
                        ? 'Quitar de Favoritos'
                        : 'Agregar a Favoritos'),
                  ),
                if (library.lists != null)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      addToPlaylist(context, library.lists!, [t]);
                    },
                    icon: const Icon(Icons.playlist_add),
                    label: const Text('Agregar a lista'),
                  ),
                if (library.offline?.supported == true && !t.isLocal)
                  library.offline!.isDownloaded(t)
                      ? FilledButton.tonalIcon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            library.offline!.remove(t);
                          },
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Quitar descarga'),
                        )
                      : FilledButton.tonalIcon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            library.offline!.enqueue([t]);
                          },
                          icon: const Icon(Icons.download_for_offline_outlined),
                          label: const Text('Descargar'),
                        ),
                if (!t.isLocal && canEdit(library, t.account, it)) ...[
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      renameEntry(context, library, t.account, it);
                    },
                    icon: const Icon(Icons.drive_file_rename_outline),
                    label: const Text('Renombrar'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      moveEntry(context, library, t.account, it);
                    },
                    icon: const Icon(Icons.drive_file_move_outlined),
                    label: const Text('Mover'),
                  ),
                ],
              ],
            ),
            LocationActions(library: library, track: t, host: context),
          ],
        ),
      ),
    ),
  );
}

/// Carátula de la canción (o un ícono con el color de la cuenta si no tiene).
class CoverImage extends StatelessWidget {
  final Library library;
  final Track? track;
  final double size;
  final bool round;
  const CoverImage(
      {super.key, required this.library, required this.track, required this.size, this.round = false});

  @override
  Widget build(BuildContext context) {
    final t = track;
    final radius = round ? size / 2 : size * 0.12;
    final color = t == null ? Theme.of(context).colorScheme.primary : Color(t.account.color);
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(Icons.music_note, size: size * 0.55, color: color),
    );
    if (t == null || !t.hasCover) return placeholder;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return FutureBuilder<Uint8List?>(
      future: library.tags.cover(t.item.id),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) return placeholder;
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            cacheWidth: (size * dpr).round(),
            errorBuilder: (_, __, ___) => placeholder,
          ),
        );
      },
    );
  }
}

class AlbumTile extends StatelessWidget {
  final Library library;
  final PlayerController player;
  final Album album;
  const AlbumTile({super.key, required this.library, required this.player, required this.album});

  @override
  Widget build(BuildContext context) {
    final n = album.tracks.length;
    return ListTile(
      leading: CoverImage(library: library, track: album.coverTrack, size: 52),
      title: Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          '${album.artist}${album.year == null ? '' : ' · ${album.year}'} · '
          '$n ${n == 1 ? 'canción' : 'canciones'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) =>
                AlbumPage(library: library, player: player, albumKey: album.key)),
      ),
    );
  }
}

class ArtistPage extends StatelessWidget {
  final Library library;
  final PlayerController player;
  final String name;
  const ArtistPage({super.key, required this.library, required this.player, required this.name});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: library,
      builder: (context, _) {
        final key = normalize(name);
        final ar = library.artists.where((a) => normalize(a.name) == key).firstOrNull;
        final tracks = ar?.tracks ?? const <Track>[];
        return Scaffold(
            bottomNavigationBar: AppNavBar(player: player),
          appBar: AppBar(
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              CastButton(player: player),
              IconButton(
                tooltip: 'Reproducir todo',
                icon: const Icon(Icons.play_arrow),
                onPressed: tracks.isEmpty ? null : () => player.playList(tracks, 0),
              ),
              IconButton(
                tooltip: 'Aleatorio',
                icon: const Icon(Icons.shuffle),
                onPressed: tracks.isEmpty ? null : () => player.playShuffled(tracks),
              ),
              if (library.lists != null)
                IconButton(
                  tooltip: 'Agregar todo a una lista',
                  icon: const Icon(Icons.playlist_add),
                  onPressed: tracks.isEmpty
                      ? null
                      : () => addToPlaylist(context, library.lists!, tracks),
                ),
              ...[downloadAllButton(context, library, tracks)].whereType<Widget>(),
            ],
          ),
          body: ar == null
              ? const _Empty(text: 'Este artista ya no está en la biblioteca.')
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    for (final al in ar.albums)
                      AlbumTile(library: library, player: player, album: al),
                  ],
                ),
        );
      },
    );
  }
}

class AlbumPage extends StatelessWidget {
  final Library library;
  final PlayerController player;
  final String albumKey;
  const AlbumPage(
      {super.key, required this.library, required this.player, required this.albumKey});

  @override
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
    return AnimatedBuilder(
      animation: Listenable.merge([library, player.nowPlaying]),
      builder: (context, _) {
        final al = library.albums.where((a) => a.key == albumKey).firstOrNull;
        if (al == null) {
          return Scaffold(
            bottomNavigationBar: AppNavBar(player: player),
            appBar: AppBar(actions: [CastButton(player: player)]),
            body: const _Empty(text: 'Este álbum ya no está en la biblioteca.'),
          );
        }
        final tracks = al.tracks;
        final source = 'album|$albumKey';
        // Si todo está en una misma carpeta, la ubicación va arriba; si no, en cada canción.
        final mixed = {for (final t in tracks) '${t.account.email}|${t.folderId}'}.length > 1;
        final accounts = mixed
            ? {for (final t in tracks) t.account.title}.join(', ')
            : (tracks.isEmpty ? '' : library.locationOf(tracks.first));
        return Scaffold(
            bottomNavigationBar: AppNavBar(player: player),
          appBar: AppBar(
            title: Text(al.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              CastButton(player: player),
              IconButton(
                tooltip: 'Seleccionar varias',
                icon: const Icon(Icons.checklist),
                onPressed: tracks.isEmpty ? null : sel.start,
              ),
              if (library.lists != null)
                IconButton(
                  tooltip: 'Agregar el álbum a una lista',
                  icon: const Icon(Icons.playlist_add),
                  onPressed: () => addToPlaylist(context, library.lists!, tracks),
                ),
              ...[downloadAllButton(context, library, tracks)].whereType<Widget>(),
            ],
          ),
          body: SelectionBody(
            sel: sel,
            library: library,
            player: player,
            source: source,
            items: [for (final t in tracks) SelItem.track(t)],
            child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const SizedBox(height: 8),
              Center(child: CoverImage(library: library, track: al.coverTrack, size: 180)),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(children: [
                  Text(al.name,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge),
                  Text(
                      '${al.artist}${al.year == null ? '' : ' · ${al.year}'} · '
                      '${tracks.length} ${tracks.length == 1 ? 'canción' : 'canciones'}',
                      textAlign: TextAlign.center),
                  Text(accounts,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  FilledButton.icon(
                    onPressed: () => player.playList(tracks, 0, source: source),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Reproducir'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonalIcon(
                    onPressed: () => player.playShuffled(tracks, source: source),
                    icon: const Icon(Icons.shuffle),
                    label: const Text('Aleatorio'),
                  ),
                ]),
              ),
              for (var i = 0; i < tracks.length; i++)
                TrackTile(
                  library: library,
                  track: tracks[i],
                  showAccount: false,
                  hideCover: true,
                  showLocation: mixed,
                  selection: sel,
                  playing: player.isPlayingFrom(source, tracks[i]),
                  onPlay: () => player.playList(tracks, i, source: source),
                ),
            ],
          )),
        );
      },
    );
  }
}

class _PlayBar extends StatelessWidget {
  final int count;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback onSelect;
  const _PlayBar(
      {required this.count,
      required this.onPlay,
      required this.onShuffle,
      required this.onSelect});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
        child: Row(children: [
          Expanded(
              child: Text('$count canciones', style: Theme.of(context).textTheme.labelLarge)),
          TextButton.icon(
              onPressed: onPlay, icon: const Icon(Icons.play_arrow), label: const Text('Todo')),
          TextButton.icon(
              onPressed: onShuffle, icon: const Icon(Icons.shuffle), label: const Text('Aleatorio')),
          IconButton(
              tooltip: 'Seleccionar varias',
              onPressed: onSelect,
              icon: const Icon(Icons.checklist)),
        ]),
      );
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 96,
                child: Text(label, style: Theme.of(context).textTheme.labelMedium)),
            Expanded(child: Text(value)),
          ],
        ),
      );
}

class _StatusLine extends StatelessWidget {
  final Widget icon;
  final String text;
  const _StatusLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Row(children: [
          icon,
          const SizedBox(width: 10),
          Expanded(
              child: Text(text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall)),
        ]),
      );
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty({required this.text});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text, textAlign: TextAlign.center),
        ),
      );
}
