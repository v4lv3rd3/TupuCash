import 'merge.dart';

/// Versión del protocolo de sincronización. El servidor rechaza clientes con una versión que ya no entiende.
const syncProtocolVersion = 2;

/// La más antigua que el servidor sigue atendiendo. La 1 no sabe de huchas cifradas: si la cuenta tiene alguna, se le
/// pide que se actualice (sin perder lo que tenga pendiente).
const minSyncProtocolVersion = 1;

/// Alcance de una fila: una hucha (la ven todos sus miembros) o un usuario (solo sus dispositivos).
abstract final class Scope {
  static String jar(String jarId) => 'j:$jarId';
  static String user(String userId) => 'u:$userId';
  static bool isJar(String s) => s.startsWith('j:');
  static bool isUser(String s) => s.startsWith('u:');
  static String idOf(String s) => s.substring(2);
}

/// Un cambio que viaja entre dispositivo y servidor: la fila entera con sus relojes.
class SyncChange {
  final String scope;
  final String table;
  final String id;
  final SyncRow row;

  /// Orden en el servidor (solo en lo que baja).
  final int? seq;
  const SyncChange({required this.scope, required this.table, required this.id, required this.row, this.seq});

  Map<String, Object?> toJson() => {'scope': scope, 'table': table, 'id': id, ...row.toJson(), if (seq != null) 'seq': seq};
  factory SyncChange.fromJson(Map<String, dynamic> j) => SyncChange(
        scope: j['scope'] as String,
        table: j['table'] as String,
        id: j['id'] as String,
        row: SyncRow.fromJson(j),
        seq: (j['seq'] as num?)?.toInt(),
      );
}

/// Un cambio rechazado al subir y por qué (sin permiso, hucha de otro usuario…).
class SyncRejection {
  final String table, id, reason;
  const SyncRejection(this.table, this.id, this.reason);
  Map<String, Object?> toJson() => {'table': table, 'id': id, 'reason': reason};
  factory SyncRejection.fromJson(Map<String, dynamic> j) => SyncRejection(j['table'] as String, j['id'] as String, j['reason'] as String);
}
