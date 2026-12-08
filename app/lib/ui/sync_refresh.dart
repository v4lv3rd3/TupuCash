import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/sync_provider.dart';
import 'kit.dart';

/// Deslizar hacia abajo para sincronizar (Hoy, Saldo). Solo con un servidor conectado; si no, no hace nada.
/// La lista de dentro debe usar `AlwaysScrollableScrollPhysics` para que el gesto funcione aunque sea corta.
class SyncRefresh extends ConsumerWidget {
  final Widget child;
  const SyncRefresh({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connected = ref.watch(syncProvider.select((s) => s.connected));
    if (!connected) return child;
    return RefreshIndicator(
      onRefresh: () async {
        final s = context.s;
        final messenger = ScaffoldMessenger.maybeOf(context);
        // El contenedor, no `ref`: si al sincronizar cambia la hucha, esta pantalla se rehace y `ref` deja de valer.
        final container = ProviderScope.containerOf(context, listen: false);
        final rep = await container.read(syncProvider.notifier).syncNow();
        final err = container.read(syncProvider).error;
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            notice(
              err != null ? s.syncError(err) : (rep == null ? s.syncNever : s.syncDone),
              kind: err != null ? NoticeKind.error : (rep == null ? NoticeKind.info : NoticeKind.success),
              duration: const Duration(seconds: 3),
            ),
          );
      },
      child: child,
    );
  }
}
