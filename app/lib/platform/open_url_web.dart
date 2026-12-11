import 'package:web/web.dart' as web;

/// En otra pestaña y sin que la página nueva pueda tocar esta (noopener).
void openInNewTab(String url) => web.window.open(url, '_blank', 'noopener,noreferrer');
