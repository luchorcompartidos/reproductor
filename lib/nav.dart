import 'package:flutter/material.dart';

import 'player.dart';
import 'player_page.dart';

/// Pestaña elegida (la comparten la pantalla principal y todas las demás).
final appTab = ValueNotifier<int>(0);

const tabBiblioteca = 0;
const tabRecientes = 1;
const tabFavoritos = 2;
const tabMarcadores = 3;
const tabListas = 4;
const tabCuentas = 5;

/// Pie de todas las pantallas: reproductor compacto + tira de pestañas.
/// En una pantalla secundaria, tocar una pestaña vuelve a la principal en esa pestaña.
class AppNavBar extends StatelessWidget {
  final PlayerController player;

  /// En la pantalla "Reproduciendo" no hace falta el reproductor compacto.
  final bool showMini;
  const AppNavBar({super.key, required this.player, this.showMini = true});

  @override
  Widget build(BuildContext context) {
    // Con el teclado abierto se esconde, para dejar lugar.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: appTab,
      builder: (context, tab, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showMini) MiniPlayer(player: player),
          NavigationBarTheme(
            data: NavigationBarThemeData(
              height: 64,
              labelTextStyle: WidgetStateProperty.all(
                  const TextStyle(fontSize: 11, overflow: TextOverflow.ellipsis)),
            ),
            child: NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) {
                Navigator.of(context).popUntil((r) => r.isFirst);
                appTab.value = i;
              },
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.library_music_outlined),
                    selectedIcon: Icon(Icons.library_music),
                    label: 'Biblioteca'),
                NavigationDestination(
                    icon: Icon(Icons.history), label: 'Recientes'),
                NavigationDestination(
                    icon: Icon(Icons.star_border),
                    selectedIcon: Icon(Icons.star),
                    label: 'Favoritos'),
                NavigationDestination(
                    icon: Icon(Icons.bookmark_border),
                    selectedIcon: Icon(Icons.bookmark),
                    label: 'Marcadores'),
                NavigationDestination(
                    icon: Icon(Icons.queue_music_outlined),
                    selectedIcon: Icon(Icons.queue_music),
                    label: 'Listas'),
                NavigationDestination(
                    icon: Icon(Icons.manage_accounts_outlined),
                    selectedIcon: Icon(Icons.manage_accounts),
                    label: 'Cuentas'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
