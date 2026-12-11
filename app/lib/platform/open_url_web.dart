import 'package:web/web.dart' as web;

/// Ir a otra dirección en esta misma pestaña.
void goTo(String url) => web.window.location.assign(url);
