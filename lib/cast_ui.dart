import 'dart:async';

import 'package:flutter/material.dart';

import 'cast/cast.dart' as cast;
import 'player.dart';

/// Botón «Transmitir» (va en la barra de arriba de todas las pantallas).
class CastButton extends StatelessWidget {
  final PlayerController player;
  const CastButton({super.key, required this.player});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final d = player.castDevice;
        if (player.connecting) {
          return const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: SizedBox(
                width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          );
        }
        return IconButton(
          tooltip: d == null ? 'Transmitir' : 'Transmitiendo a ${d.name}',
          icon: Icon(d == null ? Icons.cast : Icons.cast_connected,
              color: d == null ? null : Theme.of(context).colorScheme.primary),
          onPressed: () => showCastSheet(context, player),
        );
      },
    );
  }
}

Future<void> showCastSheet(BuildContext context, PlayerController player) {
  if (!cast.castSupported) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.cast),
        title: const Text('Transmitir desde el navegador'),
        content: const Text(
            'En la versión web, el navegador no deja que la página busque parlantes.\n\n'
            'Con Chrome o Edge: menú ⋮ → «Transmitir…» (en Edge: «Más herramientas» → '
            '«Transmitir contenido multimedia al dispositivo»), elegí el Chromecast o '
            'parlante Google Nest y, en «Fuentes», «Transmitir pestaña». Se escucha todo '
            'lo que suena en esta pestaña.\n\n'
            'Para elegir parlantes desde la app (incluidos Sonos y otros UPnP/DLNA) y '
            'controlarlos con sus botones, usá el Reproductor de Android o de Windows.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Entendido')),
        ],
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _CastSheet(player: player),
  );
}

class _CastSheet extends StatefulWidget {
  final PlayerController player;
  const _CastSheet({required this.player});

  @override
  State<_CastSheet> createState() => _CastSheetState();
}

class _CastSheetState extends State<_CastSheet> {
  // Los encontrados quedan guardados mientras la app está abierta.
  static final _known = <String, cast.CastDevice>{};
  StreamSubscription<cast.CastDevice>? _sub;
  bool _searching = false;
  double? _volume;
  Timer? _volTimer;

  PlayerController get player => widget.player;

  @override
  void initState() {
    super.initState();
    if (player.casting) {
      _readVolume();
    } else {
      _search();
    }
  }

  Future<void> _readVolume() async {
    final v = await player.castSession?.volume();
    if (mounted) setState(() => _volume = v);
  }

  void _search() {
    _sub?.cancel();
    setState(() => _searching = true);
    _sub = cast.discoverCastDevices(time: const Duration(seconds: 6)).listen(
      (d) {
        if (mounted) setState(() => _known['${d.kind.name}|${d.id}'] = d);
      },
      onDone: () {
        if (mounted) setState(() => _searching = false);
      },
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _volTimer?.cancel();
    super.dispose();
  }

  Future<void> _connect(cast.CastDevice d) async {
    Navigator.pop(context);
    await player.startCasting(d);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: AnimatedBuilder(
        animation: player,
        builder: (context, _) {
          final current = player.castDevice;
          if (current != null) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.cast_connected, color: scheme.primary),
                    title: Text('Transmitiendo a ${current.name}'),
                    subtitle: Text([current.kindLabel, if (current.model != null) current.model!]
                        .join(' · ')),
                  ),
                  if (_volume != null)
                    Row(
                      children: [
                        const Icon(Icons.volume_down),
                        Expanded(
                          child: Slider(
                            value: _volume!.clamp(0.0, 1.0),
                            onChanged: (v) {
                              setState(() => _volume = v);
                              // Se manda el valor cuando se deja de mover un instante.
                              _volTimer?.cancel();
                              _volTimer = Timer(const Duration(milliseconds: 250), () {
                                player.castSession?.setVolume(v).catchError((Object _) {});
                              });
                            },
                          ),
                        ),
                        const Icon(Icons.volume_up),
                      ],
                    ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(context);
                      player.stopCasting();
                    },
                    icon: const Icon(Icons.cancel_presentation),
                    label: const Text('Dejar de transmitir'),
                  ),
                ],
              ),
            );
          }
          final list = _known.values.toList()
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  title: Text('Transmitir a…', style: Theme.of(context).textTheme.titleLarge),
                  subtitle: const Text('Dispositivos en la misma red WiFi'),
                  trailing: _searching
                      ? const SizedBox(
                          width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                      : IconButton(
                          tooltip: 'Buscar de nuevo',
                          icon: const Icon(Icons.refresh),
                          onPressed: _search,
                        ),
                ),
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: Text(
                      _searching
                          ? 'Buscando Chromecast, Google Nest, Sonos y otros parlantes…'
                          : 'No se encontró ningún dispositivo. Revisá que este equipo y el '
                              'parlante estén en la misma red WiFi. En Windows, si apareció el '
                              'aviso del Firewall, hay que permitir el acceso en redes privadas.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final d in list)
                          ListTile(
                            leading: Icon(d.kind == cast.CastKind.chromecast
                                ? Icons.cast
                                : Icons.speaker),
                            title: Text(d.name),
                            subtitle: Text(
                                [d.kindLabel, if (d.model != null) d.model!].join(' · ')),
                            onTap: () => _connect(d),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    );
  }
}
