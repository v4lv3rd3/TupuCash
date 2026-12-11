import 'package:drift/drift.dart';

import '../core/perf.dart';

/// Tiempos de la base de datos para «Medir el rendimiento»: por tipo de orden (`db:select`, `db:insert`…, y cuánto
/// dura cada transacción desde que empieza hasta que se guarda) y, las lentas, sueltas con su tabla. Nunca los valores.
/// Sin medir, pasa cada orden tal cual.
class PerfInterceptor extends QueryInterceptor {
  final _began = Expando<Stopwatch>();

  Future<T> _time<T>(String kind, String sql, Future<T> Function() run) async {
    if (!Perf.active) return run();
    final sw = Stopwatch()..start();
    try {
      return await run();
    } finally {
      final ms = sw.elapsedMicroseconds / 1000;
      Perf.time('db:$kind', ms);
      if (ms >= Perf.slowDbMs) Perf.event('db $kind${tableOf(sql)} ${ms.round()} ms');
    }
  }

  /// « tabla» de la orden (la primera que aparece), o nada.
  static String tableOf(String sql) {
    final t = RegExp(r'(?:FROM|INTO|UPDATE|TABLE)\s+"?(\w+)', caseSensitive: false).firstMatch(sql)?.group(1);
    return t == null ? '' : ' $t';
  }

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    final tx = parent.beginTransaction();
    if (Perf.active) _began[tx] = Stopwatch()..start();
    return tx;
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    await inner.send();
    final sw = _began[inner];
    if (sw == null || !Perf.active) return;
    final ms = sw.elapsedMicroseconds / 1000;
    Perf.time('db:transacción', ms);
    if (ms >= Perf.slowDbMs * 4) Perf.event('db transacción ${ms.round()} ms');
  }

  @override
  Future<void> runBatched(QueryExecutor executor, BatchedStatements statements) =>
      _time('lote', statements.statements.isEmpty ? '' : statements.statements.first, () => executor.runBatched(statements));

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) =>
      _time('otra', statement, () => executor.runCustom(statement, args));

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) =>
      _time('insert', statement, () => executor.runInsert(statement, args));

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) =>
      _time('delete', statement, () => executor.runDelete(statement, args));

  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) =>
      _time('update', statement, () => executor.runUpdate(statement, args));

  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor executor, String statement, List<Object?> args) =>
      _time('select', statement, () => executor.runSelect(statement, args));
}
