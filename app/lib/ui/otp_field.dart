import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

// El campo del código de la verificación en dos pasos, compartido por la app y el panel (sin nada de la app: el panel
// web también lo usa).

/// Las 6 cifras del código, en dos grupos de 3 mientras se escriben («123 456»).
class OtpDigitsFormatter extends TextInputFormatter {
  const OtpDigitsFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue neu) {
    final d = neu.text.replaceAll(RegExp(r'\D'), '');
    final six = d.length > 6 ? d.substring(0, 6) : d;
    final t = six.length > 3 ? '${six.substring(0, 3)} ${six.substring(3)}' : six;
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

/// Un código de recuperación mientras se escribe: mayúsculas y «ABCDE-FGHJK».
class RecoveryCodeFormatter extends TextInputFormatter {
  const RecoveryCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue neu) {
    final c = neu.text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final ten = c.length > 10 ? c.substring(0, 10) : c;
    final t = ten.length > 5 ? '${ten.substring(0, 5)}-${ten.substring(5)}' : ten;
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

/// El campo del código: teclado numérico y «123 456»; con [recovery], teclado de letras para un código de recuperación.
Widget otpField(TextEditingController ctrl, {required String label, String? error, bool recovery = false, bool autofocus = true,
        ValueChanged<String>? onSubmitted}) =>
    TextField(
      key: ValueKey(recovery),
      controller: ctrl,
      autofocus: autofocus,
      keyboardType: recovery ? TextInputType.text : TextInputType.number,
      autofillHints: recovery ? null : const [AutofillHints.oneTimeCode],
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization: recovery ? TextCapitalization.characters : TextCapitalization.none,
      inputFormatters: [recovery ? const RecoveryCodeFormatter() : const OtpDigitsFormatter()],
      style: T.tx(22, FontWeight.w800, T.text).copyWith(letterSpacing: 2),
      decoration: InputDecoration(labelText: label, errorText: error),
      onSubmitted: onSubmitted,
    );
