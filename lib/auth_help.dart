import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth/auth.dart' as auth;

/// Android: si Chrome no muestra la cuenta en la lista y manda a "agregar cuenta
/// al dispositivo" ("Esta cuenta ya existe…"), se puede seguir en otro navegador
/// o en una pestaña de incógnito, donde Google pide correo y contraseña.
class AuthHelp extends StatelessWidget {
  const AuthHelp({super.key});

  @override
  Widget build(BuildContext context) {
    if (auth.lastAuthUrl == null) return const SizedBox.shrink();
    final messenger = ScaffoldMessenger.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('¿La cuenta no aparece en la lista de Google o dice que "ya existe en el dispositivo"?',
            style: Theme.of(context).textTheme.bodySmall),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.open_in_browser),
              label: const Text('Abrir con otro navegador'),
              onPressed: () async {
                if (!await auth.openAuthWithChooser()) {
                  messenger.showSnackBar(const SnackBar(
                      content: Text('No se pudo abrir el selector; usá "Copiar enlace"')));
                }
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.copy),
              label: const Text('Copiar enlace'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: auth.lastAuthUrl!));
                messenger.showSnackBar(const SnackBar(
                    duration: Duration(seconds: 6),
                    content: Text('Enlace copiado. Pegalo en una pestaña de incógnito '
                        'o en otro navegador y entrá con el correo y la contraseña.')));
              },
            ),
          ],
        ),
      ],
    );
  }
}
