import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Cambiar entre el cliente web y el panel de administración (SPEC §10.3), en la misma pestaña: dos opciones, la de
/// ahora marcada; la otra lleva a su dirección (la misma con su puerto). Solo es un enlace: si desde donde estás no
/// llegas a ese puerto, el navegador no abre nada.
class AppSwitch extends StatelessWidget {
  final bool inAdmin;
  final String clientLabel, adminLabel;
  final VoidCallback onSwitch;

  /// Solo los iconos, uno encima del otro (abajo de la barra lateral, donde no caben los nombres).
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
              child: SizedBox(width: 44, height: 40, child: Icon(icon, size: 20, color: on ? a.light : T.textDim)),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(border: Border.all(color: T.outline), borderRadius: BorderRadius.circular(15)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        one(false, Icons.account_balance_wallet_rounded, clientLabel),
        const SizedBox(height: 2),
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
