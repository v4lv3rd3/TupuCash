import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// Colores (CSS) del formulario, los del tema de la app.
class LockFormColors {
  final String field, text, dim, accent, onAccent;
  const LockFormColors({required this.field, required this.text, required this.dim, required this.accent, required this.onAccent});
}

/// Un `<form>` con el usuario (solo lectura) y la contraseña, dentro de la pantalla de Flutter.
class HtmlLockForm {
  static const supported = true;
  String username;
  final String userLabel, passwordLabel, buttonLabel;
  double _scale = 1;
  final LockFormColors colors;
  final void Function(String password) onSubmit;
  web.HTMLInputElement? _pass, _user;
  web.HTMLButtonElement? _button;

  HtmlLockForm({required this.username, required this.userLabel, required this.passwordLabel, required this.buttonLabel, required this.colors, required this.onSubmit});

  /// Con el tamaño de letra de la app (con letra grande, más alto y con letra más grande).
  Widget build(BuildContext context) {
    _scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return SizedBox(
      height: 168 * _scale,
      child: HtmlElementView.fromTagName(tagName: 'form', onElementCreated: (Object el) => _fill(el as web.HTMLFormElement)),
    );
  }

  void _fill(web.HTMLFormElement form) {
    final c = colors;
    String px(double v) => '${(v * _scale).toStringAsFixed(1)}px';
    form
      ..method = 'post'
      ..action = '#'
      ..autocomplete = 'on'
      ..setAttribute('style', 'display:flex;flex-direction:column;gap:${px(12)};margin:0;width:100%;height:100%;box-sizing:border-box;'
          'font-family:PlusJakartaSans,system-ui,sans-serif');
    final field = 'width:100%;box-sizing:border-box;border:0;border-radius:16px;padding:${px(14)} 16px;font-size:${px(16)};'
        'background:${c.field};color:${c.text};outline-color:${c.accent}';
    // El usuario lo necesitan los gestores para saber qué cuenta rellenar; no se puede cambiar (es el de la sesión).
    final user = _user = web.document.createElement('input') as web.HTMLInputElement
      ..type = 'text'
      ..name = 'username'
      ..autocomplete = 'username'
      ..readOnly = true
      ..value = username
      ..setAttribute('aria-label', userLabel)
      ..setAttribute('style', '$field;color:${c.dim};font-size:${px(14)};padding:${px(10)} 16px');
    final pass = _pass = web.document.createElement('input') as web.HTMLInputElement
      ..type = 'password'
      ..name = 'password'
      ..autocomplete = 'current-password'
      ..required = true
      ..placeholder = passwordLabel
      ..setAttribute('aria-label', passwordLabel)
      ..setAttribute('style', field);
    final button = _button = web.document.createElement('button') as web.HTMLButtonElement
      ..type = 'submit'
      ..textContent = buttonLabel
      ..setAttribute('style', 'border:0;border-radius:24px;padding:${px(13)};font-size:${px(15)};font-weight:700;cursor:pointer;'
          'background:${c.accent};color:${c.onAccent}');
    form
      ..append(user)
      ..append(pass)
      ..append(button);
    form.addEventListener(
        'submit',
        (web.Event e) {
          e.preventDefault();
          if (pass.value.isNotEmpty) onSubmit(pass.value);
        }.toJS);
    Future<void>.delayed(const Duration(milliseconds: 200), () => pass.focus());
  }

  void setBusy(bool busy) {
    _pass?.readOnly = busy;
    _button?.disabled = busy;
  }

  void clear() => _pass?.value = '';

  /// El usuario de la sesión (al recargar la página, la sesión llega un poco después que la pantalla de bloqueo).
  void setUsername(String name) {
    if (name.isNotEmpty) username = name;
    final u = _user;
    if (u != null && name.isNotEmpty && u.value != name) u.value = name;
  }

  void selectAll() {
    _pass?.focus();
    _pass?.select();
  }
}
