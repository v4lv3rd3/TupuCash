import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/db.dart';
import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/sharing.dart';
import '../state/sync_provider.dart';
import '../sync/sync_api.dart';
import 'theme.dart';
import 'more.dart' show moreRow;
import 'widgets.dart';

/// Ajustes → Esta hucha → Miembros: quién está y con qué rol. El propietario invita (por nombre de usuario o con un
/// código), cambia roles, pasa la propiedad o quita a alguien; los demás pueden salir.
class MembersPage extends ConsumerStatefulWidget {
  final Jar jar;
  const MembersPage({super.key, required this.jar});

  @override
  ConsumerState<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends ConsumerState<MembersPage> {
  List<JarMember>? members;
  String? error;
  bool busy = false;

  String get jarId => widget.jar.id;

  @override
  void initState() {
    super.initState();
    // Tras el primer dibujo: _call usa setState, que no se puede llamar mientras se crea la pantalla.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<SyncApi> _api() async {
    final session = ref.read(syncProvider).session;
    if (session == null) throw const SyncError(0, 'not_connected');
    return (await session.reachableApi()).api;
  }

  /// Llama al servidor y, si falla, enseña el motivo. Devuelve la respuesta o null.
  Future<Map<String, dynamic>?> _call(String method, String path, [Object? body]) async {
    final s = context.s;
    setState(() => busy = true);
    try {
      return await (await _api()).call(method, path, body);
    } on SyncError catch (e) {
      if (mounted) {
        setState(() => error = e.code == 'not_connected' ? s.membersNeedServer : (e.code == 'not_found' ? s.membersNotUploaded : s.syncError(e)));
      }
      return null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _load() async {
    final r = await _call('GET', '/api/jars/$jarId/members');
    if (r == null || !mounted) return;
    setState(() {
      error = null;
      members = [for (final m in (r['members'] as List)) JarMember.fromJson((m as Map).cast<String, dynamic>())];
    });
  }

  /// Tras un cambio: la lista nueva y el acceso de la app al día.
  Future<void> _after(Map<String, dynamic>? r, {String? ok}) async {
    if (r == null || !mounted) return;
    if (r['members'] is List) {
      setState(() => members = [for (final m in (r['members'] as List)) JarMember.fromJson((m as Map).cast<String, dynamic>())]);
    } else {
      await _load();
    }
    await ref.read(syncProvider.notifier).refreshAccess();
    if (ok != null && mounted) ScaffoldMessenger.of(context).showSnackBar(notice(ok, kind: NoticeKind.success));
  }

  Future<String?> _chooseRole(String? current) {
    final s = context.s;
    return showOptionsSheet<String>(context, title: s.chooseRole, options: [
      (label: s.roleName('editor'), sub: s.roleSub('editor'), trailing: null, value: 'editor', selected: current == 'editor'),
      (label: s.roleName('viewer'), sub: s.roleSub('viewer'), trailing: null, value: 'viewer', selected: current == 'viewer'),
    ], icons: const {'editor': Icons.edit_rounded, 'viewer': Icons.visibility_rounded});
  }

  Future<void> _inviteByName() async {
    final s = context.s;
    final name = await askText(context, title: s.inviteByName, hint: s.usernameLabel);
    if (name == null || name.trim().isEmpty || !mounted) return;
    final role = await _chooseRole(null);
    if (role == null) return;
    await _after(await _call('POST', '/api/jars/$jarId/members', {'username': name.trim(), 'role': role}), ok: s.memberAdded(name.trim()));
  }

  Future<void> _inviteByCode() async {
    final s = context.s;
    final role = await _chooseRole(null);
    if (role == null || !mounted) return;
    final r = await _call('POST', '/api/invites', {'kind': 'jar', 'jarId': jarId, 'role': role});
    if (r == null || !mounted) return;
    final code = r['code'] as String;
    final pretty = '${code.substring(0, 4)}-${code.substring(4)}';
    final until = s.shortDate(DateTime.fromMillisecondsSinceEpoch(r['expiresAt'] as int));
    final text = s.inviteCodeText(widget.jar.name, pretty, until);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T.surf2,
        title: Text(s.inviteByCode, style: T.tx(18, FontWeight.w800, T.text)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SelectableText(pretty, textAlign: TextAlign.center, style: T.tx(32, FontWeight.w800, context.accent.color).copyWith(letterSpacing: 3)),
          const SizedBox(height: 12),
          Text(text, style: T.tx(13, FontWeight.w500, T.textDim)),
        ]),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            child: Text(s.copy),
          ),
          FilledButton.icon(
            onPressed: () => SharePlus.instance.share(ShareParams(text: text)),
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: Text(s.shareCode),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.done)),
        ],
      ),
    );
  }

  Future<void> _memberActions(JarMember m) async {
    final s = context.s;
    final r = await showOptionsSheet<String>(context, title: m.name, options: [
      (label: s.roleName('editor'), sub: s.roleSub('editor'), trailing: null, value: 'editor', selected: m.role == 'editor'),
      (label: s.roleName('viewer'), sub: s.roleSub('viewer'), trailing: null, value: 'viewer', selected: m.role == 'viewer'),
      (label: s.makeOwner, sub: null, trailing: null, value: 'owner', selected: false),
      (label: s.removeMember, sub: null, trailing: null, value: 'remove', selected: false),
    ], icons: const {
      'editor': Icons.edit_rounded,
      'viewer': Icons.visibility_rounded,
      'owner': Icons.workspace_premium_rounded,
      'remove': Icons.person_remove_rounded,
    }, danger: const {
      'remove'
    });
    if (r == null || r == m.role || !mounted) return;
    switch (r) {
      case 'owner':
        if (!await _confirm(s.makeOwnerQ(m.name), s.makeOwnerBody, s.makeOwner)) return;
        await _after(await _call('POST', '/api/jars/$jarId/owner', {'userId': m.userId}), ok: s.done);
      case 'remove':
        if (!await _confirm(s.removeMemberQ(m.name), s.removeMemberBody, s.removeMember, danger: true)) return;
        await _after(await _call('DELETE', '/api/jars/$jarId/members/${m.userId}'), ok: s.done);
      default:
        await _after(await _call('PATCH', '/api/jars/$jarId/members/${m.userId}', {'role': r}), ok: s.done);
    }
  }

  Future<bool> _confirm(String title, String body, String ok, {bool danger = false}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: T.surf2,
          title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
          content: Text(body, style: T.tx(14, FontWeight.w500, T.textDim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.s.cancel)),
            FilledButton(
              style: danger ? FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense) : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(ok),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _leave() async {
    final s = context.s;
    if (!await _confirm(s.leaveJarQ(widget.jar.name), s.leaveJarBody, s.leaveJar, danger: true)) return;
    final r = await _call('POST', '/api/jars/$jarId/leave');
    if (r == null || !mounted) return;
    // La siguiente sincronización la quita de este dispositivo (y la app pasa a otra hucha). Con el contenedor: al
    // cambiar de hucha, esta pantalla puede rehacerse.
    final container = ProviderScope.containerOf(context, listen: false);
    if (mounted) Navigator.pop(context);
    await container.read(syncProvider.notifier).syncNow();
    await container.read(syncProvider.notifier).refreshAccess();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final me = ref.watch(myUserIdProvider);
    final list = members;
    final mine = list?.where((m) => m.userId == me).firstOrNull;
    final owner = mine?.role == 'owner';
    return Scaffold(
      appBar: AppBar(
        title: Text('${s.members} · ${widget.jar.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(20, FontWeight.w800, T.text)),
        backgroundColor: T.bg,
        bottom: busy ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        if (error != null)
          Panel(
            child: Row(children: [
              Icon(Icons.info_outline_rounded, color: T.warning),
              const SizedBox(width: 12),
              Expanded(child: Text(error!, style: T.tx(14, FontWeight.w600, T.text))),
            ]),
          ),
        if (list != null) ...[
          SectionLabel(s.membersSub(list.length)),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (final m in list)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: context.accent.container,
                    child: Text(m.name.isEmpty ? '?' : m.name.characters.first.toUpperCase(), style: T.tx(16, FontWeight.w800, context.accent.light)),
                  ),
                  title: Text(m.userId == me ? '${m.name} (${s.you})' : m.name, style: T.tx(15, FontWeight.w700, T.text)),
                  subtitle: Text(s.roleName(m.role), style: T.tx(12.5, FontWeight.w500, T.textDim)),
                  trailing: m.role == 'owner'
                      ? Icon(Icons.workspace_premium_rounded, color: context.accent.color)
                      : (owner ? Icon(Icons.more_horiz_rounded, color: T.textDim) : null),
                  onTap: owner && m.userId != me ? () => _memberActions(m) : null,
                ),
            ]),
          ),
          const SizedBox(height: 16),
          if (owner)
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                moreRow(Icons.person_add_rounded, s.inviteByName, s.inviteByNameSub, busy ? null : _inviteByName),
                moreRow(Icons.confirmation_number_rounded, s.inviteByCode, s.inviteByCodeSub, busy ? null : _inviteByCode),
              ]),
            )
          else if (mine != null)
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: Icon(Icons.logout_rounded, color: T.expense),
                title: Text(s.leaveJar, style: T.tx(15, FontWeight.w700, T.expense)),
                onTap: busy ? null : _leave,
              ),
            ),
          const SizedBox(height: 16),
          for (final r in const ['owner', 'editor', 'viewer'])
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '${s.roleName(r)}: ', style: T.tx(13, FontWeight.w700, T.text)),
                TextSpan(text: s.roleSub(r), style: T.tx(13, FontWeight.w500, T.textDim)),
              ])),
            ),
        ] else if (error == null)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }
}
