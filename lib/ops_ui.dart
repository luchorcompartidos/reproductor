import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'accounts.dart';
import 'auth_help.dart';
import 'drive_index.dart';
import 'drive_ops.dart';
import 'library.dart';
import 'local_files.dart' show localEmail;
import 'open_ui.dart';
import 'uploads.dart' show requestWritePermission;

int _byName(DriveItem a, DriveItem b) => normalize(a.name).compareTo(normalize(b.name));

/// Carpetas desde "Mi unidad" hasta [folderId] (incluida).
String folderPath(Library library, Account a, String? folderId) {
  final idx = library.indexOf(a);
  if (idx == null || folderId == null) return '';
  return idx.pathTo(folderId).map((f) => f.name).join(' / ');
}

/// Carpeta donde está [it] (en el índice de la app).
String? parentIn(Library library, Account a, DriveItem it) =>
    library.indexOf(a)?.parentOf[it.id];

/// Se puede renombrar o mover: es de una cuenta de Google y está en "Mi unidad".
bool canEdit(Library library, Account a, DriveItem it) {
  if (a.email == localEmail || it.isVirtual || !it.mine) return false;
  final idx = library.indexOf(a);
  if (idx == null || it.id == idx.rootId) return false;
  final path = idx.pathTo(it.id);
  return path.isNotEmpty && path.first.id == idx.rootId;
}

// ------------------------------------------------------------------ permisos y errores

/// Ejecuta [action]; si falta el permiso para modificar Drive, lo pide y reintenta una vez
/// (en Windows vuelve enseguida; en Android y la web hay que volver a tocar).
Future<bool> _withWrite(
    BuildContext context, Library library, Future<void> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      await action();
      return true;
    } on WriteDenied catch (e) {
      if (attempt > 0 || !context.mounted) {
        messenger.showSnackBar(SnackBar(
            duration: const Duration(seconds: 8),
            content: Text('Google sigue sin dar permiso para modificar ${e.account.title}. '
                'Probá "Volver a conectar" la cuenta.')));
        return false;
      }
      if (!await _grant(context, library, e.account)) return false;
      if (!context.mounted) return false;
    } on NeedsReconnect {
      messenger.showSnackBar(
          const SnackBar(content: Text('Hay que volver a conectar la cuenta')));
      return false;
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(duration: const Duration(seconds: 8), content: Text('$e')));
      return false;
    }
  }
  return false;
}

/// Pide el permiso de escritura. true = ya está (se puede reintentar ahora).
Future<bool> _grant(BuildContext context, Library library, Account a) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.lock_open),
      title: const Text('Falta permiso para modificar'),
      content: Text('${a.title} se conectó solo para escuchar. Para renombrar o mover, '
          'Google tiene que darle permiso para modificar archivos de Drive. '
          'Se abre Google: elegí ${a.email} y aceptá el permiso.'
          '${kIsWeb ? '\n\nAl volver, repetí lo que estabas haciendo.' : ''}'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ahora no')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Dar permiso')),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    final back = await requestWritePermission(library.store, a);
    if (back) return true;
    if (!kIsWeb && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Esperando a Google…'),
          content: const Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Aceptá el permiso en el navegador y tocá "Volver al Reproductor". '
                'Después, repetí lo que estabas haciendo.'),
            SizedBox(height: 12),
            AuthHelp(),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido')),
          ],
        ),
      );
    } else {
      messenger.showSnackBar(const SnackBar(
          content: Text('Cuando vuelvas de Google, repetí lo que estabas haciendo.')));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('No se pudo dar el permiso: $e')));
  }
  return false;
}

/// Muestra "trabajando…" mientras corre [work].
Future<T> _busy<T>(BuildContext context, String text, Future<T> Function() work) async {
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(children: [
        const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
        const SizedBox(width: 16),
        Expanded(child: Text(text)),
      ]),
    ),
  );
  try {
    return await work();
  } finally {
    nav.pop();
  }
}

// ------------------------------------------------------------------ renombrar

Future<void> renameEntry(
    BuildContext context, Library library, Account a, DriveItem it) async {
  final ctrl = TextEditingController(text: it.name);
  final dot = it.isFolder ? -1 : it.name.lastIndexOf('.');
  ctrl.selection =
      TextSelection(baseOffset: 0, extentOffset: dot > 0 ? dot : it.name.length);
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(it.isFolder ? 'Renombrar carpeta' : 'Renombrar archivo'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
          children: [
        Text('${a.title} · ${folderPath(library, a, parentIn(library, a, it))}',
            style: Theme.of(ctx).textTheme.bodySmall),
        const SizedBox(height: 8),
        TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre nuevo'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Renombrar')),
      ],
    ),
  );
  ctrl.dispose();
  final n = name?.trim() ?? '';
  if (n.isEmpty || n == it.name || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final ok = await _withWrite(context, library, () => DriveOps(library).rename(a, it, n));
  if (ok) messenger.showSnackBar(SnackBar(content: Text('Renombrado: $n')));
}

// ------------------------------------------------------------------ mover

Widget _place(BuildContext ctx, String label, Account a, String path) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(ctx).textTheme.labelLarge),
        Text('${a.title} (${a.email})'),
        Text(path.isEmpty ? 'Mi unidad' : path, style: Theme.of(ctx).textTheme.bodySmall),
      ]),
    );

/// Mover [it]: elegir la carpeta de destino (de esta u otra cuenta), confirmar y mover.
/// Devuelve true si salió de esta cuenta (se movió a otra).
Future<bool> moveEntry(BuildContext context, Library library, Account a, DriveItem it) async {
  final idx = library.indexOf(a);
  if (idx == null) return false;
  final from = parentIn(library, a, it) ?? idx.rootId;
  final pick = await Navigator.push<(Account, String)>(
    context,
    MaterialPageRoute(
      builder: (_) => FolderPickerPage(
        library: library,
        account: a,
        folderId: from,
        excludeId: it.id,
        title: 'Mover "${it.name}"',
      ),
    ),
  );
  if (pick == null || !context.mounted) return false;
  final (to, dest) = pick;
  final messenger = ScaffoldMessenger.of(context);
  final ops = DriveOps(library);
  final kind = it.isFolder ? 'la carpeta' : 'el archivo';
  final origin = [folderPath(library, a, from), it.name].where((s) => s.isNotEmpty).join(' / ');
  final target = folderPath(library, to, dest);

  // ---- dentro de la misma cuenta
  if (to.email == a.email) {
    if (dest == from) {
      messenger.showSnackBar(const SnackBar(content: Text('Ya está en esa carpeta')));
      return false;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mover $kind'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            _place(ctx, 'Origen', a, origin),
            _place(ctx, 'Destino', to, target),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mover')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;
    final done = await _withWrite(context, library, () => ops.moveWithin(a, it, dest));
    if (done) {
      messenger.showSnackBar(SnackBar(
          content: Text('Movido a ${target.isEmpty ? 'Mi unidad' : target}')));
    }
    return false;
  }

  // ---- a otra cuenta: revisar permisos y leer todo lo que hay que pasar
  TransferPlan? plan;
  final read = await _withWrite(context, library, () async {
    plan = await _busy(context, 'Revisando lo que hay que mover…', () async {
      await ops.checkWrite(a, it.id);
      await ops.checkWrite(to, dest);
      return ops.plan(a, it);
    });
  });
  final p = plan;
  if (!read || p == null || !context.mounted) return false;
  if (p.blocked.isNotEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('No se puede mover a otra cuenta'),
        content: SingleChildScrollView(
          child: Text('Esto no se puede copiar, así que no se movió nada:\n\n'
              '${p.blocked.take(10).map((b) => '• $b').join('\n')}'
              '${p.blocked.length > 10 ? '\n… y ${p.blocked.length - 10} más' : ''}'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido')),
        ],
      ),
    );
    return false;
  }
  final what = it.isFolder
      ? '${p.files} ${p.files == 1 ? 'archivo' : 'archivos'} (${formatBytes(p.bytes)}) '
          'en ${p.folders} ${p.folders == 1 ? 'carpeta' : 'carpetas'}'
      : '1 archivo (${formatBytes(p.bytes)})';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Mover $kind a otra cuenta'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          _place(ctx, 'Origen', a, origin),
          _place(ctx, 'Destino', to, target),
          Text('$what. Se bajan de ${a.title} y se suben a ${to.title} '
              '${it.isFolder ? 'con las mismas subcarpetas' : ''}. '
              'Al terminar, el original va a la papelera de ${a.title} '
              '(se puede recuperar desde Drive). Las listas, Favoritos y Marcadores pasan a '
              'apuntar a la copia nueva.'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mover')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;

  var cancel = false;
  final status = ValueNotifier<(int, int, String)>((0, p.bytes, ''));
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text('Moviendo a ${to.title}…'),
      content: ValueListenableBuilder<(int, int, String)>(
        valueListenable: status,
        builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
          LinearProgressIndicator(value: v.$2 == 0 ? null : (v.$1 / v.$2).clamp(0.0, 1.0).toDouble()),
          const SizedBox(height: 12),
          Text('${formatBytes(v.$1)} de ${formatBytes(v.$2)}${v.$3.isEmpty ? '' : '\n${v.$3}'}',
              maxLines: 3, overflow: TextOverflow.ellipsis),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => cancel = true, child: const Text('Cancelar')),
      ],
    ),
  );
  Object? error;
  try {
    await ops.moveAcross(a, p, to, dest,
        cancelled: () => cancel, onStep: (d, t, n) => status.value = (d, t, n));
  } catch (e) {
    error = e;
  }
  nav.pop();
  status.dispose();
  // Por las dudas, que las dos cuentas lean lo que cambió en Drive.
  library.refresh(a).then((_) {}, onError: (_) {});
  library.refresh(to).then((_) {}, onError: (_) {});

  if (error == null) {
    messenger.showSnackBar(SnackBar(
        content: Text('Movido a ${to.title} · ${target.isEmpty ? 'Mi unidad' : target}. '
            'El original quedó en la papelera de ${a.title}.')));
    return true;
  }
  final why = error is TransferCancelled
      ? 'Se canceló.'
      : error is NeedsReconnect
          ? 'Hay que volver a conectar la cuenta.'
          : 'No se pudo terminar: $error';
  messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 10),
      content: Text('$why El original quedó sin tocar en ${a.title}. Lo que ya se copió quedó '
          'en ${to.title}; si volvés a mover, no se copia de nuevo.')));
  return false;
}

// ------------------------------------------------------------------ elegir destino

/// Pantalla para elegir la carpeta de destino, en esta cuenta o en otra.
class FolderPickerPage extends StatefulWidget {
  final Library library;
  final Account account;
  final String? folderId;
  final String excludeId; // lo que se mueve (no se puede entrar ni elegir)
  final String title;
  const FolderPickerPage(
      {super.key,
      required this.library,
      required this.account,
      this.folderId,
      required this.excludeId,
      required this.title});

  @override
  State<FolderPickerPage> createState() => _FolderPickerPageState();
}

class _FolderPickerPageState extends State<FolderPickerPage> {
  late Account _a = widget.account;
  String? _folder;

  Library get _lib => widget.library;

  @override
  void initState() {
    super.initState();
    _folder = widget.folderId;
  }

  AccountIndex? get _idx => _lib.indexOf(_a);

  /// Carpeta actual (válida y dentro de "Mi unidad").
  String _current(AccountIndex idx) {
    final f = _folder;
    if (f == null || idx.items[f] == null) return idx.rootId;
    final path = idx.pathTo(f);
    if (path.isEmpty || path.first.id != idx.rootId) return idx.rootId;
    return f;
  }

  String? _up(AccountIndex idx, String cur) {
    if (cur == idx.rootId) return null;
    final p = idx.parentOf[cur];
    return (p == null || p == topId) ? idx.rootId : p;
  }

  @override
  Widget build(BuildContext context) {
    final accounts = [
      for (final x in _lib.store.accounts)
        if (_lib.indexOf(x) != null) x
    ];
    final idx = _idx;
    if (idx == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: const Center(child: Text('La música de esta cuenta no está disponible.')),
      );
    }
    final cur = _current(idx);
    final up = _up(idx, cur);
    final subs = [
      for (final c in idx.children[cur] ?? const <DriveItem>[])
        if (c.isFolder && !c.isVirtual && c.id != widget.excludeId) c
    ]..sort(_byName);
    final path = idx.pathTo(cur).map((f) => f.name).join(' / ');

    return PopScope(
      canPop: up == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && up != null) setState(() => _folder = up);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: Column(children: [
          if (accounts.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [
                const Text('Cuenta:  '),
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _a.email,
                    items: [
                      for (final x in accounts)
                        DropdownMenuItem(
                          value: x.email,
                          child: Row(children: [
                            Icon(Icons.circle, size: 12, color: Color(x.color)),
                            const SizedBox(width: 8),
                            Flexible(
                                child: Text(x.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
                          ]),
                        ),
                    ],
                    onChanged: (e) {
                      final next = accounts.where((x) => x.email == e).firstOrNull;
                      if (next == null) return;
                      setState(() {
                        _a = next;
                        _folder = null;
                      });
                    },
                  ),
                ),
              ]),
            ),
          ListTile(
            leading: up == null
                ? Icon(Icons.folder_open, color: Color(_a.color))
                : IconButton(
                    tooltip: 'Subir un nivel',
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: () => setState(() => _folder = up),
                  ),
            title: Text(path, maxLines: 3, overflow: TextOverflow.ellipsis),
            subtitle: Text(_a.email),
          ),
          const Divider(height: 1),
          Expanded(
            child: subs.isEmpty
                ? const Center(child: Text('No hay subcarpetas acá.'))
                : ListView(children: [
                    for (final f in subs)
                      ListTile(
                        leading: Icon(Icons.folder, color: Color(_a.color)),
                        title: Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => setState(() => _folder = f.id),
                      ),
                  ]),
          ),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: () => Navigator.pop(context, (_a, cur)),
              icon: const Icon(Icons.drive_file_move_outlined),
              label: Text(_a.email == widget.account.email
                  ? 'Mover aquí'
                  : 'Mover aquí (a otra cuenta)'),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opciones de una carpeta (mantener apretada): abrir, enlace de Drive, Marcadores, renombrar, mover.
Future<void> showFolderActions(
    BuildContext context, Library library, Account a, DriveItem f,
    {VoidCallback? onSelect}) async {
  final m = library.marks;
  final marked = m?.isBookmarked(a.email, f.id) == true;
  final editable = canEdit(library, a, f);
  final link = driveFolderLink(f.id);
  final v = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${a.title} · ${folderPath(library, a, parentIn(library, a, f))}'),
        ),
        ListTile(
          leading: const Icon(Icons.folder_open),
          title: const Text('Abrir carpeta en Reproductor'),
          onTap: () => Navigator.pop(ctx, 'open'),
        ),
        if (link != null) ...[
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: const Text('Abrir en Google Drive'),
            onTap: () => Navigator.pop(ctx, 'drive'),
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('Copiar enlace de Google Drive'),
            onTap: () => Navigator.pop(ctx, 'link'),
          ),
        ],
        if (m != null)
          ListTile(
            leading: Icon(marked ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
            title: Text(marked ? 'Quitar de Marcadores' : 'Agregar a Marcadores'),
            onTap: () => Navigator.pop(ctx, 'mark'),
          ),
        if (onSelect != null)
          ListTile(
            leading: const Icon(Icons.checklist),
            title: const Text('Seleccionar (para elegir varias)'),
            onTap: () => Navigator.pop(ctx, 'select'),
          ),
        if (editable) ...[
          ListTile(
            leading: const Icon(Icons.drive_file_rename_outline),
            title: const Text('Renombrar'),
            onTap: () => Navigator.pop(ctx, 'rename'),
          ),
          ListTile(
            leading: const Icon(Icons.drive_file_move_outlined),
            title: const Text('Mover a otra carpeta o cuenta'),
            onTap: () => Navigator.pop(ctx, 'move'),
          ),
        ],
      ])),
    ),
  );
  if (!context.mounted) return;
  if (v == 'select') onSelect?.call();
  if (v == 'open') openFolderInApp(context, library, a, f.id);
  if (v == 'drive') await openInDrive(context, a, link!);
  if (v == 'link') await copyText(context, link!, 'Enlace de la carpeta copiado');
  if (!context.mounted) return;
  if (v == 'mark') {
    m!.toggleBookmark(a.email, f.id, f.name);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(marked ? 'Quitada de Marcadores: ${f.name}' : 'Agregada a Marcadores: ${f.name}')));
  }
  if (v == 'rename') await renameEntry(context, library, a, f);
  if (v == 'move') await moveEntry(context, library, a, f);
}
