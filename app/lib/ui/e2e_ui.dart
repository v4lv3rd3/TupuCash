import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/db.dart';
import '../l10n/e2e_strings.dart';
import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/providers.dart';
import '../state/sharing.dart';
import '../state/sync_provider.dart';
import '../sync/e2e_keyring.dart';
import '../sync/sync_api.dart';
import 'theme.dart';
import 'widgets.dart';

/// Ajustes → Seguridad: el cifrado de extremo a extremo (con servidor).
class E2eTile extends ConsumerWidget {
  const E2eTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final st = ref.watch(e2eStatusProvider);
    final locked = st.lock == E2eLock.needsPassword || st.lock == E2eLock.needsRecovery;
    final sub = !st.available
        ? s.e2eOldServer
        : switch (st.lock) {
            E2eLock.needsPassword => s.e2eLockedPassword,
            E2eLock.needsRecovery => s.e2eLockedRecovery,
            _ => st.encrypted.isEmpty ? s.e2eOff : s.e2eOn(st.encrypted.length),
          };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18),
      leading: Icon(st.encrypted.isNotEmpty ? Icons.lock_rounded : Icons.lock_open_rounded,
          color: locked ? T.expense : (st.encrypted.isNotEmpty ? context.accent.color : T.textDim)),
      title: Text(s.e2eTitle, style: T.tx(15, FontWeight.w600, T.text)),
      subtitle: Text(sub, style: T.tx(12, FontWeight.w500, locked ? T.expense : T.textDim)),
      trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
      onTap: st.available ? () => Navigator.push(context, appPageRoute(name: 'E2ePage', builder: (_) => const E2ePage())) : null,
    );
  }
}

class E2ePage extends ConsumerStatefulWidget {
  const E2ePage({super.key});

  @override
  ConsumerState<E2ePage> createState() => _E2ePageState();
}

class _E2ePageState extends ConsumerState<E2ePage> {
  bool busy = false;

  /// La hucha de prácticas de las guías (no se sube: no cuenta).
  String? practice;

  @override
  void initState() {
    super.initState();
    ref.read(repositoryProvider).readPrefs().then((p) {
      if (mounted) setState(() => practice = p['practiceJar']);
    });
  }

  Future<void> _run(Future<void> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) _error(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final st = ref.watch(e2eStatusProvider);
    final jars = ref.watch(jarsProvider).value ?? const <Jar>[];
    final access = ref.watch(jarAccessProvider);
    final locked = st.lock == E2eLock.needsPassword || st.lock == E2eLock.needsRecovery;
    // Los compañeros de las huchas compartidas (sin repetir y sin mí).
    final me = ref.watch(syncProvider.select((x) => x.session?.userId));
    final people = <String, JarMember>{
      for (final a in access.values)
        for (final m in a.members)
          if (m.userId != me) m.userId: m,
    }.values.toList();
    return Scaffold(
      appBar: AppBar(title: Text(s.e2eTitle, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Text(s.e2eIntro, style: T.tx(13, FontWeight.w500, T.textDim)),
        if (busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        if (locked) ...[
          const SizedBox(height: 14),
          Panel(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.e2eLockedTitle, style: T.tx(15, FontWeight.w800, T.text)),
              const SizedBox(height: 6),
              Text(st.lock == E2eLock.needsRecovery ? s.e2eLockedRecoveryBody : s.e2eLockedBody, style: T.tx(13, FontWeight.w500, T.textDim)),
              const SizedBox(height: 12),
              if (st.lock == E2eLock.needsPassword)
                FilledButton(onPressed: busy ? null : () => _run(() => unlockE2e(context, ref)), child: Text(s.e2eOpen)),
              if (st.lock == E2eLock.needsRecovery)
                FilledButton(onPressed: busy ? null : () => _run(() => recoverE2e(context, ref)), child: Text(s.e2eUseRecovery)),
            ]),
          ),
        ],
        SectionLabel(s.e2eJars),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            for (final j in jars.where((j) => j.id != practice))
              () {
                final a = access[j.id];
                final on = st.encrypted.contains(j.id);
                final shared = a?.shared ?? false;
                final owner = a == null || a.isOwner;
                final waitingHere = st.waiting[j.id]?.length ?? 0;
                final why = st.tampered.contains(j.id)
                    ? s.e2eTampered
                    : st.locked.contains(j.id) && st.hasAccount
                        ? s.e2eWaitingOwner
                        : shared
                            ? (on ? s.e2eSharedOn(a!.members.length - 1 - waitingHere, waitingHere) : (owner ? s.e2eSharedOff : s.e2eNotOwner))
                            : (!owner ? s.e2eNotOwner : (on ? s.e2eEncrypted : s.e2eNotEncrypted));
                return SwitchListTile(
                  secondary: Icon(on ? Icons.lock_rounded : Icons.lock_open_rounded, color: on ? context.accent.color : T.textDim),
                  title: Text(j.name, style: T.tx(15, FontWeight.w600, T.text)),
                  subtitle: Text(why, style: T.tx(12, FontWeight.w500, T.textDim)),
                  value: on,
                  onChanged: busy || locked || !owner
                      ? null
                      : (v) => _run(() async {
                            if (v) {
                              await encryptJars(context, ref, [j.id]);
                            } else if (await confirmTurnOff(context)) {
                              await ref.read(syncProvider.notifier).setJarEncrypted(j.id, false);
                            }
                          }),
                );
              }(),
          ]),
        ),
        const SizedBox(height: 10),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            SwitchListTile(
              secondary: Icon(Icons.add_moderator_rounded, color: T.textDim),
              title: Text(s.e2eNewJars, style: T.tx(15, FontWeight.w600, T.text)),
              subtitle: Text(s.e2eNewJarsSub, style: T.tx(12, FontWeight.w500, T.textDim)),
              value: st.encryptNew,
              onChanged: busy || !st.hasAccount ? null : (v) => _run(() => ref.read(syncProvider.notifier).setE2eFlags(encryptNew: v)),
            ),
            if (st.hasAccount)
              ListTile(
                leading: Icon(Icons.key_rounded, color: T.textDim),
                title: Text(s.e2eNewRecovery, style: T.tx(15, FontWeight.w600, T.text)),
                subtitle: Text(s.e2eNewRecoverySub, style: T.tx(12, FontWeight.w500, T.textDim)),
                onTap: busy
                    ? null
                    : () => _run(() async {
                          final text = await ref.read(syncProvider.notifier).newRecovery();
                          if (context.mounted) await showE2eRecovery(context, text);
                        }),
              ),
            if (st.hasAccount)
              ListTile(
                leading: Icon(Icons.password_rounded, color: T.textDim),
                title: Text(s.e2eRewrap, style: T.tx(15, FontWeight.w600, T.text)),
                subtitle: Text(s.e2eRewrapSub, style: T.tx(12, FontWeight.w500, T.textDim)),
                onTap: busy ? null : () => _run(() => unlockE2e(context, ref)),
              ),
          ]),
        ),
        if (st.myFingerprint != null) ...[
          SectionLabel(s.e2eMyFingerprint),
          Panel(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SelectableText(st.myFingerprint!, style: T.tx(16, FontWeight.w700, T.text).copyWith(fontFamily: 'monospace', height: 1.4)),
              const SizedBox(height: 6),
              Text(s.e2eMyFingerprintSub, style: T.tx(12, FontWeight.w500, T.textDim)),
            ]),
          ),
        ],
        if (people.isNotEmpty) ...[
          SectionLabel(s.e2ePeople),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              for (final p in people)
                ListTile(
                  leading: Icon(st.keyChanged.contains(p.userId) ? Icons.warning_rounded : Icons.person_rounded,
                      color: st.keyChanged.contains(p.userId) ? T.expense : T.textDim),
                  title: Text(p.name, style: T.tx(15, FontWeight.w600, T.text)),
                  subtitle: Text(
                    st.keyChanged.contains(p.userId)
                        ? s.e2eKeyChanged
                        : (st.fingerprints[p.userId] ?? s.e2eWaitingPerson),
                    style: T.tx(12, FontWeight.w500, st.keyChanged.contains(p.userId) ? T.expense : T.textDim)
                        .copyWith(fontFamily: st.fingerprints.containsKey(p.userId) && !st.keyChanged.contains(p.userId) ? 'monospace' : null),
                  ),
                  trailing: st.keyChanged.contains(p.userId)
                      ? TextButton(
                          onPressed: busy ? null : () => _run(() => ref.read(syncProvider.notifier).acceptE2eKey(p.userId)),
                          child: Text(s.e2eAcceptKey))
                      : null,
                ),
            ]),
          ),
        ],
        const SizedBox(height: 14),
        Text(s.e2eBackupsNote, style: T.tx(12, FontWeight.w500, T.textDim)),
      ]),
    );
  }
}

void _error(BuildContext context, Object e) {
  if (!context.mounted) return;
  final s = context.s;
  ScaffoldMessenger.of(context).showSnackBar(notice(e is SyncError ? s.syncError(e) : '$e', kind: NoticeKind.error));
}

Future<String?> _askPassword(BuildContext context) => askText(context,
    title: context.s.e2eTitle, label: context.s.e2ePasswordAsk, ok: context.s.syncContinue, obscure: true, autofill: const [AutofillHints.password]);

/// Abrir (o volver a guardar) la clave de la cuenta con la contraseña.
Future<bool> unlockE2e(BuildContext context, WidgetRef ref) async {
  final s = context.s;
  final pw = await _askPassword(context);
  if (pw == null || pw.isEmpty || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(notice(s.e2eWorking, duration: const Duration(seconds: 30)));
  try {
    final ok = await ref.read(syncProvider.notifier).unlockWithPassword(pw);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(notice(ok ? s.e2eOpened : s.e2eLockedRecovery, kind: ok ? NoticeKind.success : NoticeKind.warning));
    return ok;
  } on SyncError catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(notice(e.code == 'bad_credentials' ? s.e2eBadPassword : s.syncError(e), kind: NoticeKind.error));
    return false;
  }
}

/// Con la clave de recuperación (y la contraseña de ahora).
Future<void> recoverE2e(BuildContext context, WidgetRef ref) async {
  final s = context.s;
  final rec = await askText(context, title: s.e2eTitle, label: s.e2eRecoveryAsk, ok: s.syncContinue);
  if (rec == null || rec.trim().isEmpty || !context.mounted) return;
  final pw = await _askPassword(context);
  if (pw == null || pw.isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(notice(s.e2eWorking, duration: const Duration(seconds: 30)));
  try {
    final ok = await ref.read(syncProvider.notifier).recover(rec, pw);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(notice(ok ? s.e2eOpened : s.e2eBadRecovery, kind: ok ? NoticeKind.success : NoticeKind.error));
  } on SyncError catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(notice(e.code == 'bad_credentials' ? s.e2eBadPassword : s.syncError(e), kind: NoticeKind.error));
  }
}

/// Cifrar huchas: con la clave de la cuenta abierta (si no, se pide la contraseña) y, la primera vez, enseñando la
/// clave de recuperación.
Future<bool> encryptJars(BuildContext context, WidgetRef ref, List<String> jarIds) async {
  final ctrl = ref.read(syncProvider.notifier);
  if (!ref.read(e2eStatusProvider).hasAccount) {
    if (!await unlockE2e(context, ref) || !context.mounted) return false;
  }
  if (!ref.read(e2eStatusProvider).hasRecovery) {
    final text = await ctrl.newRecovery();
    if (!context.mounted) return false;
    await showE2eRecovery(context, text);
  }
  for (final j in jarIds) {
    await ctrl.setJarEncrypted(j, true);
  }
  return true;
}

Future<bool> confirmTurnOff(BuildContext context) async {
  final s = context.s;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: T.surf2,
          title: Text(s.e2eTurnOffTitle, style: T.tx(18, FontWeight.w800, T.text)),
          content: Text(s.e2eTurnOffBody, style: T.tx(14, FontWeight.w500, T.textDim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.e2eTurnOff),
            ),
          ],
        ),
      ) ??
      false;
}

/// La clave de recuperación, una sola vez: hay que confirmar que se ha guardado.
Future<void> showE2eRecovery(BuildContext context, String text) {
  final s = context.s;
  var saved = false;
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        backgroundColor: T.surf2,
        title: Text(s.e2eRecoveryTitle, style: T.tx(18, FontWeight.w800, T.text)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.e2eRecoveryBody, style: T.tx(13, FontWeight.w500, T.textDim)),
            const SizedBox(height: 12),
            SelectableText(text, style: T.tx(16, FontWeight.w700, T.text).copyWith(fontFamily: 'monospace', height: 1.5)),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(s.e2eCopy),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.of(ctx).showSnackBar(notice(s.e2eCopied, kind: NoticeKind.success));
                },
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: saved,
              onChanged: (v) => set(() => saved = v ?? false),
              title: Text(s.e2eRecoverySaved, style: T.tx(14, FontWeight.w600, T.text)),
            ),
          ]),
        ),
        actions: [FilledButton(onPressed: saved ? () => Navigator.pop(ctx) : null, child: Text(s.syncContinue))],
      ),
    ),
  );
}

/// Una vez por cuenta, con el servidor ya preparado: ofrecer cifrar las huchas personales que hay («Cifrar», marcado,
/// o «Ahora no»). Devuelve false si aún no había nada que ofrecer (se vuelve a mirar tras la siguiente sincronización).
Future<bool> maybeOfferE2e(BuildContext context, WidgetRef ref) async {
  final st = ref.read(e2eStatusProvider);
  if (!st.available || st.asked || st.lock == E2eLock.needsRecovery) return true;
  final repo = ref.read(repositoryProvider);
  final prefs = await repo.readPrefs();
  if (prefs['e2eAsked'] == '1') return true;
  final practice = prefs['practiceJar'];
  final access = ref.read(jarAccessProvider);
  final synced = await ref.read(syncProvider.notifier).syncedJarIds();
  final jars = [
    for (final j in await repo.watchJars().first)
      if (synced.contains(j.id) && j.id != practice && !st.encrypted.contains(j.id) && (access[j.id]?.isOwner ?? true)) j.id,
  ];
  if (jars.isEmpty || !context.mounted) return false;
  final s = context.s;
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf2,
      icon: Icon(Icons.lock_rounded, color: context.accent.color),
      title: Text(s.e2eOfferTitle, style: T.tx(18, FontWeight.w800, T.text)),
      content: Text(s.e2eOfferBody(jars.length), style: T.tx(14, FontWeight.w500, T.textDim)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.e2eNotNow)),
        FilledButton(autofocus: true, onPressed: () => Navigator.pop(ctx, true), child: Text(s.e2eOfferYes)),
      ],
    ),
  );
  if (yes == null || !context.mounted) return true;
  // Que no se vuelva a preguntar (en la cuenta si ya tiene clave; si no, en este dispositivo).
  await repo.setPref('e2eAsked', '1');
  if (!yes) {
    if (ref.read(e2eStatusProvider).hasAccount) await ref.read(syncProvider.notifier).setE2eFlags(asked: true).catchError((Object _) {});
    return true;
  }
  if (!context.mounted) return true;
  try {
    if (await encryptJars(context, ref, jars)) await ref.read(syncProvider.notifier).setE2eFlags(asked: true);
  } catch (e) {
    if (context.mounted) _error(context, e);
  }
  return true;
}

/// Si las huchas cifradas están cerradas en este dispositivo, avisar una vez (por arranque).
Future<void> maybeWarnE2eLocked(BuildContext context, WidgetRef ref) async {
  final st = ref.read(e2eStatusProvider);
  if (st.lock != E2eLock.needsPassword && st.lock != E2eLock.needsRecovery) return;
  final s = context.s;
  final open = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf2,
      icon: Icon(Icons.lock_rounded, color: T.expense),
      title: Text(s.e2eLockedTitle, style: T.tx(18, FontWeight.w800, T.text)),
      content: Text(st.lock == E2eLock.needsRecovery ? s.e2eLockedRecoveryBody : s.e2eLockedBody, style: T.tx(14, FontWeight.w500, T.textDim)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.e2eNotNow)),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(st.lock == E2eLock.needsRecovery ? s.e2eUseRecovery : s.e2eOpen)),
      ],
    ),
  );
  if (open != true || !context.mounted) return;
  st.lock == E2eLock.needsRecovery ? await recoverE2e(context, ref) : await unlockE2e(context, ref);
}
