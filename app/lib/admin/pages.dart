import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/kit.dart';
import '../ui/otp_field.dart';
import '../ui/theme.dart';
import 'admin_strings.dart';
import 'app.dart' show adminAccent;
import 'client.dart';
import 'two_factor_admin.dart';
import 'download_stub.dart' if (dart.library.js_interop) 'download_web.dart';

// ───────────── Piezas comunes ─────────────

/// Ejecuta [f] y, si falla, lo avisa con un mensaje claro. Devuelve el resultado o null.
Future<R?> run<R>(BuildContext context, Future<R> Function() f, {String? ok}) async {
  final messenger = ScaffoldMessenger.of(context);
  final s = context.a;
  try {
    final r = await f();
    if (ok != null) messenger.showSnackBar(notice(ok, kind: NoticeKind.success));
    return r;
  } on AdminError catch (e) {
    messenger.showSnackBar(notice(s.error(e.code, e.message), kind: NoticeKind.error));
    return null;
  }
}

/// Carga [load] y pinta [builder] con los datos; con error, un aviso y «Reintentar».
class Loaded extends StatefulWidget {
  final Future<Map<String, dynamic>> Function() load;
  final Widget Function(BuildContext context, Map<String, dynamic> data, Future<void> Function() reload) builder;
  const Loaded({super.key, required this.load, required this.builder});

  @override
  State<Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<Loaded> {
  Map<String, dynamic>? data;
  AdminError? error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final d = await widget.load();
      if (mounted) {
        setState(() {
          data = d;
          error = null;
        });
      }
    } on AdminError catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.a.error(error!.code, error!.message), style: T.tx(14, FontWeight.w600, T.textDim)),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: _reload, child: Text(context.a.retry)),
          ],
        ),
      );
    }
    if (data == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(onRefresh: _reload, child: widget.builder(context, data!, _reload));
  }
}

/// Una sección sin nada que enseñar.
/// El nombre de una hucha en el panel: las cifradas no lo enseñan (el servidor no lo puede leer).
String jarTitle(AdminS s, Map<String, dynamic> j) =>
    j['encrypted'] == true ? s.encryptedJar : ((j['name'] as String).isEmpty ? s.noName : j['name'] as String);

Widget emptyPage(String text) => pageList([
  Padding(
    padding: const EdgeInsets.all(32),
    child: Center(child: Text(text)),
  ),
]);

/// Lista con margen, para el cuerpo de cada sección.
Widget pageList(List<Widget> children) => ListView(
  physics: const AlwaysScrollableScrollPhysics(),
  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
  children: children,
);

/// Una fila de lista: icono o inicial, título, líneas debajo y algo a la derecha.
class Row2 extends StatelessWidget {
  final Widget leading;
  final String title;
  final List<String> lines;
  final Widget? trailing;
  final VoidCallback? onTap;
  final List<Widget> badges;
  const Row2({
    super.key,
    required this.leading,
    required this.title,
    this.lines = const [],
    this.trailing,
    this.onTap,
    this.badges = const [],
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      // Estrecho: los botones de la derecha pasan debajo, para no apretar el texto.
      child: LayoutBuilder(
        builder: (context, c) {
          final narrow = c.maxWidth < 440 && trailing != null && trailing is! Icon;
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(title, style: T.tx(15, FontWeight.w700, T.text)),
                  ...badges,
                ],
              ),
              for (final l in lines) Text(l, style: T.tx(12.5, FontWeight.w500, T.textDim)),
              if (narrow) Align(alignment: Alignment.centerLeft, child: trailing),
            ],
          );
          return Row(
            children: [
              leading,
              const SizedBox(width: 14),
              Expanded(child: text),
              if (!narrow) ?trailing,
            ],
          );
        },
      ),
    ),
  );
}

Widget avatar(BuildContext context, String name, {Color? color}) {
  final c = color ?? context.accent.color;
  return CircleAvatar(
    radius: 20,
    backgroundColor: c.withValues(alpha: 0.16),
    child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: T.tx(16, FontWeight.w800, c)),
  );
}

Widget iconBox(BuildContext context, IconData icon, {Color? color}) {
  final c = color ?? context.accent.color;
  return Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(14)),
    child: Icon(icon, color: c, size: 22),
  );
}

Widget badge(String text, Color color) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
  decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
  child: Text(text, style: T.tx(11.5, FontWeight.w700, color)),
);

/// Elegir una opción de una lista (en recuadros, como en la app).
Future<V?> choose<V>(
  BuildContext context,
  String title,
  List<(V, String, String?, IconData?)> options, {
  V? selected,
  Set<V> danger = const {},
}) {
  final ac = context.accent;
  return showDialog<V>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf1,
      title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (v, label, sub, icon) in options)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: v == selected ? ac.container : T.surf2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: v == selected ? BorderSide(color: ac.color) : BorderSide.none,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.pop(ctx, v),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          if (icon != null) ...[
                            Icon(icon, color: danger.contains(v) ? T.expense : ac.light),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label, style: T.tx(15, FontWeight.w700, danger.contains(v) ? T.expense : T.text)),
                                if (sub != null) Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
                              ],
                            ),
                          ),
                          if (v == selected) Icon(Icons.check_rounded, color: ac.color),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.a.cancel))],
    ),
  );
}

/// Diálogo con campos de texto; devuelve los valores o null si se cancela.
/// [header] va encima de los campos y [extra] debajo. Los campos de [codes] son el código de la verificación en dos
/// pasos (teclado numérico, «123 456»); si su valor es true, con un botón para escribir un código de recuperación.
Future<List<String>?> askFields(
  BuildContext context,
  String title,
  List<(String label, bool secret, String initial)> fields, {
  String? ok,
  Widget Function(StateSetter set)? extra,
  Widget? header,
  Map<int, bool> codes = const {},
}) {
  final ctrls = [for (final f in fields) TextEditingController(text: f.$3)];
  final recovery = {for (final i in codes.keys) i: false};
  final s = context.a;
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        backgroundColor: T.surf1,
        title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?header,
              for (var i = 0; i < fields.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: codes.containsKey(i)
                      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          otpField(ctrls[i],
                              label: recovery[i]! ? s.tfRecoveryCode : fields[i].$1,
                              recovery: recovery[i]!,
                              autofocus: i == 0,
                              onSubmitted: i == fields.length - 1
                                  ? (_) => Navigator.pop(ctx, [for (final c in ctrls) c.text.trim()])
                                  : null),
                          if (codes[i]!)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                onPressed: () => set(() {
                                  recovery[i] = !recovery[i]!;
                                  ctrls[i].clear();
                                }),
                                child: Text(recovery[i]! ? s.tfUseApp : s.tfUseRecovery),
                              ),
                            ),
                        ])
                      : TextField(
                          controller: ctrls[i],
                          autofocus: i == 0,
                          obscureText: fields[i].$2,
                          decoration: InputDecoration(labelText: fields[i].$1),
                          onSubmitted: i == fields.length - 1
                              ? (_) => Navigator.pop(ctx, [for (final c in ctrls) c.text.trim()])
                              : null,
                        ),
                ),
              if (extra != null) extra(set),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, [for (final c in ctrls) c.text.trim()]),
            child: Text(ok ?? s.save),
          ),
        ],
      ),
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String body, String ok, {bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T.surf1,
        title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
        content: SizedBox(width: 420, child: Text(body, style: T.tx(14, FontWeight.w500, T.textDim))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.a.cancel)),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ok),
          ),
        ],
      ),
    ) ??
    false;

/// Texto normalizado para comparar lo escrito: minúsculas, sin tildes y con los espacios justos.
String _norm(String s) {
  const from = 'áéíóúüñàèìòù', to = 'aeiouunaeiou';
  final b = StringBuffer();
  for (final ch in s.trim().toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ');
}

/// Confirmar un borrado escribiendo [expected] (el nombre de la hucha o unas palabras). El botón, en rojo, solo se activa
/// cuando lo escrito coincide.
Future<bool> confirmByTyping(
  BuildContext context, {
  required String title,
  required String body,
  required String expected,
  required String prompt,
  required String hint,
  String? show,
}) async {
  final s = context.a;
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final matches = _norm(ctrl.text) == _norm(expected);
        return AlertDialog(
          backgroundColor: T.surf1,
          title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(body, style: T.tx(14, FontWeight.w500, T.textDim)),
                  const SizedBox(height: 14),
                  Text(prompt, style: T.tx(14, FontWeight.w700, T.text)),
                  if (show != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: T.surf2, borderRadius: BorderRadius.circular(12)),
                      child: SelectableText(
                        show,
                        textAlign: TextAlign.center,
                        style: T.tx(18, FontWeight.w800, T.text).copyWith(letterSpacing: 1),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: InputDecoration(hintText: hint),
                    onChanged: (_) => set(() {}),
                    onSubmitted: (_) {
                      if (matches) Navigator.pop(ctx, true);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense),
              onPressed: matches ? () => Navigator.pop(ctx, true) : null,
              child: Text(s.delete),
            ),
          ],
        );
      },
    ),
  );
  return ok == true;
}

/// Pide un número entre [min] y [max] y lo guarda en el ajuste [key]. Devuelve true si se ha guardado.
Future<bool> editNumberSetting(
  BuildContext context,
  AdminClient client,
  String key,
  String label,
  String current,
  int min,
  int max,
) async {
  final s = context.a;
  final r = await askFields(context, label, [(label, false, current)]);
  if (r == null || !context.mounted) return false;
  final n = int.tryParse(r[0].trim());
  if (n == null || n < min || n > max) {
    ScaffoldMessenger.of(context).showSnackBar(notice(s.badValue, kind: NoticeKind.warning));
    return false;
  }
  return await run(context, () => client.put('settings', {key: '$n'}), ok: s.saved) != null;
}

List<Map<String, dynamic>> listOf(Map<String, dynamic> d, String k) => [
  for (final x in (d[k] as List? ?? const [])) (x as Map).cast<String, dynamic>(),
];

// ───────────── Resumen ─────────────

class SummaryPage extends StatelessWidget {
  final AdminClient client;
  final void Function(int section) go;
  const SummaryPage({super.key, required this.client, required this.go});

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return Loaded(
      load: () => client.get('summary'),
      builder: (context, d, reload) {
        final unseen = d['unseenErrors'] as int? ?? 0;
        Widget card(IconData icon, String label, String value, String? sub, {int? goTo, Color? color}) => Panel(
          padding: EdgeInsets.zero,
          radius: 22,
          child: InkWell(
            onTap: goTo == null ? null : () => go(goTo),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  iconBox(context, icon, color: color),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: T.tx(12.5, FontWeight.w600, T.textDim)),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(value, style: T.tx(20, FontWeight.w800, T.text)),
                        ),
                        if (sub != null)
                          Text(
                            sub,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: T.tx(12, FontWeight.w500, T.textDim),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final cards = [
          card(Icons.people_alt_rounded, s.users, s.num(d['users'] as int), s.admins(d['admins'] as int), goTo: 1),
          card(
            Icons.devices_rounded,
            s.devices,
            '${d['devices']}',
            s.activeDevices(d['activeDevices'] as int),
            goTo: 1,
          ),
          card(Icons.savings_rounded, s.jars, '${d['jars']}', s.rows(d['rows'] as int), goTo: 2),
          card(Icons.backup_rounded, s.lastBackup, s.when(d['lastBackup'] as int?), null, goTo: 4),
          card(
            Icons.bug_report_rounded,
            s.errors,
            unseen == 0 ? s.noUnseenErrors : s.unseenErrors(unseen),
            null,
            goTo: 5,
            color: unseen > 0 ? T.expense : null,
          ),
          card(
            Icons.storage_rounded,
            s.database,
            s.bytes(d['dbBytes'] as int?),
            [
              '${s.freeSpace}: ${s.bytes(d['freeBytes'] as int?)}',
              if ((d['reclaimableBytes'] as int? ?? 0) > 0) s.reclaimable(s.bytes(d['reclaimableBytes'] as int)),
            ].join(' · '),
            goTo: 4,
          ),
          card(
            Icons.dns_rounded,
            s.version,
            '${d['version']}',
            '${s.uptime}: ${s.duration(d['uptimeSeconds'] as int)}',
          ),
        ];
        return LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
            const gap = 12.0;
            final w = (c.maxWidth - 32 - gap * (cols - 1)) / cols;
            return pageList([
              TwoFactorOfferCard(client: client),
              UpdateCard(client: client),
              const SizedBox(height: 12),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [for (final x in cards) SizedBox(width: w, child: x)],
              ),
            ]);
          },
        );
      },
    );
  }
}

/// Actualizaciones del servidor: si hay versión nueva, sus novedades y, con el servicio de actualización instalado,
/// el botón para instalarla (lo hace un servicio aparte, como root, y solo si está firmada por el proyecto).
class UpdateCard extends StatefulWidget {
  final AdminClient client;
  const UpdateCard({super.key, required this.client});

  @override
  State<UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<UpdateCard> with SingleTickerProviderStateMixin {
  Map<String, dynamic>? u;
  bool busy = false;

  /// Destello al terminar de buscar sin novedades: la tarjeta se tiñe del acento y vuelve rápido a su color.
  late final _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool check = false}) async {
    setState(() => busy = true);
    try {
      final r = check ? await widget.client.post('update/check') : await widget.client.get('update');
      if (mounted) setState(() => u = r);
      if (check && mounted && r['available'] != true) _flash.forward(from: 0);
    } catch (_) {
      // Servidor de antes de 0.9.7 o sin conexión: la tarjeta no se enseña.
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _notes() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf1,
      title: Text(context.a.whatsNew, style: T.tx(18, FontWeight.w800, T.text)),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: SelectableText(u!['notes'] as String? ?? '', style: T.tx(13.5, FontWeight.w500, T.text)),
        ),
      ),
      actions: [
        if (u!['url'] != null)
          TextButton(onPressed: () => openUrl(u!['url'] as String), child: Text(context.a.download)),
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.a.close)),
      ],
    ),
  );

  Future<void> _apply() async {
    final s = context.a;
    final to = u!['latest'] as String;
    if (!await confirm(context, s.updateQ(to), s.updateBody, s.updateNow)) return;
    if (!mounted) return;
    final r = await run(context, () => widget.client.post('update/apply'));
    if (r == null || !mounted) return;
    // Esperar a que el servidor vuelva con la versión nueva (o diga qué ha fallado) y recargar el panel.
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _UpdatingDialog(client: widget.client, to: to),
    );
    if (!mounted) return;
    if (result == 'done') {
      reloadPage();
    } else if (result != null) {
      ScaffoldMessenger.of(context).showSnackBar(notice(s.updateFailed(result), kind: NoticeKind.error));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final x = u;
    if (x == null) return const SizedBox.shrink();
    final available = x['available'] == true;
    final status = (x['status'] as Map?)?.cast<String, dynamic>();
    final failed = status?['state'] == 'error' ? status!['message'] as String? : null;
    final lines = <String>[
      if (x['error'] != null && !available) s.checkFailed,
      if (x['checkedAt'] != null) s.checkedAt(s.when(x['checkedAt'] as int)),
      if (available && x['selfUpdate'] != true) x['docker'] == true ? s.updateDocker : s.updateManual,
      if (failed != null) s.updateFailed(failed),
      if (status?['state'] == 'publishing') s.updatePublishing,
    ];
    final card = Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              iconBox(context, available ? Icons.new_releases_rounded : Icons.verified_rounded),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.updates, style: T.tx(12.5, FontWeight.w600, T.textDim)),
                    Text(
                      available
                          ? s.updateAvailable(x['latest'] as String)
                          : x['latest'] == null
                          ? s.currentVersion(x['current'] as String)
                          : s.upToDate(x['current'] as String),
                      style: T.tx(16, FontWeight.w800, available ? context.accent.light : T.text),
                    ),
                    for (final l in lines)
                      Text(
                        l,
                        style: T.tx(
                          12,
                          FontWeight.w500,
                          l == lines.lastOrNull && failed != null ? T.expense : T.textDim,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (available && x['selfUpdate'] == true)
                  FilledButton.icon(
                    onPressed: x['pending'] == true ? null : _apply,
                    icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                    label: Text(s.updateNow),
                  ),
                if (available) OutlinedButton(onPressed: _notes, child: Text(s.whatsNew)),
                TextButton(onPressed: busy ? null : () => _load(check: true), child: Text(s.checkNow)),
              ],
            ),
          ),
        ],
      ),
    );
    return Stack(
      children: [
        card,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _flash,
              builder: (context, _) {
                // Sube enseguida y se apaga despacio (como al pulsar la tarjeta).
                final v = _flash.value, a = v < 0.15 ? v / 0.15 : 1 - Curves.easeOut.transform((v - 0.15) / 0.85);
                return a <= 0 || !_flash.isAnimating
                    ? const SizedBox.shrink()
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.accent.color.withValues(alpha: 0.30 * a),
                          borderRadius: BorderRadius.circular(22),
                        ),
                      );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _UpdatingDialog extends StatefulWidget {
  final AdminClient client;
  final String to;
  const _UpdatingDialog({required this.client, required this.to});

  @override
  State<_UpdatingDialog> createState() => _UpdatingDialogState();
}

class _UpdatingDialogState extends State<_UpdatingDialog> {
  bool _stop = false;

  @override
  void initState() {
    super.initState();
    _poll();
  }

  @override
  void dispose() {
    _stop = true;
    super.dispose();
  }

  /// Cada pocos segundos (hasta 15 min): mientras se reinicia el servidor, las peticiones fallan; se sigue esperando.
  Future<void> _poll() async {
    final until = DateTime.now().add(const Duration(minutes: 15));
    var started = false;
    while (!_stop && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(seconds: 3));
      try {
        final r = await widget.client.get('update');
        if (r['current'] == widget.to) return _close('done');
        final st = (r['status'] as Map?)?.cast<String, dynamic>();
        if (st != null && st['state'] != 'error') started = true;
        if (started && st?['state'] == 'error') return _close(st!['message'] as String? ?? '?');
      } catch (_) {}
    }
    if (mounted) _close(context.a.checkFailed);
  }

  void _close(String result) {
    if (mounted && !_stop) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return AlertDialog(
      backgroundColor: T.surf1,
      content: Row(
        children: [
          const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.updating(widget.to), style: T.tx(15, FontWeight.w700, T.text)),
                const SizedBox(height: 4),
                Text(s.updatingSub, style: T.tx(12.5, FontWeight.w500, T.textDim)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────── Usuarios ─────────────

class UsersPage extends StatefulWidget {
  final AdminClient client;
  final String me;
  const UsersPage({super.key, required this.client, required this.me});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  Key key = UniqueKey();
  void _refresh() => setState(() => key = UniqueKey());

  Future<void> _create() async {
    final s = context.a;
    var admin = false;
    final r = await askFields(
      context,
      s.newUser,
      [(s.username, false, ''), (s.password, true, ''), (s.displayName, false, '')],
      ok: s.create,
      extra: (set) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(s.isAdmin, style: T.tx(15, FontWeight.w600, T.text)),
        value: admin,
        onChanged: (v) => set(() => admin = v),
      ),
    );
    if (r == null || !mounted) return;
    final ok = await run(
      context,
      () => widget.client.post('users', {'username': r[0], 'password': r[1], 'displayName': r[2], 'isAdmin': admin}),
      ok: s.done,
    );
    if (ok != null) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return Scaffold(
      backgroundColor: T.bg,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.person_add_rounded),
        label: Text(s.newUser),
      ),
      body: Loaded(
        key: key,
        load: () => widget.client.get('users'),
        builder: (context, d, reload) => pageList([
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final u in listOf(d, 'users'))
                  Row2(
                    leading: avatar(
                      context,
                      u['username'] as String,
                      color: u['disabled'] == true ? T.textFaint : null,
                    ),
                    title: u['displayName'] != '' ? '${u['displayName']} (${u['username']})' : u['username'] as String,
                    badges: [
                      if (u['isAdmin'] == true) badge(s.admin, context.accent.color),
                      if (u['disabled'] == true) badge(s.disabled, T.expense),
                    ],
                    lines: [
                      '${s.devicesCount((u['devices'] as List).where((x) => x['revoked'] != true).length)} · ${s.jarsCount((u['jars'] as List).length)}',
                      s.lastSeen(s.when(u['lastSeenAt'] as int?)),
                    ],
                    trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
                    onTap: () async {
                      await showDialog<void>(
                        context: context,
                        builder: (_) => UserDialog(client: widget.client, user: u, me: widget.me),
                      );
                      _refresh();
                    },
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// Un usuario: datos, acciones y sus dispositivos.
class UserDialog extends StatefulWidget {
  final AdminClient client;
  final Map<String, dynamic> user;
  final String me;
  const UserDialog({super.key, required this.client, required this.user, required this.me});

  @override
  State<UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends State<UserDialog> {
  late Map<String, dynamic> u = widget.user;
  String get id => u['id'] as String;

  Future<void> _patch(Map<String, Object?> body, {String? ok}) async {
    final r = await run(context, () => widget.client.patch('users/$id', body), ok: ok ?? context.a.saved);
    if (r != null && mounted) setState(() => u = (r['user'] as Map).cast<String, dynamic>());
  }

  Future<void> _delete() async {
    final s = context.a;
    final impact = await run(context, () => widget.client.get('users/$id/impact'));
    if (impact == null || !mounted) return;
    final shared = listOf(impact, 'shared'), deleted = listOf(impact, 'deleted');
    final owners = <String, String>{
      for (final j in shared)
        j['jarId'] as String:
            (listOf(j, 'members').where((m) => m['role'] == 'editor').firstOrNull ??
                    listOf(j, 'members').first)['userId']
                as String,
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: T.surf1,
          title: Text(s.deleteUserQ(u['username'] as String), style: T.tx(18, FontWeight.w800, T.text)),
          content: SizedBox(
            width: 460,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(s.deleteUserBody, style: T.tx(14, FontWeight.w500, T.textDim)),
                if (shared.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(s.passTo, style: T.tx(14, FontWeight.w700, T.text)),
                  for (final j in shared)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              jarTitle(s, j),
                              style: T.tx(14, FontWeight.w600, T.text),
                            ),
                          ),
                          DropdownButton<String>(
                            value: owners[j['jarId']],
                            items: [
                              for (final m in listOf(j, 'members'))
                                DropdownMenuItem(
                                  value: m['userId'] as String,
                                  child: Text('${m['username']} · ${s.role(m['role'] as String)}'),
                                ),
                            ],
                            onChanged: (v) => set(() => owners[j['jarId'] as String] = v!),
                          ),
                        ],
                      ),
                    ),
                ],
                if (deleted.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(s.willDelete, style: T.tx(14, FontWeight.w700, T.expense)),
                  for (final j in deleted)
                    Text(
                      '· ${jarTitle(s, j)}',
                      style: T.tx(14, FontWeight.w500, T.text),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.deleteUser),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final r = await run(context, () => widget.client.delete('users/$id', {'newOwners': owners}), ok: s.done);
    if (r != null && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final devices = listOf(u, 'devices');
    final jars = listOf(u, 'jars');
    final isMe = id == widget.me;
    Widget action(IconData icon, String label, VoidCallback onTap, {bool danger = false}) => ListTile(
      dense: true,
      leading: Icon(icon, color: danger ? T.expense : T.textDim),
      title: Text(label, style: T.tx(14.5, FontWeight.w600, danger ? T.expense : T.text)),
      onTap: onTap,
    );
    return AlertDialog(
      backgroundColor: T.surf1,
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
      title: Row(
        children: [
          avatar(context, u['username'] as String),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(u['username'] as String, style: T.tx(18, FontWeight.w800, T.text)),
                if (u['displayName'] != '')
                  Text(u['displayName'] as String, style: T.tx(13, FontWeight.w500, T.textDim)),
              ],
            ),
          ),
          if (u['twoFactor'] == true) Padding(padding: const EdgeInsets.only(right: 6), child: badge(s.tfShort, T.income)),
          if (u['isAdmin'] == true) badge(s.admin, context.accent.color),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: ListView(
          shrinkWrap: true,
          children: [
            action(Icons.badge_rounded, s.rename, () async {
              final r = await askFields(context, s.rename, [(s.displayName, false, u['displayName'] as String)]);
              if (r != null) await _patch({'displayName': r[0]});
            }),
            action(Icons.alternate_email_rounded, s.changeUsername, () async {
              final r = await askFields(context, s.changeUsername, [(s.username, false, u['username'] as String)]);
              if (r != null && r[0].isNotEmpty) await _patch({'username': r[0]});
            }),
            action(Icons.password_rounded, s.resetPassword, () async {
              final r = await askFields(context, s.resetPassword, [(s.newPassword, true, '')],
                  extra: u['encryption'] == true
                      ? (_) => Text(s.resetPasswordE2e, style: T.tx(13, FontWeight.w600, T.expense))
                      : null);
              if (r != null && r[0].isNotEmpty) await _patch({'password': r[0]}, ok: s.passwordChanged);
            }),
            if (!isMe)
              action(
                Icons.admin_panel_settings_rounded,
                u['isAdmin'] == true ? s.removeAdmin : s.makeAdmin,
                () => _patch({'isAdmin': u['isAdmin'] != true}),
              ),
            // Ha perdido el móvil de los códigos: entrar solo con la contraseña (queda en el registro).
            if (!isMe && u['twoFactor'] == true)
              action(Icons.phonelink_erase_rounded, s.tfRemove, () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: T.surf1,
                    title: Text(s.tfRemove, style: T.tx(18, FontWeight.w800, T.text)),
                    content: Text(s.tfRemoveQ(u['username'] as String), style: T.tx(14, FontWeight.w500, T.textDim)),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.tfDisable)),
                    ],
                  ),
                );
                if (ok != true || !context.mounted) return;
                final r = await run(context, () => widget.client.delete('users/$id/2fa'), ok: s.tfRemoved);
                if (r != null && mounted) setState(() => u = {...u, 'twoFactor': false});
              }),
            if (!isMe)
              action(
                u['disabled'] == true ? Icons.check_circle_rounded : Icons.block_rounded,
                u['disabled'] == true ? s.enable : s.disable,
                () => _patch({'disabled': u['disabled'] != true}),
                danger: u['disabled'] != true,
              ),
            if (jars.isNotEmpty) ...[
              const SizedBox(height: 8),
              SectionLabel(s.jars),
              for (final j in jars)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                  child: Text(
                    '${jarTitle(s, j)} · ${s.role(j['role'] as String)}',
                    style: T.tx(14, FontWeight.w500, T.text),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            SectionLabel(s.devices),
            for (final dv in devices)
              // Nombre y última conexión ocupan todo el ancho; «Cerrar sesión», a la derecha si cabe y si no, debajo.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final revoked = dv['revoked'] == true;
                    // Con la sesión cerrada, se puede quitar de la lista (p. ej. el mismo móvil que volvió a entrar).
                    final button = revoked
                        ? TextButton(
                            style: TextButton.styleFrom(foregroundColor: T.expense),
                            onPressed: () async {
                              final r = await run(context, () => widget.client.delete('devices/${dv['id']}/record'));
                              if (r != null && mounted) {
                                setState(() => (u['devices'] as List).removeWhere((x) => (x as Map)['id'] == dv['id']));
                              }
                            },
                            child: Text(s.deleteDevice),
                          )
                        : TextButton(
                            onPressed: () async {
                              final r = await run(
                                context,
                                () => widget.client.delete('devices/${dv['id']}'),
                                ok: s.revoked,
                              );
                              if (r != null && mounted) setState(() => dv['revoked'] = true);
                            },
                            child: Text(s.revoke),
                          );
                    final narrow = c.maxWidth < 380;
                    final info = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (dv['name'] as String).isEmpty ? (dv['platform'] as String) : dv['name'] as String,
                          style: T.tx(14, FontWeight.w600, revoked ? T.textFaint : T.text),
                        ),
                        Text(
                          revoked ? s.revoked : s.lastSeen(s.when(dv['lastSeenAt'] as int?)),
                          style: T.tx(12, FontWeight.w500, T.textDim),
                        ),
                        if (narrow) button,
                      ],
                    );
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            revoked ? Icons.phonelink_erase_rounded : Icons.smartphone_rounded,
                            color: revoked ? T.textFaint : T.textDim,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(child: info),
                        if (!narrow) button,
                      ],
                    );
                  },
                ),
              ),
            if (devices.where((d) => d['revoked'] == true).length >= 2)
              action(Icons.delete_sweep_rounded, s.deleteRevokedDevices, () async {
                final r = await run(context, () => widget.client.delete('users/$id/revoked-devices'));
                if (r == null || !context.mounted) return;
                ScaffoldMessenger.of(context)
                    .showSnackBar(notice(s.deletedDevices(r['deleted'] as int), kind: NoticeKind.success));
                setState(() => (u['devices'] as List).removeWhere((x) => (x as Map)['revoked'] == true));
              }, danger: true),
            if (!isMe) ...[
              const SizedBox(height: 8),
              action(Icons.delete_outline_rounded, s.deleteUser, _delete, danger: true),
            ],
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.close))],
    );
  }
}

// ───────────── Huchas ─────────────

class JarsPage extends StatefulWidget {
  final AdminClient client;
  const JarsPage({super.key, required this.client});

  @override
  State<JarsPage> createState() => _JarsPageState();
}

class _JarsPageState extends State<JarsPage> {
  Key key = UniqueKey();
  void _refresh() => setState(() => key = UniqueKey());

  /// Selección múltiple: null = sin seleccionar; si no, los ids marcados.
  Set<String>? selected;
  List<Map<String, dynamic>> _jars = const [];

  Future<void> _deleteSelected() async {
    final s = context.a;
    final ids = selected!.toList();
    final chosen = [
      for (final j in _jars)
        if (ids.contains(j['id'])) j,
    ];
    final words = (List.of(s.confirmWords)..shuffle(Random())).take(3).join(' ');
    final names = [for (final j in chosen) jarTitle(s, j)];
    if (!await confirmByTyping(
      context,
      title: s.deleteJarsQ(chosen.length),
      body: '${names.join(' · ')}\n\n${s.deleteJarsBody}',
      expected: words,
      prompt: s.typeWords,
      hint: s.typeWordsHint,
      show: words,
    )) {
      return;
    }
    if (!mounted) return;
    var done = 0;
    for (final (i, j) in chosen.indexed) {
      final confirm = (j['name'] as String).isEmpty ? j['id'] as String : j['name'] as String;
      // Se compacta la base solo tras la última.
      final last = i == chosen.length - 1;
      final r = await run(
        context,
        () => widget.client.call('DELETE', 'jars/${j['id']}${last ? '' : '?compact=0'}', {'confirm': confirm}),
      );
      if (r == null || !mounted) break;
      done++;
    }
    if (!mounted) return;
    if (done > 0) ScaffoldMessenger.of(context).showSnackBar(notice(s.deletedN(done), kind: NoticeKind.success));
    setState(() => selected = null);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final sel = selected;
    return Scaffold(
      backgroundColor: T.bg,
      bottomNavigationBar: sel == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(s.selectedN(sel.length), maxLines: 2, style: T.tx(15, FontWeight.w700, T.text)),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense),
                      onPressed: sel.isEmpty ? null : _deleteSelected,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(s.deleteN(sel.length)),
                    ),
                  ],
                ),
              ),
            ),
      body: Loaded(
        key: key,
        load: () => widget.client.get('jars'),
        builder: (context, d, reload) {
          final jars = _jars = listOf(d, 'jars');
          if (jars.isEmpty) return emptyPage(s.noJars);
          return pageList([
            // Cabecera: cuántas hay y, a la derecha, seleccionar (separado de la lista).
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 0, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${jars.length} ${s.jars.toLowerCase()}', style: T.tx(14, FontWeight.w600, T.textDim)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => selected = sel == null ? <String>{} : null),
                    icon: Icon(sel == null ? Icons.checklist_rounded : Icons.close_rounded, size: 18),
                    label: Text(sel == null ? s.select : s.cancel),
                  ),
                ],
              ),
            ),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final j in jars)
                    Row2(
                      leading: sel == null
                          ? iconBox(context, Icons.savings_rounded, color: j['deleted'] == true ? T.textFaint : null)
                          : Checkbox(
                              value: sel.contains(j['id']),
                              onChanged: (v) =>
                                  setState(() => v == true ? sel.add(j['id'] as String) : sel.remove(j['id'])),
                            ),
                      title: jarTitle(s, j),
                      badges: [
                        if (j['encrypted'] == true) badge(s.encryptedBadge, context.accent.color),
                        if (j['deleted'] == true) badge(s.deletedInApp, T.textDim),
                      ],
                      lines: [
                        [
                          for (final m in listOf(j, 'members'))
                            '${m['username']} (${s.role(m['role'] as String).toLowerCase()})',
                        ].join(' · '),
                        '${s.rows(j['rows'] as int)} · ${s.lastChange(s.when(j['lastChange'] as int?))}',
                      ],
                      trailing: sel == null ? Icon(Icons.chevron_right_rounded, color: T.textFaint) : null,
                      onTap: () async {
                        if (sel != null) {
                          setState(() => sel.contains(j['id']) ? sel.remove(j['id']) : sel.add(j['id'] as String));
                          return;
                        }
                        await showDialog<void>(
                          context: context,
                          builder: (_) => JarDialog(client: widget.client, jar: j),
                        );
                        _refresh();
                      },
                    ),
                ],
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class JarDialog extends StatelessWidget {
  final AdminClient client;
  final Map<String, dynamic> jar;
  const JarDialog({super.key, required this.client, required this.jar});

  String get id => jar['id'] as String;

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final name = jarTitle(s, jar);
    final members = listOf(jar, 'members');
    Future<void> member(Map<String, dynamic> m) async {
      if (m['role'] == 'owner') return;
      final v = await choose<String>(
        context,
        m['username'] as String,
        [
          ('editor', s.editor, null, Icons.edit_rounded),
          ('viewer', s.viewer, null, Icons.visibility_rounded),
          ('owner', s.makeOwner, null, Icons.workspace_premium_rounded),
          ('remove', s.removeMember, null, Icons.person_remove_rounded),
        ],
        selected: m['role'] as String,
        danger: {'remove'},
      );
      if (v == null || v == m['role'] || !context.mounted) return;
      final user = m['userId'] as String;
      final r = await run(
        context,
        () => switch (v) {
          'remove' => client.delete('jars/$id/members/$user'),
          'owner' => client.post('jars/$id/owner', {'userId': user}),
          _ => client.patch('jars/$id/members/$user', {'role': v}),
        },
        ok: s.done,
      );
      if (r != null && context.mounted) Navigator.pop(context);
    }

    return AlertDialog(
      backgroundColor: T.surf1,
      title: Text(name, style: T.tx(18, FontWeight.w800, T.text)),
      content: SizedBox(
        width: 460,
        child: ListView(
          shrinkWrap: true,
          children: [
            SectionLabel(s.members),
            for (final m in members)
              ListTile(
                dense: true,
                leading: avatar(context, m['username'] as String),
                title: Text(m['username'] as String, style: T.tx(14.5, FontWeight.w700, T.text)),
                subtitle: Text(s.role(m['role'] as String), style: T.tx(12.5, FontWeight.w500, T.textDim)),
                trailing: m['role'] == 'owner'
                    ? Icon(Icons.workspace_premium_rounded, color: context.accent.color)
                    : const Icon(Icons.more_horiz_rounded),
                onTap: () => member(m),
              ),
            ListTile(
              dense: true,
              leading: Icon(Icons.person_add_rounded, color: context.accent.color),
              title: Text(s.addMember, style: T.tx(14.5, FontWeight.w700, context.accent.color)),
              onTap: () async {
                final r = await askFields(context, s.addMember, [(s.username, false, '')]);
                if (r == null || r[0].isEmpty || !context.mounted) return;
                final role = await choose<String>(context, s.changeRole, [
                  ('editor', s.editor, null, Icons.edit_rounded),
                  ('viewer', s.viewer, null, Icons.visibility_rounded),
                ]);
                if (role == null || !context.mounted) return;
                final ok = await run(
                  context,
                  () => client.post('jars/$id/members', {'username': r[0], 'role': role}),
                  ok: s.done,
                );
                if (ok != null && context.mounted) Navigator.pop(context);
              },
            ),
            const SizedBox(height: 8),
            ListTile(
              dense: true,
              leading: Icon(Icons.delete_outline_rounded, color: T.expense),
              title: Text(s.deleteJar, style: T.tx(14.5, FontWeight.w700, T.expense)),
              onTap: () async {
                final confirmName = (jar['name'] as String).isEmpty ? id : jar['name'] as String;
                if (!await confirmByTyping(
                  context,
                  title: s.deleteJar,
                  body: s.deleteJarBody(confirmName),
                  expected: confirmName,
                  prompt: s.typeJarName,
                  hint: s.jarNameHint,
                  show: confirmName,
                )) {
                  return;
                }
                if (!context.mounted) return;
                final ok = await run(context, () => client.delete('jars/$id', {'confirm': confirmName}), ok: s.done);
                if (ok != null && context.mounted) Navigator.pop(context);
              },
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.close))],
    );
  }
}

// ───────────── Invitaciones ─────────────

class InvitesPage extends StatefulWidget {
  final AdminClient client;
  const InvitesPage({super.key, required this.client});

  @override
  State<InvitesPage> createState() => _InvitesPageState();
}

class _InvitesPageState extends State<InvitesPage> {
  Key key = UniqueKey();
  void _refresh() => setState(() => key = UniqueKey());

  Future<void> _create() async {
    final s = context.a;
    final kind = await choose<String>(context, s.newInvite, [
      ('signup', s.inviteSignup, s.inviteSignupSub, Icons.person_add_rounded),
      ('jar', s.inviteJar, s.inviteJarSub, Icons.savings_rounded),
    ]);
    if (kind == null || !mounted) return;
    final jarsData = await run(context, () => widget.client.get('jars'));
    if (jarsData == null || !mounted) return;
    final jars = listOf(jarsData, 'jars').where((j) => j['deleted'] != true).toList();
    String? jar;
    if (kind == 'jar' || jars.isNotEmpty) {
      jar = await choose<String>(context, kind == 'jar' ? s.inviteJar : s.withJar, [
        if (kind == 'signup') ('', s.noJar, null, Icons.block_rounded),
        for (final j in jars)
          (
            j['id'] as String,
            jarTitle(s, j),
            null,
            Icons.savings_rounded,
          ),
      ]);
      if (jar == null || !mounted) return;
    }
    String? role;
    if (jar != null && jar.isNotEmpty) {
      role = await choose<String>(context, s.changeRole, [
        ('editor', s.editor, null, Icons.edit_rounded),
        ('viewer', s.viewer, null, Icons.visibility_rounded),
      ]);
      if (role == null || !mounted) return;
    }
    final r = await run(
      context,
      () =>
          widget.client.post('invites', {'kind': kind, if (jar != null && jar.isNotEmpty) 'jarId': jar, 'role': ?role}),
    );
    if (r == null || !mounted) return;
    await showCode(context, r['code'] as String, r['expiresAt'] as int);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return Scaffold(
      backgroundColor: T.bg,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add_rounded),
        label: Text(s.newInvite),
      ),
      body: Loaded(
        key: key,
        load: () => widget.client.get('invites'),
        builder: (context, d, reload) {
          final list = listOf(d, 'invites');
          if (list.isEmpty) return emptyPage(s.noInvites);
          return pageList([
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final i in list)
                    Row2(
                      leading: iconBox(
                        context,
                        i['kind'] == 'signup' ? Icons.person_add_rounded : Icons.savings_rounded,
                        color: i['state'] == 'active' ? null : T.textFaint,
                      ),
                      title: '${(i['code'] as String).substring(0, 4)}-${(i['code'] as String).substring(4)}',
                      badges: [
                        badge(s.state(i['state'] as String), i['state'] == 'active' ? context.accent.color : T.textDim),
                      ],
                      lines: [
                        [
                          i['kind'] == 'signup' ? s.inviteSignup : s.inviteJar,
                          if (i['jarName'] != null)
                            '${(i['jarName'] as String).isEmpty ? s.noName : i['jarName']} (${s.role(i['role'] as String? ?? 'editor').toLowerCase()})',
                        ].join(' · '),
                        [
                          s.createdBy(i['createdBy'] as String),
                          if (i['usedBy'] != null)
                            s.usedBy(i['usedBy'] as String)
                          else
                            s.expires(s.when(i['expiresAt'] as int)),
                        ].join(' · '),
                      ],
                      trailing: i['state'] == 'active'
                          ? TextButton(
                              onPressed: () async {
                                final ok = await run(
                                  context,
                                  () => widget.client.delete('invites/${i['code']}'),
                                  ok: s.done,
                                );
                                if (ok != null) _refresh();
                              },
                              child: Text(s.cancelInvite, style: TextStyle(color: T.expense)),
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// El código recién creado, grande y para copiar.
Future<void> showCode(BuildContext context, String code, int expiresAt) {
  final s = context.a;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf1,
      title: Text(s.inviteCode, style: T.tx(18, FontWeight.w800, T.text)),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText(
              '${code.substring(0, 4)}-${code.substring(4)}',
              textAlign: TextAlign.center,
              style: T.tx(34, FontWeight.w800, context.accent.color).copyWith(letterSpacing: 3),
            ),
            const SizedBox(height: 12),
            Text(s.inviteCodeSub(s.when(expiresAt)), style: T.tx(13, FontWeight.w500, T.textDim)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: code));
            if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(notice(s.copied, kind: NoticeKind.success));
          },
          child: Text(s.copy),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.done)),
      ],
    ),
  );
}

// ───────────── Copias ─────────────

class BackupsPage extends StatefulWidget {
  final AdminClient client;
  const BackupsPage({super.key, required this.client});

  @override
  State<BackupsPage> createState() => _BackupsPageState();
}

class _BackupsPageState extends State<BackupsPage> {
  Key key = UniqueKey();
  void _refresh() => setState(() => key = UniqueKey());

  Future<void> _upload() async {
    final s = context.a;
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty || !mounted) return;
    final bytes = await files.first.readAsBytes();
    if (!mounted) return;
    final r = await run(context, () => widget.client.upload('backups/upload', bytes), ok: s.uploaded);
    if (r != null) _refresh();
  }

  Future<void> _restore(String name) async {
    final s = context.a;
    if (!await confirm(context, s.restoreQ(name), '${s.restoreBody}\n\n${s.restoreSure}', s.restore, danger: true)) {
      return;
    }
    if (!mounted) return;
    final r = await run(context, () => widget.client.post('backups/$name/restore'), ok: s.restored);
    if (r != null) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return Loaded(
      key: key,
      load: () => widget.client.get('backups'),
      builder: (context, d, reload) {
        final list = listOf(d, 'backups');
        return pageList([
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  final r = await run(context, () => widget.client.post('backups'), ok: s.backupDone);
                  if (r != null) _refresh();
                },
                icon: const Icon(Icons.backup_rounded),
                label: Text(s.backupNow),
              ),
              OutlinedButton.icon(
                onPressed: _upload,
                icon: const Icon(Icons.upload_rounded),
                label: Text(s.uploadBackup),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Row2(
                  leading: iconBox(context, Icons.inventory_2_rounded),
                  title: s.backupKeep,
                  trailing: Text('${d['keep']}', style: T.tx(16, FontWeight.w800, context.accent.light)),
                  onTap: () async {
                    if (await editNumberSetting(
                      context,
                      widget.client,
                      'backup_keep',
                      s.backupKeep,
                      '${d['keep']}',
                      1,
                      365,
                    )) {
                      _refresh();
                    }
                  },
                ),
                Row2(
                  leading: iconBox(context, Icons.schedule_rounded),
                  title: s.backupHour,
                  trailing: Text('${d['hour']}:00', style: T.tx(16, FontWeight.w800, context.accent.light)),
                  onTap: () async {
                    if (await editNumberSetting(
                      context,
                      widget.client,
                      'backup_hour',
                      s.backupHour,
                      '${d['hour']}',
                      0,
                      23,
                    )) {
                      _refresh();
                    }
                  },
                ),
                Row2(
                  leading: iconBox(context, Icons.compress_rounded),
                  title: s.compact,
                  lines: [
                    '${s.database}: ${s.bytes(d['dbBytes'] as int?)}',
                    s.compactSub(s.bytes(d['reclaimableBytes'] as int?)),
                  ],
                  trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
                  onTap: () async {
                    final r = await run(context, () => widget.client.post('compact'));
                    if (r == null || !context.mounted) return;
                    ScaffoldMessenger.of(context)
                        .showSnackBar(notice(s.compacted(s.bytes(r['freedBytes'] as int?)), kind: NoticeKind.success));
                    _refresh();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(s.noBackups)),
            )
          else
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final b in list)
                    Row2(
                      leading: iconBox(
                        context,
                        b['kind'] == 'auto'
                            ? Icons.schedule_rounded
                            : (b['kind'] == 'upload' ? Icons.upload_file_rounded : Icons.history_rounded),
                      ),
                      title: s.when(b['at'] as int),
                      badges: [badge(s.kind(b['kind'] as String), T.textDim)],
                      lines: ['${b['name']} · ${s.bytes(b['size'] as int)}'],
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: s.download,
                            onPressed: () => run(context, () => widget.client.download('backups/${b['name']}')),
                            icon: const Icon(Icons.download_rounded),
                          ),
                          IconButton(
                            tooltip: s.restore,
                            onPressed: () => _restore(b['name'] as String),
                            icon: Icon(Icons.restore_rounded, color: T.expense),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ]);
      },
    );
  }
}

// ───────────── Errores de las apps ─────────────

class ErrorsPage extends StatefulWidget {
  final AdminClient client;
  const ErrorsPage({super.key, required this.client});

  @override
  State<ErrorsPage> createState() => _ErrorsPageState();
}

class _ErrorsPageState extends State<ErrorsPage> {
  Key key = UniqueKey();
  void _refresh() => setState(() => key = UniqueKey());

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return Loaded(
      key: key,
      load: () => widget.client.get('logs'),
      builder: (context, d, reload) {
        final list = listOf(d, 'devices');
        if (list.isEmpty) return emptyPage(s.noErrors);
        return pageList([
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final x in list)
                  Row2(
                    leading: iconBox(
                      context,
                      Icons.smartphone_rounded,
                      color: (x['unseen'] as int) > 0 ? T.expense : T.textDim,
                    ),
                    title: '${x['user']} · ${(x['device'] as String).isEmpty ? x['platform'] : x['device']}',
                    badges: [if ((x['unseen'] as int) > 0) badge(s.unseenErrors(x['unseen'] as int), T.expense)],
                    lines: [
                      'App ${x['app']} · ${s.reports(x['reports'] as int)} · ${s.errorsN(x['errors'] as int)}',
                      s.lastSeen(s.when(x['last'] as int)),
                    ],
                    trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
                    onTap: () async {
                      await showDialog<void>(
                        context: context,
                        builder: (_) => LogsDialog(client: widget.client, device: x),
                      );
                      _refresh();
                    },
                  ),
              ],
            ),
          ),
        ]);
      },
    );
  }
}

class LogsDialog extends StatelessWidget {
  final AdminClient client;
  final Map<String, dynamic> device;
  const LogsDialog({super.key, required this.client, required this.device});

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final id = device['deviceId'] as String;
    return AlertDialog(
      backgroundColor: T.surf1,
      title: Text('${device['user']} · ${device['device']}', style: T.tx(18, FontWeight.w800, T.text)),
      content: SizedBox(
        width: 900,
        height: 560,
        child: Loaded(
          load: () => client.get('logs/$id?limit=20'),
          builder: (context, d, reload) => ListView(
            children: [
              for (final r in listOf(d, 'logs')) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 6),
                  child: Text(
                    '${s.when(r['receivedAt'] as int)} · App ${r['app']} · ${r['platform']} · ${s.errorsN(r['errors'] as int)}',
                    style: T.tx(13, FontWeight.w700, r['seen'] == true ? T.textDim : T.text),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: T.surf2, borderRadius: BorderRadius.circular(12)),
                  child: SelectableText.rich(
                    TextSpan(
                      children: [
                        for (final l in (r['lines'] as List).cast<String>())
                          TextSpan(
                            text: '$l\n',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: l.contains(' ERROR ') ? T.expense : T.textDim,
                              height: 1.35,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final ok = await run(context, () => client.delete('logs/$id'), ok: s.done);
            if (ok != null && context.mounted) Navigator.pop(context);
          },
          child: Text(s.deleteLogs, style: TextStyle(color: T.expense)),
        ),
        TextButton(
          onPressed: () async {
            final ok = await run(context, () => client.post('logs/$id/seen'), ok: s.done);
            if (ok != null && context.mounted) Navigator.pop(context);
          },
          child: Text(s.markSeen),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: Text(s.close)),
      ],
    );
  }
}

// ───────────── Configuración ─────────────

class SettingsPage extends StatefulWidget {
  final AdminClient client;
  const SettingsPage({super.key, required this.client});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Key key = UniqueKey();

  Future<void> _set(String k, String v) async {
    final r = await run(context, () => widget.client.put('settings', {k: v}), ok: context.a.saved);
    if (r != null) setState(() => key = UniqueKey());
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return Loaded(
      key: key,
      load: () => widget.client.get('settings'),
      builder: (context, d, reload) {
        final st = (d['settings'] as Map).cast<String, dynamic>();
        String v(String k) => (st[k] as Map)['value'] as String;
        // Lo de server.env es solo el valor inicial: se avisa, pero se puede cambiar (y entonces manda el panel).
        bool fromEnv(String k) => (st[k] as Map)['fromEnv'] == true;
        Widget sub(String k, String text) =>
            Text(fromEnv(k) ? '$text\n${s.fromEnvNote}' : text, style: T.tx(12.5, FontWeight.w500, T.textDim));
        Widget number(String k, String label, int min, int max) => ListTile(
          title: Text(label, style: T.tx(15, FontWeight.w600, T.text)),
          subtitle: fromEnv(k) ? Text(s.fromEnvNote, style: T.tx(12.5, FontWeight.w500, T.textDim)) : null,
          trailing: Text(
            k == 'backup_hour' ? '${v(k)}:00' : v(k),
            style: T.tx(16, FontWeight.w800, context.accent.light),
          ),
          onTap: () async {
            if (await editNumberSetting(context, widget.client, k, label, v(k), min, max)) {
              setState(() => key = UniqueKey());
            }
          },
        );
        return pageList([
          // La verificación en dos pasos del administrador que está en el panel.
          Panel(padding: const EdgeInsets.symmetric(vertical: 4), child: TwoFactorSettingsTile(client: widget.client)),
          const SizedBox(height: 12),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(s.registration, style: T.tx(15, FontWeight.w600, T.text)),
                  subtitle: sub('registration', s.registrationSub),
                  value: v('registration') == '1',
                  onChanged: (x) => _set('registration', x ? '1' : '0'),
                ),
                if (st.containsKey('update_check'))
                  SwitchListTile(
                    title: Text(s.updateCheck, style: T.tx(15, FontWeight.w600, T.text)),
                    subtitle: sub('update_check', s.updateCheckSub),
                    value: v('update_check') == '1',
                    onChanged: (x) => _set('update_check', x ? '1' : '0'),
                  ),
                ListTile(
                  title: Text(s.logLevel, style: T.tx(15, FontWeight.w600, T.text)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        sub('log', s.logLevelSub),
                        const SizedBox(height: 8),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'off', label: Text('off')),
                            ButtonSegment(value: 'info', label: Text('info')),
                            ButtonSegment(value: 'debug', label: Text('debug')),
                          ],
                          selected: {v('log')},
                          onSelectionChanged: (x) => _set('log', x.first),
                        ),
                      ],
                    ),
                  ),
                ),
                number('backup_keep', s.backupKeep, 1, 365),
                number('backup_hour', s.backupHour, 0, 23),
                number('invite_days', s.inviteDays, 1, 90),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Color del panel: se guarda con la cuenta de este administrador.
          Panel(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.panelAccent, style: T.tx(15, FontWeight.w600, T.text)),
                Text(s.panelAccentSub, style: T.tx(12.5, FontWeight.w500, T.textDim)),
                const SizedBox(height: 12),
                ValueListenableBuilder<String>(
                  valueListenable: adminAccent,
                  builder: (context, current, _) => Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final ac in Accent.all.where((a) => a.key != 'system'))
                        ChoiceChip(
                          avatar: CircleAvatar(backgroundColor: ac.color, radius: 8),
                          label: Text(s.accentName(ac.key)),
                          selected: current == ac.key,
                          onSelected: (_) async {
                            final before = adminAccent.value;
                            adminAccent.value = ac.key;
                            final r = await run(context, () => widget.client.put('me/accent', {'accent': ac.key}));
                            if (r == null) adminAccent.value = before;
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ]);
      },
    );
  }
}

// ───────────── Registro de administración ─────────────

class AuditPage extends StatelessWidget {
  final AdminClient client;
  const AuditPage({super.key, required this.client});

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return Loaded(
      load: () => client.get('audit'),
      builder: (context, d, reload) {
        final list = listOf(d, 'audit');
        if (list.isEmpty) return emptyPage(s.noAudit);
        return pageList([
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final a in list)
                  Row2(
                    leading: avatar(context, a['user'] as String),
                    title: s.action(a['action'] as String),
                    lines: [
                      [
                        a['user'],
                        if ((a['target'] as String).isNotEmpty) a['target'],
                        if ((a['detail'] as String).isNotEmpty) a['detail'],
                      ].join(' · '),
                      s.when(a['at'] as int),
                    ],
                  ),
              ],
            ),
          ),
        ]);
      },
    );
  }
}
