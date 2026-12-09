import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Pantalla ancha (ordenador, tablet grande en horizontal): lista y detalle a la vez, en dos columnas, en vez de abrir
/// el detalle encima.
bool isWideLayout(BuildContext context) => MediaQuery.sizeOf(context).width >= 1200;

/// Ancho de la columna de la lista en pantalla ancha.
const wideListWidth = 520.0;

/// La cuenta abierta en la columna derecha de Saldo (pantalla ancha).
class SelectedAccount extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? id) => state = id;
}

final selectedAccountProvider = NotifierProvider<SelectedAccount, String?>(SelectedAccount.new);

/// Dos columnas: la lista a la izquierda y el detalle (o un aviso de qué elegir) a la derecha.
class TwoPane extends StatelessWidget {
  final Widget list;
  final Widget? detail;
  final IconData emptyIcon;
  final String emptyText;
  const TwoPane({super.key, required this.list, required this.detail, required this.emptyIcon, required this.emptyText});

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: wideListWidth, child: list),
        VerticalDivider(width: 1, thickness: 1, color: T.surf2),
        Expanded(
          child: detail ??
              Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(emptyIcon, size: 40, color: T.textFaint),
                  const SizedBox(height: 10),
                  Text(emptyText, textAlign: TextAlign.center, style: T.tx(14, FontWeight.w600, T.textDim)),
                ]),
              ),
        ),
      ]);
}
