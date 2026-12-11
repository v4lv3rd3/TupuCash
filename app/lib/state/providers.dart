import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/debts.dart';
import '../data/txn_extras.dart';
import '../data/investments.dart';
import '../data/price_source.dart';
import '../data/recurring.dart' show InterestAccrual;
import '../data/repository.dart';
import '../data/updates.dart';
import 'sharing.dart' show jarAccessProvider;

/// Se sobreescribe en `main()` con el repositorio real.
final repositoryProvider = Provider<Repository>((ref) => throw UnimplementedError('repositoryProvider'));

/// Ajustes del usuario en este dispositivo (SPEC §15). Persisten en la tabla `prefs`.
class AppSettings {
  final String accent; // green | blue | violet | pink | amber | coral | white | system
  final String theme; // dark | light | auto
  final String locale; // es | en | auto
  final String jarId;
  final bool todaySummary; // resumen de ingresos/gastos del mes también en Hoy (por defecto, solo en Presupuesto)
  final bool privacy; // modo privado: importes ocultos
  final bool simple; // modo sencillo: solo lo básico
  final bool lock; // bloqueo con PIN / huella

  const AppSettings(
      {required this.accent, required this.theme, required this.locale, required this.jarId, this.todaySummary = false, this.privacy = false, this.simple = false, this.lock = false});

  AppSettings copyWith({String? accent, String? theme, String? locale, String? jarId, bool? todaySummary, bool? privacy, bool? simple, bool? lock}) => AppSettings(
        accent: accent ?? this.accent,
        theme: theme ?? this.theme,
        locale: locale ?? this.locale,
        jarId: jarId ?? this.jarId,
        todaySummary: todaySummary ?? this.todaySummary,
        privacy: privacy ?? this.privacy,
        simple: simple ?? this.simple,
        lock: lock ?? this.lock,
      );
}

/// Orden de `jars.color` (igual que `T.jarAccentKeys`; aquí para no depender de la UI).
const _jarAccentKeys = ['green', 'blue', 'amber', 'violet', 'pink', 'coral', 'white', 'system'];
String jarAccentKeyOf(int i) => _jarAccentKeys[i % _jarAccentKeys.length];
int jarColorIndexOf(String key) => _jarAccentKeys.indexOf(key).clamp(0, _jarAccentKeys.length - 1);

/// Valor inicial leído antes de arrancar la UI (se sobreescribe en `main()`).
final initialSettingsProvider = Provider<AppSettings>((ref) => throw UnimplementedError('initialSettings'));

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.read(initialSettingsProvider);

  Repository get _repo => ref.read(repositoryProvider);

  /// El acento es el color de la hucha en uso: cambiarlo cambia el de la hucha.
  Future<void> setAccent(String v) async {
    state = state.copyWith(accent: v);
    await _repo.setPref('accent', v);
    // En una hucha compartida, el color es solo tuyo (los demás la siguen viendo con el suyo).
    final shared = ref.read(jarAccessProvider)[state.jarId]?.shared ?? false;
    await _repo.setJarColor(state.jarId, jarColorIndexOf(v), shared: shared);
    ref.read(personalJarColorsProvider.notifier).put(state.jarId, jarColorIndexOf(v));
  }

  Future<void> setTheme(String v) async {
    state = state.copyWith(theme: v);
    await _repo.setPref('theme', v);
  }

  Future<void> setLocale(String v) async {
    state = state.copyWith(locale: v);
    await _repo.setPref('locale', v);
  }

  Future<void> setPrivacy(bool v) async {
    Money.hidden = v;
    state = state.copyWith(privacy: v);
    await _repo.setPref('privacy', v ? '1' : '0');
  }

  Future<void> setLock(bool v) async {
    state = state.copyWith(lock: v);
    await _repo.setPref('lock', v ? '1' : '0');
  }

  Future<void> setSimple(bool v) async {
    state = state.copyWith(simple: v);
    await _repo.setPref('simple', v ? '1' : '0');
  }

  Future<void> setTodaySummary(bool v) async {
    state = state.copyWith(todaySummary: v);
    await _repo.setPref('todaySummary', v ? '1' : '0');
  }

  /// Tras recuperar una copia con sus ajustes: se vuelven a leer (tema, idioma, modos…) y se aplican ya.
  Future<void> reloadFromPrefs() async {
    final p = await _repo.readPrefs();
    final jars = await _repo.watchJars().first;
    final jar = jars.where((j) => j.id == p['jar']).firstOrNull ?? jars.where((j) => j.id == state.jarId).firstOrNull ?? jars.firstOrNull;
    final color = jar == null ? null : await _repo.jarColor(jar.id);
    // La hucha guardada ya no existe (p. ej. se quitó al quedarse con lo del servidor): se apunta la que queda abierta.
    if (jar != null && p['jar'] != jar.id) await _repo.setPref('jar', jar.id);
    final privacy = p['privacy'] == '1';
    Money.hidden = privacy;
    state = state.copyWith(
      jarId: jar?.id,
      accent: color == null ? state.accent : jarAccentKeyOf(color),
      theme: p['theme'] ?? state.theme,
      locale: p['locale'] ?? state.locale,
      todaySummary: p['todaySummary'] == '1',
      privacy: privacy,
      simple: p['simple'] == '1',
    );
  }

  /// Cambiar de hucha también cambia el acento de la app al color de esa hucha.
  Future<void> setJar(String v) async {
    final color = await _repo.jarColor(v);
    final accent = color == null ? state.accent : jarAccentKeyOf(color);
    state = state.copyWith(jarId: v, accent: accent);
    await _repo.setPref('jar', v);
    await _repo.setPref('accent', accent);
  }
}

/// Pestaña visible del menú principal (0 Hoy, 1 Saldo…), para lo que tenga que reaccionar al entrar en una.
class ShellTabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void set(int v) => state = v;
}

final shellTabProvider = NotifierProvider<ShellTabNotifier, int>(ShellTabNotifier.new);

/// Primera vez que se abre la app (sin movimientos): enseñar la introducción. Lo decide `main()`.
final showIntroProvider = Provider<bool>((ref) => false);

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

final currentJarIdProvider = Provider<String>((ref) => ref.watch(settingsProvider.select((s) => s.jarId)));

final jarsProvider = StreamProvider<List<Jar>>((ref) => ref.watch(repositoryProvider).watchJars());

final currentJarProvider = Provider<Jar?>((ref) {
  final id = ref.watch(currentJarIdProvider);
  final jars = ref.watch(jarsProvider).value ?? const [];
  for (final j in jars) {
    if (j.id == id) return j;
  }
  return jars.isEmpty ? null : jars.first;
});

final accountsProvider = StreamProvider<List<AccountBalance>>(
    (ref) => ref.watch(repositoryProvider).watchAccounts(ref.watch(currentJarIdProvider)));

final debtsProvider = Provider<Debts>((ref) => Debts(ref.watch(repositoryProvider)));

/// La cuenta predeterminada de la hucha: la elegida en Ajustes o, si no hay, la primera cuenta corriente que se creó
/// (no el efectivo). Se usa cuando nada indica otra (la cuenta de la categoría, la de la deuda, la elegida a mano).
String? pickDefaultAccount(List<Account> accounts, String? chosen) {
  final usable = accounts.where((a) => !Debts.isDebt(a) && !a.hidden).toList();
  if (chosen != null && usable.any((a) => a.id == chosen)) return chosen;
  final current = usable.where((a) => a.group == 'available').toList()
    ..sort((a, b) => a.createdAt != b.createdAt ? a.createdAt.compareTo(b.createdAt) : a.sortOrder.compareTo(b.sortOrder));
  return (current.where((a) => a.icon != 'cash').firstOrNull ?? current.firstOrNull ?? usable.firstOrNull)?.id;
}

/// Clave (por hucha) de la cuenta predeterminada elegida. Viaja entre tus dispositivos, como la última cuenta usada.
String defaultAccountKey(String jarId) => 'defaultAccount:$jarId';

/// La cuenta predeterminada elegida en la hucha en uso (null: ninguna elegida). Se lee una vez por hucha y se
/// actualiza al elegirla.
class ChosenDefaultAccount extends Notifier<String?> {
  int _gen = 0;

  @override
  String? build() {
    final jar = ref.watch(currentJarIdProvider);
    _load(jar, ++_gen);
    return null;
  }

  Future<void> _load(String jar, int gen) async {
    try {
      final v = (await ref.read(repositoryProvider).readPrefs())[defaultAccountKey(jar)];
      if (gen == _gen && ref.mounted) state = v == null || v.isEmpty ? null : v;
    } catch (_) {}
  }

  Future<void> set(String accountId) {
    _gen++; // lo que estuviera cargando ya no vale
    state = accountId;
    return ref.read(repositoryProvider).setPref(defaultAccountKey(ref.read(currentJarIdProvider)), accountId);
  }
}

final chosenDefaultAccountProvider = NotifierProvider<ChosenDefaultAccount, String?>(ChosenDefaultAccount.new);

/// Id de la cuenta predeterminada de la hucha en uso (null si aún no hay cuentas).
final defaultAccountIdProvider = Provider<String?>((ref) => pickDefaultAccount(
    [for (final b in ref.watch(accountsProvider).value ?? const <AccountBalance>[]) b.account],
    ref.watch(chosenDefaultAccountProvider)));


final contactsProvider = StreamProvider<List<Contact>>(
    (ref) => ref.watch(debtsProvider).watchContacts(ref.watch(currentJarIdProvider)));

/// Deudas por persona de la hucha en uso.
final personDebtsProvider = Provider<List<PersonDebt>>((ref) => summarizeDebts(
    ref.watch(contactsProvider).value ?? const [], ref.watch(accountsProvider).value ?? const []));

final payeesProvider = StreamProvider<List<Payee>>((ref) => ref.watch(repositoryProvider).watchPayees(ref.watch(currentJarIdProvider)));

final tagsProvider = StreamProvider<List<Tag>>((ref) => ref.watch(repositoryProvider).watchTags(ref.watch(currentJarIdProvider)));

/// Movimientos pendientes ya vencidos de la hucha (para el contador de la pestaña Hoy).
final overdueCountProvider = StreamProvider<int>((ref) {
  final repo = ref.watch(repositoryProvider);
  final jarId = ref.watch(currentJarIdProvider);
  return repo.db.customSelect(
    "SELECT COUNT(*) AS n FROM transactions WHERE jar_id = ? AND deleted_at IS NULL AND status = 'planned' AND date < ?",
    variables: [Variable.withString(jarId), Variable.withString(dateKey(DateTime.now()))],
    readsFrom: {repo.db.txns},
  ).watchSingle().map((r) => r.read<int>('n'));
});

/// Activos (fondos, cripto) por id: para mostrar las unidades de los movimientos.
final assetsProvider = StreamProvider<Map<String, Asset>>((ref) {
  final db = ref.watch(repositoryProvider).db;
  return db.select(db.assets).watch().map((l) => {for (final a in l) a.id: a});
});

/// Versión nueva disponible (null si no hay o no se ha comprobado).
class UpdateNotifier extends Notifier<AppRelease?> {
  @override
  AppRelease? build() => null;

  /// [force]: «Buscar ahora». Devuelve si se pudo consultar.
  Future<bool> check({bool force = false}) async {
    try {
      final r = await Updates(ref.read(repositoryProvider)).check(force: force);
      state = r.release;
      return r.checked || r.release != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> skip() async {
    final r = state;
    if (r == null) return;
    await Updates(ref.read(repositoryProvider)).skip(r.version);
    state = null;
  }
}

final updateProvider = NotifierProvider<UpdateNotifier, AppRelease?>(UpdateNotifier.new);

final categoriesProvider = StreamProvider<List<Category>>(
    (ref) => ref.watch(repositoryProvider).watchCategories(ref.watch(currentJarIdProvider)));

/// Primer día de un mes como clave `YYYY-MM-01`.
typedef MonthKey = ({int year, int month});

MonthKey monthOf(DateTime d) => (year: d.year, month: d.month);

(String, String) monthRange(MonthKey m) {
  final first = DateTime(m.year, m.month, 1);
  final last = DateTime(m.year, m.month + 1, 0);
  return (dateKey(first), dateKey(last));
}

final monthTxnsProvider = StreamProvider.family<List<TxnView>, MonthKey>((ref, m) {
  final (from, to) = monthRange(m);
  return ref.watch(repositoryProvider).watchTxns(ref.watch(currentJarIdProvider), from, to);
});

final monthTotalsProvider = StreamProvider.family<({int income, int expense}), MonthKey>((ref, m) {
  final (from, to) = monthRange(m);
  return ref.watch(repositoryProvider).watchTotals(ref.watch(currentJarIdProvider), from, to);
});

/// Últimos movimientos (60 días) para Inicio.
final recentTxnsProvider = StreamProvider<List<TxnView>>((ref) {
  final now = DateTime.now();
  return ref.watch(repositoryProvider).watchTxns(
        ref.watch(currentJarIdProvider),
        dateKey(addDays(now, -60)),
        dateKey(addDays(now, 60)),
      );
});

// ───────────────────────── 0.3 ─────────────────────────

final sectionsProvider = StreamProvider<List<Section>>(
    (ref) => ref.watch(repositoryProvider).watchSections(ref.watch(currentJarIdProvider)));

/// Tipos de cambio de la hucha activa (unidades de cada moneda por 1 de la principal).
final ratesProvider = Provider<Map<String, double>>((ref) {
  final jar = ref.watch(currentJarProvider);
  return jar == null ? const {} : ref.watch(repositoryProvider).ratesOf(jar);
});

/// Saldo de una cuenta en la moneda principal de la hucha.
int baseBalance(AccountBalance b, String base, Map<String, double> rates) =>
    Money.convert(b.balanceMinor, b.account.currency, base, rates);

/// Movimientos de un rango de fechas arbitrario (calendario, Hoy).
final rangeTxnsProvider = StreamProvider.family<List<TxnView>, (String, String)>((ref, r) =>
    ref.watch(repositoryProvider).watchTxns(ref.watch(currentJarIdProvider), r.$1, r.$2));

final accountTxnsProvider =
    StreamProvider.family<List<TxnView>, String>((ref, accountId) => ref.watch(repositoryProvider).watchAccountTxns(accountId));

// ───────────────────────── 0.4 ─────────────────────────

final pendingProvider =
    StreamProvider<List<TxnView>>((ref) => ref.watch(repositoryProvider).watchPending(ref.watch(currentJarIdProvider)));

/// Fondos: precios (Yahoo por ISIN, con respaldo manual), unidades y valoración.
final investmentsProvider = Provider<Investments>((ref) => Investments(ref.watch(repositoryProvider), source: CombinedPriceSource()));

final schedulesProvider =
    StreamProvider<List<Schedule>>((ref) => ref.watch(repositoryProvider).watchSchedules(ref.watch(currentJarIdProvider)));

/// El fin de promoción ya apuntado de una cuenta remunerada (la regla con fecha futura).
final nextInterestRuleProvider =
    StreamProvider.family<InterestRule?, String>((ref, accountId) => ref.watch(repositoryProvider).watchNextInterestRule(accountId));

final interestRuleProvider =
    StreamProvider.family<InterestRule?, String>((ref, accountId) => ref.watch(repositoryProvider).watchInterestRule(accountId));

/// Interés acumulado de cada cuenta remunerada de la hucha (se recalcula al cambiar saldos o reglas).
final accrualsProvider = FutureProvider<List<InterestAccrual>>((ref) async {
  ref.watch(accountsProvider);
  ref.watch(jarInterestRulesProvider);
  return ref.watch(repositoryProvider).recurring.accruals(ref.watch(currentJarIdProvider));
});

final jarInterestRulesProvider =
    StreamProvider<List<InterestRule>>((ref) => ref.watch(repositoryProvider).watchInterestRules(ref.watch(currentJarIdProvider)));

/// Si la cuenta cobra sus intereses a través de otra (remuneración compartida).
final poolingRuleProvider = StreamProvider.family<({InterestRule rule, Account recipient})?, String>(
    (ref, accountId) => ref.watch(repositoryProvider).watchPoolingRule(accountId));

final allCategoriesProvider =
    StreamProvider<List<Category>>((ref) => ref.watch(repositoryProvider).watchAllCategories(ref.watch(currentJarIdProvider)));

final categoryUsageProvider =
    StreamProvider<Map<String, int>>((ref) => ref.watch(repositoryProvider).watchCategoryUsage(ref.watch(currentJarIdProvider)));

final budgetProvider =
    StreamProvider<List<BudgetItem>>((ref) => ref.watch(repositoryProvider).watchBudget(ref.watch(currentJarIdProvider)));

/// Tus colores por hucha (`jarColor:<hucha>`): se leen una vez y se actualizan al cambiarlos.
class PersonalJarColors extends Notifier<Map<String, int>> {
  bool _touched = false;

  @override
  Map<String, int> build() {
    ref.read(repositoryProvider).readPrefs().then((p) {
      if (_touched || !ref.mounted) return;
      state = {
        for (final e in p.entries)
          if (e.key.startsWith('jarColor:') && int.tryParse(e.value) != null) e.key.substring(9): int.parse(e.value),
      };
    }).catchError((Object _) {});
    return const {};
  }

  void put(String jarId, int color) {
    _touched = true;
    state = {...state, jarId: color};
  }
}

final personalJarColorsProvider = NotifierProvider<PersonalJarColors, Map<String, int>>(PersonalJarColors.new);
