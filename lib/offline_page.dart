import 'cast_ui.dart';
import 'package:flutter/material.dart';

import 'accounts.dart';
import 'library.dart';
import 'local_files.dart';
import 'library_page.dart';
import 'offline.dart';
import 'nav.dart';
import 'player.dart';
import 'player_page.dart';
import 'selection.dart';

/// Descarga las que faltan; si ya están todas, ofrece quitarlas.
Future<void> downloadAll(BuildContext context, Library library, List<Track> all0) async {
  final tracks = all0.where((t) => !t.isLocal).toList();
  final off = library.offline;
  if (off == null || !off.supported || tracks.isEmpty) return;
  final messenger = ScaffoldMessenger.of(context);
  final missing = tracks.where((t) => !off.isDownloaded(t)).toList();
  if (missing.isEmpty) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar descargas'),
        content: Text('Ya están descargadas (${tracks.length}). '
            '¿Las quitás del equipo? Siguen en Drive.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Quitar')),
        ],
      ),
    );
    if (ok == true) {
      await off.removeTracks(tracks);
      messenger.showSnackBar(SnackBar(content: Text('Descargas quitadas: ${tracks.length}')));
    }
    return;
  }
  final size = missing.fold<int>(0, (s, t) => s + t.item.size);
  final n = off.enqueue(missing);
  messenger.showSnackBar(SnackBar(
      content: Text(n == 0
          ? 'Ya se están descargando'
          : 'Descargando $n ${n == 1 ? 'canción' : 'canciones'} (${formatBytes(size)})')));
}

/// Botón "descargar todo" para las barras de arriba (solo Android y Windows).
Widget? downloadAllButton(BuildContext context, Library library, List<Track> all0) {
  final tracks = all0.where((t) => !t.isLocal).toList();
  final off = library.offline;
  if (off == null || !off.supported) return null;
  final all = tracks.isNotEmpty && tracks.every(off.isDownloaded);
  return IconButton(
    tooltip: all ? 'Descargadas (tocá para quitarlas)' : 'Descargar para escuchar sin conexión',
    icon: Icon(all ? Icons.download_done : Icons.download_for_offline_outlined),
    onPressed: tracks.isEmpty ? null : () => downloadAll(context, library, tracks),
  );
}

/// Marca chica: descargada o descargándose.
class OfflineBadge extends StatelessWidget {
  final Library library;
  final Track track;
  const OfflineBadge({super.key, required this.library, required this.track});

  @override
  Widget build(BuildContext context) {
    if (track.isLocal) return const LocalChip();
    final off = library.offline;
    if (off == null || !off.supported) return const SizedBox.shrink();
    final p = off.progressOf(track);
    if (p != null) {
      return SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2, value: p < 0 ? null : p),
      );
    }
    if (off.isDownloaded(track)) {
      return Icon(Icons.offline_pin, size: 18, color: Theme.of(context).colorScheme.primary);
    }
    return const SizedBox.shrink();
  }
}

/// Pantalla Descargas: espacio usado, cola, reproducir y quitar.
class DownloadsPage extends StatelessWidget {
  final Library library;
  final PlayerController player;
  const DownloadsPage({super.key, required this.library, required this.player});

  @override
  Widget build(BuildContext context) => SelectionScope(builder: _page);

  Widget _page(BuildContext context, Selection sel) {
    final off = library.offline!;
    return AnimatedBuilder(
      animation: Listenable.merge([library, off, player.nowPlaying]),
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final list = off.entries.values.toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final tracks = [for (final e in list) library.trackByKey(e.email, e.id)];
        final playable = tracks.whereType<Track>().toList();
        return Scaffold(
            bottomNavigationBar: AppNavBar(player: player),
          appBar: AppBar(
            title: const Text('Descargas'),
            actions: [
              CastButton(player: player),
              IconButton(
                tooltip: 'Reproducir todas',
                icon: const Icon(Icons.play_arrow),
                onPressed: playable.isEmpty ? null : () => player.playList(playable, 0, source: 'downloads'),
              ),
              IconButton(
                tooltip: 'Aleatorio',
                icon: const Icon(Icons.shuffle),
                onPressed: playable.isEmpty ? null : () => player.playShuffled(playable, source: 'downloads'),
              ),
              IconButton(
                tooltip: 'Quitar todas las descargas',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: list.isEmpty
                    ? null
                    : () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Quitar todas las descargas'),
                            content: Text('Se liberan ${formatBytes(off.totalBytes)} del equipo. '
                                'Las canciones siguen en Drive.'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancelar')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Quitar')),
                            ],
                          ),
                        );
                        if (ok == true) await off.removeAll();
                      },
              ),
            ],
          ),
          body: SelectionBody(
            sel: sel,
            library: library,
            player: player,
            source: 'downloads',
            items: [for (final t in playable) SelItem.track(t)],
            child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              ListTile(
                leading: const Icon(Icons.sd_storage_outlined),
                title: Text('${list.length} ${list.length == 1 ? 'canción' : 'canciones'} · '
                    '${formatBytes(off.totalBytes)}'),
                subtitle: const Text('Suenan desde el equipo, aunque no haya conexión.'),
                trailing: IconButton(
                  tooltip: 'Seleccionar varias',
                  icon: const Icon(Icons.checklist),
                  onPressed: playable.isEmpty ? null : sel.start,
                ),
              ),
              if (off.busy)
                ListTile(
                  leading: const SizedBox(
                      width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
                  title: Text('Descargando… faltan ${off.pending}'),
                  trailing: TextButton(onPressed: off.cancelAll, child: const Text('Cancelar')),
                ),
              if (off.lastError != null)
                ListTile(
                  leading: Icon(Icons.error_outline, color: scheme.error),
                  title: Text(off.failed > 1
                      ? 'No se pudieron descargar ${off.failed} canciones'
                      : 'No se pudo descargar una canción'),
                  subtitle: Text(off.lastError!),
                ),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Todavía no hay descargas. Usá el botón de descarga en un álbum, artista, '
                    'carpeta o lista, o "Descargar" en el detalle de una canción.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (var i = 0; i < list.length; i++)
                _tile(context, sel, off, list[i], tracks[i], playable),
            ],
          )),
        );
      },
    );
  }

  Widget _tile(BuildContext context, Selection sel, OfflineStore off, OfflineEntry e, Track? t,
      List<Track> playable) {
    final item = t == null ? null : SelItem.track(t);
    final selected = item != null && sel.has(item);
    final playing = t != null && player.isPlayingFrom('downloads', t);
    void play() => player.playList(playable, playable.indexOf(t!), source: 'downloads');
    return RowHighlight(
      playing: playing,
      selected: selected,
      child: ListTile(
        enabled: !sel.active || t != null,
        leading: rowLeading(context, CoverImage(library: library, track: t, size: 40),
            selecting: sel.active && t != null, selected: selected, playing: playing),
        title: Text(t?.title ?? e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: t == null
            ? Text('Ya no está en la biblioteca · ${formatBytes(e.size)}',
                maxLines: 2, overflow: TextOverflow.ellipsis)
            : trackSubtitle(library, t,
                '${t.artist} · ${formatBytes(e.size)}\n${library.locationOf(t)}',
                maxLines: 2),
        isThreeLine: t != null,
        onTap: item == null ? null : (sel.active ? () => sel.toggle(item) : play),
        onLongPress: item == null
            ? null
            : sel.active
                ? () => sel.toggle(item)
                : () => showTrackSheet(context, library, t!,
                    onPlay: play, onSelect: () => sel.start(item)),
        trailing: sel.active
            ? null
            : IconButton(
                tooltip: 'Quitar descarga',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => off.removeKey(e.key),
              ),
      ),
    );
  }
}

/// Marca de los archivos del equipo (no están en Google).
class LocalChip extends StatelessWidget {
  const LocalChip({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Está solo en este dispositivo; no se subió a Google',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(localLabel,
            style: TextStyle(fontSize: 11, color: scheme.onSecondaryContainer)),
      ),
    );
  }
}
