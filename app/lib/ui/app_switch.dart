import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Cambiar entre el cliente web y el panel de administración (SPEC §10.3), en la misma pestaña: dos opciones, la de
/// ahora marcada; la otra lleva a su dirección (la misma con su puerto). Solo es un enlace: si desde donde estás no
/// llegas a ese puerto, el navegador no abre nada.
class AppSwitch extends StatelessWidget {
  final bool inAdmin;
  final String clientLabel, adminLabel;
  final VoidCallback onSwitch;
  const AppSwitch({super.key, required this.inAdmin, required this.clientLabel, required this.adminLabel, required this.onSwitch});

  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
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
