import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/providers.dart';
import '../state/sync_provider.dart';
import 'kit.dart';

/// Deslizar hacia abajo para actualizar (Hoy, Saldo): sincroniza con el servidor y, con [prices] (Saldo), descarga antes
/// los precios de fondos, acciones y criptos que se siguen solos (solo en el móvil: en el navegador llegan de los
/// móviles al sincronizar). Sin servidor ni precios que descargar, no hace nada.
/// La lista de dentro debe usar `AlwaysScrollableScrollPhysics` para que el gesto funcione aunque sea corta.
class SyncRefresh extends ConsumerWidget {
  final Widget child;
  final bool prices;
  const SyncRefresh({super.key, required this.child, this.prices = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connected = ref.watch(syncProvider.select((s) => s.connected));
    final withPrices = prices && !kIsWeb;
    if (!connected && !withPrices) return child;
    return RefreshIndicator(
      onRefresh: () async {
        final s = context.s;
        final messenger = ScaffoldMessenger.maybeOf(context);
        // El contenedor, no `ref`: si al sincronizar cambia la hucha, esta pantalla se rehace y `ref` deja de valer.
        final container = ProviderScope.containerOf(context, listen: false);
        // Primero los precios (se fuerzan: lo ha pedido la persona), para que lo nuevo suba en la misma sincronización.
        var failed = 0, tracked = false;
        if (withPrices) {
          final inv = container.read(investmentsProvider);
          tracked = await inv.hasTrackedPrices();
          if (tracked) {
            failed = await inv.refreshAllCounting(force: true);
            await inv.refreshRates(force: true).catchError((Object _) => 0);
          }
        }
        if (!connected) {
          if (!tracked) return;
          messenger
            ?..hideCurrentSnackBar()
            ..showSnackBar(notice(failed > 0 ? s.pricesFailed(failed) : s.pricesDone,
                kind: failed > 0 ? NoticeKind.warning : NoticeKind.success, duration: const Duration(seconds: 3)));
          return;
        }
        final rep = await container.read(syncProvider.notifier).syncNow();
        final err = container.read(syncProvider).error;
        final String text;
        final NoticeKind kind;
        if (err != null) {
          (text, kind) = (s.syncError(err), NoticeKind.error);
        } else if (failed > 0) {
          (text, kind) = (s.pricesFailed(failed), NoticeKind.warning);
        } else if (rep == null) {
          (text, kind) = (s.syncNever, NoticeKind.info);
        } else {
          (text, kind) = (tracked ? s.syncAndPricesDone : s.syncDone, NoticeKind.success);
        }
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(notice(text, kind: kind, duration: const Duration(seconds: 3)));
      },
      child: child,
    );
  }
}
