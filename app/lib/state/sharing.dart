import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sync/sync_db.dart';
import 'providers.dart';
import 'sync_provider.dart';

/// Un miembro de una hucha compartida.
class JarMember {
  final String userId, username, displayName, role;
  const JarMember(this.userId, this.username, this.displayName, this.role);

  String get name => displayName.isNotEmpty ? displayName : username;

  factory JarMember.fromJson(Map<String, dynamic> j) => JarMember(
      j['userId'] as String, j['username'] as String? ?? '', j['displayName'] as String? ?? '', j['role'] as String? ?? 'editor');

  Map<String, Object?> toJson() => {'userId': userId, 'username': username, 'displayName': displayName, 'role': role};
}

/// Tu acceso a una hucha del servidor: tu rol (propietario, editor o lector) y quién más está.
class JarAccess {
  final String role;
  final List<JarMember> members;
  const JarAccess(this.role, this.members);

  bool get canEdit => role != 'viewer';
  bool get isOwner => role == 'owner';
  bool get shared => members.length > 1;

  JarMember? member(String userId) => members.where((m) => m.userId == userId).firstOrNull;
}

/// Acceso a cada hucha según el servidor (se refresca tras cada sincronización y se guarda para usarlo sin red).
class JarAccessNotifier extends Notifier<Map<String, JarAccess>> {
  static const metaKey = 'access';
  bool _touched = false;

  @override
  Map<String, JarAccess> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final raw = await SyncDb(ref.read(repositoryProvider).db).meta(metaKey);
      if (raw != null && !_touched) state = parse(jsonDecode(raw) as List);
    } catch (_) {
      // Sin sincronización instalada no hay nada que leer.
    }
  }

  static Map<String, JarAccess> parse(List jars) => {
        for (final j in jars.cast<Map>())
          j['id'] as String: JarAccess(
            j['role'] as String? ?? 'editor',
            [for (final m in (j['members'] as List? ?? const [])) JarMember.fromJson((m as Map).cast<String, dynamic>())],
          ),
      };

  /// Con lo que dice `/api/me` (`jars`).
  Future<void> update(List jars) async {
    _touched = true;
    state = parse(jars);
    try {
      await SyncDb(ref.read(repositoryProvider).db).setMeta(metaKey, jsonEncode(jars));
    } catch (_) {
      // Sin la sincronización instalada no se guarda (se vuelve a pedir en la próxima).
    }
  }

  void clear() {
    _touched = true;
    state = const {};
  }
}

final jarAccessProvider = NotifierProvider<JarAccessNotifier, Map<String, JarAccess>>(JarAccessNotifier.new);

/// Tu acceso a la hucha en uso (null: solo en este dispositivo o aún sin subir).
final currentJarAccessProvider = Provider<JarAccess?>((ref) => ref.watch(jarAccessProvider)[ref.watch(currentJarIdProvider)]);

/// Si se puede apuntar y editar en la hucha en uso (no en las de solo lectura).
final canEditJarProvider = Provider<bool>((ref) => ref.watch(currentJarAccessProvider)?.canEdit ?? true);

/// Tu usuario en el servidor (null sin conectar).
final myUserIdProvider = Provider<String?>((ref) => ref.watch(syncProvider).session?.userId);

/// «Apuntado por Ana»: el nombre de quien creó algo en una hucha compartida (null si es tuyo, local o desconocido).
String? authorName(JarAccess? access, String? me, String createdBy) {
  if (access == null || !access.shared || createdBy == 'local' || createdBy == me) return null;
  return access.member(createdBy)?.name;
}
