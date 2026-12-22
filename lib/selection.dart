import 'package:flutter/material.dart';

import 'accounts.dart';
import 'drive_index.dart';
import 'library.dart';
import 'offline_page.dart';
import 'player.dart';
import 'playlists_page.dart';

/// Algo que se puede seleccionar en una pantalla: una canción, una carpeta o
/// (en una lista) una canción que ya no está en la biblioteca.
class SelItem {
  final String email;
  final String id; // carpeta: '' = arriba de todo de la cuenta
  final String name;
  final Track? track;
  final Account? account; // solo carpetas
  bool get isFolder => account != null;

  SelItem.track(Track t)
      : email = t.account.email,
        id = t.item.id,
        name = t.title,
        track = t,
        account = null;

  SelItem.folder(Account a, String? folderId, this.name)
      : email = a.email,
        id = folderId ?? '',
        track = null,
        account = a;

  SelItem.missing(this.email, this.id, this.name)
      : track = null,
        account = null;

  String get key => '${isFolder ? 'f' : 't'}|$email|$id';
}

/// Qué está seleccionado en una pantalla.
class Selection extends ChangeNotifier {
  final Set<String> _keys = {};
  bool _active = false;

  bool get active => _active;
  bool has(SelItem i) => _active && _keys.contains(i.key);

  /// Entra en modo selección (con [first] ya marcado, si se indica).
  void start([SelItem? first]) {
    _active = true;
    if (first != null) _keys.add(first.key);
    notifyListeners();
  }

  void toggle(SelItem i) {
    if (!_keys.remove(i.key)) _keys.add(i.key);
    notifyListeners();
  }

  void setAll(Iterable<SelItem> items) {
    _keys
      ..clear()
      ..addAll(items.map((i) => i.key));
    notifyListeners();
  }

  void clear() {
    if (!_active && _keys.isEmpty) return;
    _active = false;
    _keys.clear();
    notifyListeners();
  }
}

/// Le da a una pantalla su propia selección. Con algo en selección, «Atrás» sale
/// del modo selección en lugar de cerrar la pantalla.
class SelectionScope extends StatefulWidget {
  final Widget Function(BuildContext context, Selection sel) builder;
  const SelectionScope({super.key, required this.builder});

  @override
  State<SelectionScope> createState() => _SelectionScopeState();
}

class _SelectionScopeState extends State<SelectionScope> {
  final _sel = Selection();

  @override
  void dispose() {
    _sel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _sel,
        builder: (context, _) => PopScope(
          canPop: !_sel.active,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _sel.clear();
          },
          child: widget.builder(context, _sel),
        ),
      );
}

/// Acción propia de una pantalla (por ejemplo, «Quitar de la lista»).
class SelAction {
  final IconData icon;
  final String label;
  final void Function(List<SelItem> items) run;
  const SelAction(this.icon, this.label, this.run);
}

/// Canciones de una carpeta con sus subcarpetas (folderId null o '' = toda la cuenta).
/// Con [sorted], por ruta y nombre.
List<Track> songsUnder(Library library, Account account, String? folderId,
    {bool sorted = true}) {
  final idx = library.indexOf(account);
  if (idx == null) return [];
  final ids = folderId == null || folderId.isEmpty
      ? [...idx.descendants(idx.rootId), ...idx.descendants(otherId)]
      : idx.descendants(folderId);
  final tracks = <Track>[];
  for (final id in ids) {
    final it = idx.items[id];
    if (it != null && isAudioItem(it)) tracks.add(library.trackFor(account, it));
  }
  if (!sorted) return tracks;
  final keyed = [
    for (final t in tracks)
      (key: normalize('${library.pathOf(t)}/${t.item.name}'), track: t),
  ]..sort((a, b) => a.key.compareTo(b.key));
  return [for (final e in keyed) e.track];
}

/// Contenido de una pantalla con la barra de selección arriba (cuando está activa).
class SelectionBody extends StatelessWidget {
  final Selection sel;
  final Library library;
  final PlayerController player;

  /// Todo lo que se puede seleccionar en esta pantalla, en el orden en que se ve.
  final List<SelItem> items;

  /// Identifica la pantalla, para señalar después lo que suena desde acá.
  final String? source;
  final List<SelAction> extra;
  final Widget child;
  const SelectionBody(
      {super.key,
      required this.sel,
      required this.library,
      required this.player,
      required this.items,
      required this.child,
      this.source,
      this.extra = const []});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sel.active) _bar(context),
          Expanded(child: child),
        ],
      );

  Widget _bar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chosen = items.where(sel.has).toList();
    final all = items.isNotEmpty && chosen.length == items.length;
    return Material(
      color: scheme.secondaryContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            IconButton(
              tooltip: 'Salir de la selección',
              icon: const Icon(Icons.close),
              onPressed: sel.clear,
            ),
            Expanded(
              child: Text(
                chosen.isEmpty
                    ? 'Tocá lo que quieras seleccionar'
                    : '${chosen.length} ${chosen.length == 1 ? 'seleccionado' : 'seleccionados'}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            TextButton.icon(
              onPressed:
                  items.isEmpty ? null : () => sel.setAll(all ? const <SelItem>[] : items),
              icon: Icon(all ? Icons.deselect : Icons.select_all),
              label: Text(all ? 'Ninguno' : 'Todo'),
            ),
          ]),
          if (chosen.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(spacing: 8, runSpacing: 4, children: _actions(context, chosen)),
            ),
        ],
      ),
    );
  }

  /// Canciones de la selección: las sueltas y las de adentro de las carpetas, sin repetir.
  List<Track> _tracks(List<SelItem> chosen, {bool sorted = true}) {
    final seen = <String>{};
    return [
      for (final i in chosen)
        if (i.track != null)
          i.track!
        else if (i.isFolder)
          ...songsUnder(library, i.account!, i.id, sorted: sorted),
    ].where((t) => seen.add(t.key)).toList();
  }

  /// Solo las acciones que le sirven a lo seleccionado, según su tipo y su estado.
  List<Widget> _actions(BuildContext context, List<SelItem> chosen) {
    final messenger = ScaffoldMessenger.of(context);
    final tracks = _tracks(chosen, sorted: false);
    final songs = [for (final i in chosen) if (i.track != null) i.track!];
    final folders = [for (final i in chosen) if (i.isFolder) i];
    final off = library.offline?.supported == true ? library.offline : null;
    final missing = off == null
        ? 0
        : tracks
            .where((t) => !t.isLocal && !off.isDownloaded(t) && off.progressOf(t) == null)
            .length;
    final downloaded = off == null ? const <Track>[] : tracks.where(off.isDownloaded).toList();
    final marks = library.marks;
    final lists = library.lists;

    Widget chip(IconData icon, String label, VoidCallback run) => ActionChip(
          avatar: Icon(icon, size: 18),
          label: Text(label),
          onPressed: run,
        );
    void say(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));

    return [
      if (tracks.isNotEmpty) ...[
        chip(Icons.play_arrow, 'Reproducir', () {
          player.playList(_tracks(chosen), 0, source: source);
          sel.clear();
        }),
        chip(Icons.queue_play_next, 'Agregar a la cola', () {
          final n = player.addToQueue(_tracks(chosen), source: source);
          say('Agregadas a la cola: $n');
          sel.clear();
        }),
        if (lists != null)
          chip(Icons.playlist_add, 'Agregar a lista', () async {
            if (await addToPlaylist(context, lists, _tracks(chosen))) sel.clear();
          }),
      ],
      if (missing > 0)
        chip(Icons.download_for_offline_outlined, 'Descargar ($missing)', () async {
          await downloadAll(context, library, _tracks(chosen));
          sel.clear();
        }),
      if (downloaded.isNotEmpty)
        chip(Icons.delete_outline, 'Quitar descarga (${downloaded.length})', () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Quitar descargas'),
              content: Text('Se quitan del equipo ${downloaded.length} '
                  '${downloaded.length == 1 ? 'canción' : 'canciones'}. Siguen en Drive.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true), child: const Text('Quitar')),
              ],
            ),
          );
          if (ok != true) return;
          await off!.removeTracks(downloaded);
          say('Descargas quitadas: ${downloaded.length}');
          if (context.mounted) sel.clear();
        }),
      if (marks != null) ...[
        if (songs.any((t) => !marks.isFavorite(t)))
          chip(Icons.star, 'Agregar a Favoritos', () {
            marks.setFavorites(songs, true);
            sel.clear();
          }),
        if (songs.any(marks.isFavorite))
          chip(Icons.star_border, 'Quitar de Favoritos', () {
            marks.setFavorites(songs, false);
            sel.clear();
          }),
        if (folders.any((f) => !marks.isBookmarked(f.email, f.id)))
          chip(Icons.bookmark_add_outlined, 'Agregar a Marcadores', () {
            marks.setBookmarks([for (final f in folders) (f.email, f.id, f.name)], true);
            sel.clear();
          }),
        if (folders.any((f) => marks.isBookmarked(f.email, f.id)))
          chip(Icons.bookmark_remove_outlined, 'Quitar de Marcadores', () {
            marks.setBookmarks([for (final f in folders) (f.email, f.id, f.name)], false);
            sel.clear();
          }),
      ],
      for (final a in extra)
        chip(a.icon, a.label, () {
          a.run(chosen);
          sel.clear();
        }),
    ];
  }
}

/// Fondo de una fila: destacada si está sonando desde esta pantalla o si está seleccionada.
/// Con Material propio, para que el color no se salga de la lista al desplazarla.
class RowHighlight extends StatelessWidget {
  final bool playing;
  final bool selected;
  final Widget child;
  const RowHighlight(
      {super.key, this.playing = false, this.selected = false, required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.secondaryContainer
          : playing
              ? scheme.primaryContainer.withValues(alpha: 0.6)
              : Colors.transparent,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: playing ? Border(left: BorderSide(color: scheme.primary, width: 4)) : null,
        ),
        child: child,
      ),
    );
  }
}

/// Lo que va a la izquierda de una fila: el tilde (seleccionando), el ícono de
/// «sonando» sobre la carátula, o lo de siempre.
Widget rowLeading(BuildContext context, Widget normal,
    {bool selecting = false, bool selected = false, bool playing = false, double size = 40}) {
  final scheme = Theme.of(context).colorScheme;
  if (selecting) {
    return SizedBox(
      width: size,
      height: size,
      child: Icon(selected ? Icons.check_circle : Icons.circle_outlined,
          color: selected ? scheme.primary : scheme.outline),
    );
  }
  if (!playing) return normal;
  return Stack(
    alignment: Alignment.center,
    children: [
      normal,
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(size * 0.12),
        ),
        child: Icon(Icons.equalizer, size: size * 0.6, color: scheme.onPrimary),
      ),
    ],
  );
}
