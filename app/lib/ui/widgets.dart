import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/providers.dart';
import '../state/sharing.dart';
import 'icons.dart';
import 'perf_scope.dart';
import 'theme.dart';

export 'kit.dart';
import 'kit.dart';
import 'guide.dart';

/// Cuadrado redondeado con la inicial de la hucha.
class JarBadge extends ConsumerWidget {
  final Jar jar;
  final double size;
  const JarBadge(this.jar, {super.key, this.size = 36});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tu color para la hucha (en una compartida, cada uno el suyo) o el de partida.
    final acc = Accent.byKey(T.jarAccentKey(ref.watch(personalJarColorsProvider)[jar.id] ?? jar.color));
    final (bg, ink) = (acc.color, acc.ink);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.33)),
      child: Text(jar.name.isEmpty ? '?' : jar.name.characters.first.toUpperCase(),
          style: T.tx(size * 0.45, FontWeight.w800, ink)),
    );
  }
}

/// Icono sobre fondo tonal del color de la categoría.
class TonalIcon extends StatelessWidget {
  final String icon;
  final Color color;
  final double size;
  final double radius;
  const TonalIcon(this.icon, this.color, {super.key, this.size = 40, this.radius = 14});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(radius)),
        child: Icon(iconFor(icon), color: color, size: size * 0.5, fill: 1),
      );
}

/// Fila de un movimiento en listas.
class TxnTile extends ConsumerWidget {
  final TxnView v;
  final VoidCallback? onTap;
  const TxnTile(this.v, {super.key, this.onTap});

  /// Unidades del movimiento (cripto, fondos) si las tiene: «+0,002 BTC».
  String? _units(WidgetRef ref, String locale) {
    final l = v.lines.where((l) => l.accountId != null && l.quantityMinor != null && l.assetId != null && l.quantityMinor != 0).firstOrNull;
    if (l == null) return null;
    final asset = ref.watch(assetsProvider).value?[l.assetId];
    if (asset == null) return null;
    final unit = unitLabelOf(asset) ?? S(locale).unitsShort;
    final n = l.quantityMinor! / _pow10i(asset.scale);
    var t = n.abs().toStringAsFixed(asset.scale.clamp(0, 8));
    if (t.contains('.')) t = t.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    if (locale != 'en') t = t.replaceAll('.', ',');
    return '${n < 0 ? '−' : '+'}$t $unit';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final t = v.txn;
    final isTransfer = t.kind == 'transfer';
    const investGroups = {'investment', 'crypto'};
    // Dinero que entra en una cuenta de inversión/cripto: es una inversión, no una transferencia cualquiera.
    final isInvest = isTransfer && investGroups.contains(v.toAccount?.group);
    // Ajuste sobre una cuenta de inversión: actualización de su valor.
    final isReval = t.kind == 'adjustment' && {...investGroups, 'asset'}.contains(v.account?.group);
    // Compra o venta dentro de una cartera: efectivo → fondo en la misma cuenta. Para la cuenta suma 0, pero se enseña lo
    // comprado (en neutro, como una transferencia) y qué se compró.
    final tradeLine = t.kind == 'trade' ? v.lines.where((l) => l.assetId != null).firstOrNull : null;
    final isTrade = tradeLine != null;
    final cat = v.category;
    final color = isInvest || isReval || isTrade
        ? context.accent.color
        : isTransfer
            ? T.textDim
            : (cat == null ? T.textDim : T.categoryColor(cat.color));
    final icon = isTrade
        ? 'cart'
        : isInvest
        ? 'chart'
        : isReval
            ? 'trend'
            : isTransfer
                ? 'swap'
                : (t.kind == 'adjustment' ? 'tune' : t.kind == 'opening' ? 'flag' : cat?.icon ?? 'dots');

    final splitN = v.lines.where((l) => l.categoryId != null).length;
    final catName = switch (t.kind) {
      _ when isInvest => s.investment,
      _ when splitN > 1 => s.splitCategories(splitN),
      _ when isReval => s.revaluation,
      'transfer' => s.transfer,
      'adjustment' => s.adjustment,
      'opening' => s.opening,
      _ => cat == null ? '' : (v.parentCategory != null ? '${v.parentCategory!.name} › ${cat.name}' : cat.name),
    };
    final tradeName = isTrade ? (ref.watch(assetsProvider).value?[tradeLine.assetId])?.name : null;
    final tradeTitle = isTrade
        ? [tradeLine.amountMinor < 0 ? s.tradeSell : s.tradeBuy, if (tradeName != null && tradeName.isNotEmpty) tradeName].join(' · ')
        : null;
    final title = t.note.isNotEmpty
        ? t.note
        : tradeTitle ?? (isTransfer || isReval || splitN > 1 ? catName : (cat?.name ?? catName));
    final sub = isTrade
        ? [if (t.note.isNotEmpty) tradeTitle!, v.account?.name ?? '', s.tradeInside].where((x) => x.isNotEmpty).join(' · ')
        : isTransfer
        ? '${t.note.isNotEmpty ? '$catName · ' : ''}${v.account?.name ?? ''} → ${v.toAccount?.name ?? ''}'
        : [if (t.note.isNotEmpty || v.parentCategory != null) catName, v.account?.name ?? ''].where((x) => x.isNotEmpty).join(' · ');

    // En una hucha compartida, quién lo apuntó (si no fuiste tú).
    final by = authorName(ref.watch(currentJarAccessProvider), ref.watch(myUserIdProvider), t.createdBy);
    // La hora, si la tiene, delante.
    final timed = t.time == null ? sub : [t.time!, if (sub.isNotEmpty) sub].join(' · ');
    final subLine = by == null ? timed : [s.byAuthor(by), if (timed.isNotEmpty) timed].join(' · ');

    final amount = isTrade ? tradeLine.amountMinor.abs() : v.displayMinor;
    final amountColor = isTransfer || isTrade ? T.textDim : (amount > 0 ? T.income : T.text);
    // Una compra aún sin participaciones (el fondo publica el precio de su día más tarde).
    final units = _units(ref, locale) ?? (isTrade && tradeLine.quantityMinor == null ? s.awaitingPrice : null);
    final today = dateKey(DateTime.now());
    final planned = t.status == 'planned';
    final overdue = planned && t.date.compareTo(today) < 0;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          TonalIcon(icon, color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text)),
              const SizedBox(height: 2),
              Text(subLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              isTransfer || isTrade ? Money.format(amount, v.currency, locale: locale) : Money.format(amount, v.currency, locale: locale, signed: true),
              style: T.tx(15, FontWeight.w800, amountColor),
            ),
            if (units case final u?) Text(u, style: T.tx(12, FontWeight.w600, T.textDim)),
            if (planned) ...[
              const SizedBox(height: 3),
              _Badge(overdue ? s.overdue : s.planned, overdue ? T.expense : T.warning),
            ] else if (v.account?.reconcileEnabled == true && v.lines.any((l) => l.accountId == v.account!.id && l.cleared))
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Icons.verified_rounded, size: 14, color: context.accent.color, semanticLabel: s.reconciled),
              ),
          ]),
        ]),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  const _Badge(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: color.withValues(alpha: 0.35)),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(text, style: T.tx(11, FontWeight.w700, color)),
      );
}

/// Hoja inferior con una lista de opciones: cada una en su recuadro; la elegida, en el color de la app y con marca.
/// [icons]: icono de cada opción (opcional). [danger]: opciones que borran o no se pueden deshacer, en rojo.
Future<V?> showOptionsSheet<V>(BuildContext context,
    {required String title,
    required List<({String label, String? sub, String? trailing, V value, bool selected})> options,
    String? guideId,
    Map<V, IconData> icons = const {},
    Set<V> danger = const {}}) {
  final a = context.accent;
  return showModalBottomSheet<V>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 10), child: Text(title, style: T.tx(18, FontWeight.w800, T.text))),
            Flexible(
              child: GuideTarget(guideId ?? 'sheet.options', child: ListView(shrinkWrap: true, children: [
                for (final o in options)
                  Builder(builder: (_) {
                    final bad = danger.contains(o.value);
                    final icon = icons[o.value];
                    final fg = bad ? T.expense : (o.selected ? a.light : T.text);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Material(
                        color: o.selected ? a.container : (bad ? T.expense.withValues(alpha: 0.10) : T.surf2),
                        borderRadius: BorderRadius.circular(18),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => Navigator.pop(ctx, o.value),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 56),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: o.selected ? a.color.withValues(alpha: 0.6) : Colors.transparent, width: 1.5),
                            ),
                            child: Row(children: [
                              if (icon != null) ...[
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: bad ? T.expense.withValues(alpha: 0.16) : (o.selected ? a.color.withValues(alpha: 0.2) : T.surf3),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(icon, size: 20, color: bad ? T.expense : (o.selected ? a.light : T.textDim)),
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                  Text(o.label, style: T.tx(15, FontWeight.w700, fg)),
                                  if (o.sub != null) Text(o.sub!, style: T.tx(12, FontWeight.w500, T.textDim)),
                                ]),
                              ),
                              if (o.trailing != null) Text(o.trailing!, style: T.tx(14, FontWeight.w600, T.textDim)),
                              if (o.selected) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.check_rounded, size: 18, color: a.light)),
                            ]),
                          ),
                        ),
                      ),
                    );
                  }),
              ])),
            ),
          ]),
        ),
      ),
    ),
  );
}

/// Ingresos · Gastos · Balance de un periodo (en Presupuesto y, si se activa, en Hoy).
class SummaryPanel extends StatelessWidget {
  final int income;
  final int expense;
  final String currency;
  const SummaryPanel({super.key, required this.income, required this.expense, required this.currency});

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    Widget stat(String label, int v, Color color) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: T.tx(11, FontWeight.w500, T.textDim)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(Money.formatShort(v, currency, locale: locale), style: T.tx(16, FontWeight.w800, color))),
          ]),
        );
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Row(children: [
        stat(s.income, income, T.income),
        stat(s.expenses, expense, T.expense),
        stat(s.balance, income - expense, T.text),
      ]),
    );
  }
}

/// Tamaños de pantalla (Material): móvil < 600 ≤ tablet vertical < 840 ≤ tablet horizontal / escritorio.
abstract final class Breakpoints {
  static const double medium = 600;
  static const double expanded = 840;

  static bool isExpanded(BuildContext context) => MediaQuery.sizeOf(context).width >= expanded;
}

/// Ruta de página de la app: en pantallas anchas la página (con su barra) queda centrada con un ancho máximo
/// y el resto del fondo, del color de la app. [name]: para «Medir el rendimiento» (en el navegador los nombres de las
/// clases salen acortados; sin él, el de la clase de la página).
MaterialPageRoute<R> appPageRoute<R>({required WidgetBuilder builder, bool fullscreenDialog = false, double maxWidth = 760, String? name}) =>
    MaterialPageRoute<R>(
      fullscreenDialog: fullscreenDialog,
      builder: (c) {
        final page = builder(c);
        return PerfScope(
          name: name ?? '${page.runtimeType}',
          child: ColoredBox(color: T.bg, child: MaxWidth(width: maxWidth, child: page)),
        );
      },
    );

/// Fila de colores de acento (Ajustes y color de cada hucha).
class AccentSwatches extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onSelect;
  const AccentSwatches({super.key, required this.selected, required this.onSelect});

  static const _size = 38.0, _minGap = 6.0;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    Widget dot(Accent acc) => Semantics(
          label: s.accentName(acc.key),
          selected: acc.key == selected,
          button: true,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => onSelect(acc.key),
            child: Container(
              width: _size,
              height: _size,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: acc.key == selected ? acc.color : Colors.transparent, width: 2),
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: acc.key == 'system' ? null : acc.color,
                  gradient: acc.key == 'system'
                      ? const SweepGradient(colors: [Color(0xFF8FD3C5), Color(0xFFB79CFF), Color(0xFFFFC56B), Color(0xFF8FD3C5)])
                      : null,
                ),
              ),
            ),
          ),
        );
    // En una fila si caben; si no (móvil estrecho, letra grande, dentro de un diálogo), en dos filas iguales.
    return LayoutBuilder(builder: (context, c) {
      final all = Accent.all;
      if (c.maxWidth >= all.length * _size + (all.length - 1) * _minGap) {
        return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final a in all) dot(a)]);
      }
      final half = (all.length / 2).ceil();
      final w = (half * _size + (half - 1) * 24).clamp(0.0, c.maxWidth);
      Widget row(Iterable<Accent> list) => SizedBox(
            width: w,
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final a in list) dot(a),
              for (var i = list.length; i < half; i++) const SizedBox(width: _size),
            ]),
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        row(all.take(half)),
        const SizedBox(height: 10),
        row(all.skip(half)),
      ]);
    });
  }
}

/// Elegir el color de una hucha (es su acento). Devuelve la clave o null si se cancela.
Future<String?> pickJarColor(BuildContext context, {required String title, required String initial}) {
  var sel = initial;
  final s = context.s;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        backgroundColor: T.surf2,
        title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
        // Todo el ancho que deje el diálogo (los colores se reparten en dos filas si no caben en una).
        // Como mucho 360 de ancho (tablet); en un móvil, lo que deje el diálogo.
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: SizedBox(
            width: double.maxFinite,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              AccentSwatches(selected: sel, onSelect: (v) => set(() => sel = v)),
              const SizedBox(height: 12),
              Text(s.jarColorHint, style: T.tx(12, FontWeight.w500, T.textDim)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, sel), child: Text(s.save)),
        ],
      ),
    ),
  );
}

/// Ojo para ocultar o mostrar los importes (modo privado).
class PrivacyButton extends ConsumerWidget {
  const PrivacyButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final on = ref.watch(settingsProvider.select((x) => x.privacy));
    return IconButton(
      tooltip: on ? s.showAmounts : s.hideAmounts,
      onPressed: () => ref.read(settingsProvider.notifier).setPrivacy(!on),
      icon: Icon(on ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 24),
    );
  }
}

int _pow10i(int n) {
  var v = 1;
  for (var i = 0; i < n; i++) {
    v *= 10;
  }
  return v;
}

/// Nombre corto de la unidad de un activo: «BTC» de «Bitcoin (BTC)», el símbolo si es corto o null.
String? unitLabelOf(Asset a) {
  final m = RegExp(r'\(([A-Z0-9]{2,6})\)\s*$').firstMatch(a.name);
  if (m != null) return m.group(1);
  final sym = a.symbol.startsWith('cg:') ? '' : a.symbol.split(RegExp(r'[.\-=]')).first;
  return sym.isNotEmpty && sym.length <= 6 ? sym.toUpperCase() : null;
}


/// Una parte de una pantalla a la que se puede llevar desde un buscador: si [id] es [focus], al abrir se desplaza
/// hasta ella y se resalta un momento con un borde del color de la app.
class Spotlight extends StatefulWidget {
  final String id;
  final String? focus;
  final Widget child;
  const Spotlight({super.key, required this.id, required this.focus, required this.child});
  @override
  State<Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends State<Spotlight> {
  bool lit = false;

  @override
  void initState() {
    super.initState();
    if (widget.id != widget.focus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 350), alignment: 0.15);
      if (!mounted) return;
      setState(() => lit = true);
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      if (mounted) setState(() => lit = false);
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: lit ? context.accent.color : Colors.transparent, width: 2.5),
        ),
        child: widget.child,
      );
}
