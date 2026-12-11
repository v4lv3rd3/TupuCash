import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import 'theme.dart';

// Componentes básicos de la app que no dependen de la base de datos: los usa también el panel de administración
// (Flutter web). `widgets.dart` los vuelve a exportar.

/// Tarjeta de superficie con esquinas grandes.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Gradient? gradient;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 28, this.gradient});

  @override
  Widget build(BuildContext context) => Material(
        // Material (no Container) para que los toques de las filas se vean.
        color: gradient == null ? T.surf1 : Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: gradient == null ? null : BoxDecoration(gradient: gradient),
          child: Padding(padding: padding, child: SizedBox(width: double.infinity, child: child)),
        ),
      );
}

class SectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: T.tx(13, FontWeight.w700, T.textDim))),
          ?trailing,
        ]),
      );
}

/// Botón redondo de icono de la cabecera.
class RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  const RoundIconButton(this.icon, {super.key, required this.tooltip, this.onPressed});

  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(backgroundColor: T.surf1, foregroundColor: T.text, fixedSize: const Size(44, 44)),
      );
}

/// Diálogo con un campo de texto (nombres de cuentas, categorías, huchas).
Future<String?> askText(BuildContext context,
    {required String title,
    String initial = '',
    String? hint,
    String? label,
    String? ok,
    List<TextInputFormatter>? formatters,
    TextCapitalization capitalization = TextCapitalization.sentences,
    TextInputType? keyboard,
    bool obscure = false,
    Iterable<String>? autofill}) {
  final ctrl = TextEditingController(text: initial);
  final s = context.s;
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf2,
      title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        obscureText: obscure,
        autofillHints: autofill,
        textCapitalization: obscure ? TextCapitalization.none : capitalization,
        keyboardType: keyboard,
        // Una contraseña nunca al diccionario del teclado.
        autocorrect: formatters == null && !obscure,
        enableSuggestions: formatters == null && !obscure,
        inputFormatters: formatters,
        decoration: InputDecoration(hintText: hint, labelText: label),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(ok ?? s.save)),
      ],
    ),
  );
}

/// Código de invitación mientras se escribe: en mayúsculas, solo letras y números, y con el guion del medio puesto
/// solo (`82WB-VQE5`). Pegado con espacios o guiones, también queda bien.
class InviteCodeFormatter extends TextInputFormatter {
  static const length = 8;
  static const hint = 'XXXX-XXXX';

  static String format(String raw) {
    final clean = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final c = clean.length > length ? clean.substring(0, length) : clean;
    return c.length > 4 ? '${c.substring(0, 4)}-${c.substring(4)}' : c;
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    // Si se borra justo el guion, se borra también el carácter de antes (si no, el guion volvería a aparecer).
    var raw = newValue.text;
    if (oldValue.text.length == raw.length + 1 && oldValue.text.endsWith('-') && !raw.endsWith('-') && raw.length == 4) {
      raw = raw.substring(0, 3);
    }
    final out = format(raw);
    return TextEditingValue(text: out, selection: TextSelection.collapsed(offset: out.length));
  }
}

/// Pregunta dos veces antes de algo que no se puede deshacer. La segunda, con el botón en rojo.
Future<bool> confirmTwice(BuildContext context,
    {required String title, String? body, required String confirm, required String body2, required String confirm2}) async {
  final s = context.s;
  Future<bool> ask(String title, String? body, String ok, {bool danger = false}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: T.surf2,
          title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
          content: body == null ? null : Text(body, style: T.tx(14, FontWeight.w500, T.textDim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              style: danger ? FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense) : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(ok),
            ),
          ],
        ),
      ) ??
      false;
  if (!await ask(title, body, confirm)) return false;
  if (!context.mounted) return false;
  return ask(s.deleteQ2, body2, confirm2, danger: true);
}

/// Centra [child] con un ancho máximo (en tablet el contenido no se estira de borde a borde).
class MaxWidth extends StatelessWidget {
  final double width;
  final Widget child;
  const MaxWidth({super.key, this.width = 760, required this.child});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: width), child: child),
      );
}

/// Texto que **no parte palabras por la mitad**: si la palabra más larga no cabe en el ancho (pantalla estrecha, letra
/// grande del sistema), reduce la letra lo justo (hasta un 60 %). Para etiquetas cortas bajo iconos («Supermercado»).
class WordSafeText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final int maxLines;
  final TextAlign textAlign;
  const WordSafeText(this.text, {super.key, required this.style, this.maxLines = 2, this.textAlign = TextAlign.center});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final scaler = MediaQuery.textScalerOf(context);
        // El mismo estilo con el que se pinta (el heredado más el propio), para medir igual.
        final full = DefaultTextStyle.of(context).style.merge(style);
        var longest = 0.0;
        for (final w in text.split(RegExp(r'\s+'))) {
          if (w.isEmpty) continue;
          final p = TextPainter(text: TextSpan(text: w, style: full), textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1)
            ..layout();
          if (p.width > longest) longest = p.width;
          p.dispose();
        }
        // Un 4 % de margen: el redondeo al pintar puede necesitar algo más que lo medido.
        final factor = (longest <= c.maxWidth || longest == 0) ? 1.0 : (c.maxWidth * 0.96 / longest).clamp(0.6, 1.0);
        return Text(text,
            textAlign: textAlign,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(fontSize: (style.fontSize ?? 14) * factor));
      });
}

/// Tipo de aviso de abajo: blanco si informa, verde si algo salió bien, amarillo si avisa, rojo si es un error.
enum NoticeKind { info, success, warning, error }

/// Aviso de abajo (SnackBar) con el color de su tipo y un icono, igual en la app y en la web.
SnackBar notice(String text,
    {NoticeKind kind = NoticeKind.info, SnackBarAction? action, Duration duration = const Duration(seconds: 4), bool? persist}) {
  final (Color bg, Color ink, IconData icon) = switch (kind) {
    NoticeKind.info => (const Color(0xFFFFFFFF), const Color(0xFF14171C), Icons.info_outline_rounded),
    NoticeKind.success => (const Color(0xFF5BD6A0), const Color(0xFF06281A), Icons.check_circle_rounded),
    NoticeKind.warning => (const Color(0xFFFFC56B), const Color(0xFF2E1E00), Icons.warning_amber_rounded),
    NoticeKind.error => (const Color(0xFFFF7A6B), const Color(0xFF330A05), Icons.error_outline_rounded),
  };
  return SnackBar(
    backgroundColor: bg,
    duration: duration,
    persist: persist ?? (action == null ? null : false),
    // En el tema claro, el blanco necesita un borde para no fundirse con el fondo.
    shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14), side: kind == NoticeKind.info ? BorderSide(color: T.outline) : BorderSide.none),
    content: Row(children: [
      Icon(icon, color: ink, size: 20),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: T.tx(14, FontWeight.w600, ink))),
    ]),
    action: action == null ? null : SnackBarAction(label: action.label, onPressed: action.onPressed, textColor: ink),
  );
}

/// Atajo: enseñar un aviso en [context].
void showNotice(BuildContext context, String text, {NoticeKind kind = NoticeKind.info, SnackBarAction? action}) =>
    ScaffoldMessenger.of(context).showSnackBar(notice(text, kind: kind, action: action));
