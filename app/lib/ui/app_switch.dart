import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../platform/open_url.dart';
import 'admin_in_app.dart';
import 'theme.dart';

/// Cambiar entre el cliente web y el panel de administración (SPEC §10.3), en la misma pestaña: dos opciones, la de
/// ahora marcada; la otra lleva a su dirección (la misma con su puerto). Solo es un enlace: si desde donde estás no
/// llegas a ese puerto, el navegador no abre nada.
class AppSwitch extends StatelessWidget {
  final bool inAdmin;
  final String clientLabel, adminLabel;
  final VoidCallback onSwitch;

  /// Solo los iconos, uno al lado del otro como el grande (abajo de la barra lateral, donde no caben los nombres).
  final bool compact;
  const AppSwitch({super.key, required this.inAdmin, required this.clientLabel, required this.adminLabel, required this.onSwitch, this.compact = false});

  @override
  Widget build(BuildContext context) => compact ? _compact(context) : _full();

  Widget _compact(BuildContext context) {
    final a = context.accent;
    Widget one(bool admin, IconData icon, String label) {
      final on = admin == inAdmin;
      return Tooltip(
        message: label,
        child: Material(
          color: on ? a.container : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: on ? null : onSwitch,
            child: Semantics(
              button: true,
              selected: on,
              label: label,
              child: SizedBox(width: 38, height: 36, child: Icon(icon, size: 19, color: on ? a.light : T.textDim)),
            ),
          ),
        ),
      );
    }

    // Con el mismo borde redondeado que el grande, y cada mitad como uno de sus segmentos.
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(border: Border.all(color: T.outline), borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        one(false, Icons.account_balance_wallet_rounded, clientLabel),
        one(true, Icons.admin_panel_settings_rounded, adminLabel),
      ]),
    );
  }

  Widget _full() => SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, icon: const Icon(Icons.account_balance_wallet_rounded, size: 18), label: Text(clientLabel)),
          ButtonSegment(value: true, icon: const Icon(Icons.admin_panel_settings_rounded, size: 18), label: Text(adminLabel)),
        ],
        selected: {inAdmin},
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(textStyle: T.tx(13, FontWeight.w700)),
        onSelectionChanged: (v) {
          if (v.first != inAdmin) onSwitch();
        },
      );
}

/// Pasar al panel: en el navegador, a su dirección en la misma pestaña; en la app, dentro de la propia app.
/// La app solo habla https: un panel sin cifrar (servidor detrás de un proxy en casa, con `--tls off`) se abre en el
/// navegador, no dentro de la app.
void openAdminPanel(BuildContext context, String url) =>
    kIsWeb || Uri.tryParse(url)?.scheme != 'https' ? goTo(url) : AdminInAppPage.open(context, url);
