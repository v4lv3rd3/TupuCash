import 'package:flutter/widgets.dart';

/// Solo existe en el navegador.
class HtmlLockForm {
  HtmlLockForm({required String username, required String userLabel, required String passwordLabel, required String buttonLabel, required LockFormColors colors,
      required void Function(String password) onSubmit});
  static const supported = false;
  Widget build(BuildContext context) => const SizedBox.shrink();
  void setBusy(bool busy) {}
  void clear() {}
  void setUsername(String name) {}
  void selectAll() {}
}

class LockFormColors {
  final String field, text, dim, accent, onAccent;
  const LockFormColors({required this.field, required this.text, required this.dim, required this.accent, required this.onAccent});
}
