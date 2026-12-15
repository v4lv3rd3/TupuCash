import 'package:drift/drift.dart';

import '../platform/web_entry.dart';
import 'perf_interceptor.dart';
import 'seed.dart';

part 'db.g.dart';

/// Columnas comunes de toda tabla sincronizable (ver DATA_MODEL.md §1).
mixin SyncColumns on Table {
  TextColumn get id => text()();
  IntColumn get createdAt => integer()();
  TextColumn get createdBy => text().withDefault(const Constant('local'))();
  IntColumn get updatedAt => integer()();
  TextColumn get updatedBy => text().withDefault(const Constant('local'))();
  IntColumn get deletedAt => integer().nullable()();

  /// Reloj lógico híbrido por campo, para LWW por campo en la sincronización (fase 2).
  TextColumn get clock => text().withDefault(const Constant('{}'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Una hucha: conjunto independiente y compartible de cuentas, categorías y movimientos.
class Jars extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get baseCurrency => text().withDefault(const Constant('EUR'))();

  /// Índice de color del distintivo de la hucha.
  IntColumn get color => integer().withDefault(const Constant(0))();

  /// JSON: `investment_as_expense`, `week_start`, `month_start_day`…
  TextColumn get settings => text().withDefault(const Constant('{}'))();
}

class Accounts extends Table with SyncColumns {
  TextColumn get jarId => text()();

  /// `available` | `investment` | `crypto` | `asset` | `credit_card` | `liability`
  TextColumn get group => text().withDefault(const Constant('available'))();

  /// Sección de Saldo elegida por el usuario. Null = la sección por defecto de su tipo.
  TextColumn get sectionId => text().nullable()();

  /// `normal` | `investment` | `receivable` | `payable`
  TextColumn get subtype => text().withDefault(const Constant('normal'))();
  TextColumn get name => text()();
  TextColumn get icon => text().withDefault(const Constant('bank'))();
  IntColumn get color => integer().withDefault(const Constant(0))();
  TextColumn get currency => text().withDefault(const Constant('EUR'))();
  TextColumn get description => text().withDefault(const Constant(''))();
  IntColumn get creditLimitMinor => integer().withDefault(const Constant(0))();
  BoolColumn get reconcileEnabled => boolean().withDefault(const Constant(false))();
  BoolColumn get defaultCleared => boolean().withDefault(const Constant(false))();
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Fondo único: la cuenta se valora como participaciones × precio de este activo.
  TextColumn get assetId => text().nullable()();

  /// Desde esta fecha (incluida) las unidades ya están contadas; las aportaciones posteriores suman unidades.
  TextColumn get unitsSince => text().nullable()();

  /// Días entre que llega el dinero y se compra (p. ej. el bróker invierte unos días después).
  /// Mientras tanto, ese dinero cuenta como «pendiente de invertir».
  IntColumn get investDelayDays => integer().withDefault(const Constant(0))();

  /// Fondo suelto: su cuenta asociada (la de efectivo del bróker, p. ej. MyInvestor). De ahí sale el dinero de
  /// «Invertir ahora» y es la cuenta intermedia por defecto de las aportaciones. Opcional.
  TextColumn get cashAccountId => text().nullable()();

  /// Deudas (`subtype` receivable/payable): la persona (tabla `contacts`) y la fecha límite opcional.
  TextColumn get counterpartyId => text().nullable()();
  TextColumn get dueDate => text().nullable()();
}

/// Beneficiarios o comercios (SPEC §3): «Mercadona», «Netflix»… Opcionales en cada movimiento.
class Payees extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get name => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

/// Etiquetas (sustituyen a las «clases» de Money Pro): personal, trabajo, viaje…; varias por movimiento.
class Tags extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get name => text()();
  IntColumn get color => integer().withDefault(const Constant(0))();
}

class TxnTags extends Table with SyncColumns {
  @override
  String get tableName => 'transaction_tags';
  TextColumn get jarId => text()();
  TextColumn get transactionId => text()();
  TextColumn get tagId => text()();
}

/// Adjuntos (foto del ticket o la factura). El fichero vive en la carpeta de la app; aquí sus datos.
class Attachments extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get transactionId => text()();
  TextColumn get filename => text()();
  TextColumn get mime => text().withDefault(const Constant('image/jpeg'))();
  IntColumn get size => integer().withDefault(const Constant(0))();
  TextColumn get sha256 => text().withDefault(const Constant(''))();
}

/// Posición de una cuenta de inversión con varios activos: el activo y desde cuándo se cuentan sus unidades.
class Positions extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get accountId => text()();
  TextColumn get assetId => text()();
  TextColumn get unitsSince => text()();

  /// Parte (en %) de cada aportación que se invierte en esta posición; 0 = no se compra sola.
  IntColumn get allocationPct => integer().withDefault(const Constant(0))();
}

/// Préstamo con interés (hipoteca, préstamo personal) sobre una cuenta de pasivo: cuota fija (sistema francés).
class Loans extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get accountId => text()(); // pasivo
  TextColumn get payFromAccountId => text()(); // de dónde sale la cuota
  IntColumn get principalMinor => integer()();
  TextColumn get rate => text()(); // TIN anual en %
  IntColumn get months => integer()();
  TextColumn get startDate => text()(); // primera cuota (a partir de aquí)
  TextColumn get interestCategoryId => text().nullable()();

  /// true: cada cuota se apunta sola el día que toca; false: queda pendiente hasta confirmarla.
  BoolColumn get autoPost => boolean().withDefault(const Constant(true))();
}

/// Personas con las que hay deudas (SPEC §12): «Juan» puede tener una cuenta por cobrar y otra por pagar.
class Contacts extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get name => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

/// Fondo, ETF, acción o cripto que se sigue por precio (SPEC §11.1).
class Assets extends Table with SyncColumns {
  TextColumn get jarId => text()();

  /// `fund` | `etf` | `stock` | `crypto` | `other`
  TextColumn get kind => text().withDefault(const Constant('fund'))();
  TextColumn get name => text()();

  /// ISIN o símbolo tal como lo escribió el usuario.
  TextColumn get isin => text().withDefault(const Constant(''))();

  /// Símbolo resuelto en la fuente de precios (p. ej. `0P0001CLDM.F`). Vacío = solo precio manual.
  TextColumn get symbol => text().withDefault(const Constant(''))();
  TextColumn get currency => text().withDefault(const Constant('EUR'))();

  /// Decimales de las unidades (participaciones).
  IntColumn get scale => integer().withDefault(const Constant(6))();
  BoolColumn get autoPrice => boolean().withDefault(const Constant(true))();
  IntColumn get lastFetch => integer().nullable()();

  /// Fracción mínima que se puede comprar (decimal en texto: «1», «0.01», «0.0001»). Al invertir una aportación solo se
  /// compran fracciones enteras; lo que sobra se queda como efectivo en la cuenta. null = cualquier cantidad.
  TextColumn get minFraction => text().nullable()();
}

/// Precio de cierre (o valor liquidativo) de un activo en una fecha. Id determinista: activo + fecha.
class Prices extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get assetId => text()();
  TextColumn get date => text()();

  /// Decimal en texto (sin pérdidas).
  TextColumn get price => text()();
  BoolColumn get manual => boolean().withDefault(const Constant(false))();
}

class Categories extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get parentId => text().nullable()();

  /// `expense` | `income` | `system`
  TextColumn get kind => text()();
  TextColumn get name => text()();
  TextColumn get icon => text().withDefault(const Constant('dots'))();
  IntColumn get color => integer().withDefault(const Constant(0))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Cuenta que se propone al apuntar con esta categoría (si es null, la de su categoría padre o la última usada).
  TextColumn get defaultAccountId => text().nullable()();
  IntColumn get archivedAt => integer().nullable()();

  /// Categorías de sistema: `opening` (saldo inicial), `adjustment` (ajuste de saldo).
  TextColumn get systemKey => text().nullable()();
}

/// Cabecera de una transacción. Las líneas siempre cuadran: Σ base_minor = 0.
@DataClassName('Txn')
class Txns extends Table with SyncColumns {
  @override
  String get tableName => 'transactions';

  TextColumn get jarId => text()();

  /// Fecha contable local `YYYY-MM-DD`.
  TextColumn get date => text()();

  /// Hora local `HH:MM`, opcional (null = sin hora). La de un programado sale de su hora.
  TextColumn get time => text().nullable()();

  /// `planned` | `paid`. «Vencida» se calcula.
  TextColumn get status => text().withDefault(const Constant('paid'))();

  /// Pista para la UI: `expense` | `income` | `transfer` | `adjustment` | `opening` | `revaluation` (valor de
  /// un fondo por precio; no se lista) …
  TextColumn get kind => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get reference => text().withDefault(const Constant(''))();
  TextColumn get payeeId => text().nullable()();
  TextColumn get scheduleId => text().nullable()();
  TextColumn get occurrenceDate => text().nullable()();
  BoolColumn get pendingConfirmation => boolean().withDefault(const Constant(false))();
  TextColumn get importSource => text().nullable()();
  TextColumn get importRef => text().nullable()();
}

@DataClassName('TxnLine')
class TxnLines extends Table with SyncColumns {
  @override
  String get tableName => 'transaction_lines';

  TextColumn get jarId => text()();
  TextColumn get transactionId => text()();

  /// Exactamente uno de los dos: cuenta o categoría.
  TextColumn get accountId => text().nullable()();
  TextColumn get categoryId => text().nullable()();

  /// En la moneda de la cuenta (o de la hucha si es línea de categoría). Con signo.
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withDefault(const Constant('EUR'))();

  /// Contravalor en la moneda de la hucha, fijado al guardar.
  IntColumn get baseMinor => integer()();
  TextColumn get fxRate => text().withDefault(const Constant('1'))();
  TextColumn get assetId => text().nullable()();
  IntColumn get quantityMinor => integer().nullable()();
  BoolColumn get cleared => boolean().withDefault(const Constant(false))();
  TextColumn get memo => text().withDefault(const Constant(''))();
  IntColumn get sort => integer().withDefault(const Constant(0))();
}

/// Secciones de la pantalla Saldo (personalizables). [groupKey] marca la sección por defecto de un tipo.
class Sections extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get name => text()();
  TextColumn get groupKey => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Movimiento programado / recurrente. Sus ocurrencias se generan como transacciones `planned`
/// con ID determinista (schedule + fecha), así nunca se duplican.
class Schedules extends Table with SyncColumns {
  TextColumn get jarId => text()();

  /// `expense` | `income` | `transfer`
  TextColumn get kind => text()();
  TextColumn get accountId => text()();
  TextColumn get toAccountId => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  IntColumn get amountMinor => integer()();
  IntColumn get toAmountMinor => integer().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();

  /// `day` | `week` | `month` | `year`, cada [interval] unidades.
  TextColumn get freq => text().withDefault(const Constant('month'))();
  IntColumn get interval => integer().withDefault(const Constant(1))();
  TextColumn get startDate => text()();
  TextColumn get endDate => text().nullable()();

  /// true: al llegar la fecha se apunta como pagado. false: queda pendiente hasta confirmarlo.
  BoolColumn get autoPost => boolean().withDefault(const Constant(false))();

  /// Última fecha ya generada (las siguientes salen a partir de aquí).
  TextColumn get lastGenerated => text().nullable()();

  /// Aviso propio de este programado: null = el de su tipo (Ajustes → Avisos); -1 = sin aviso; N = N días antes.
  IntColumn get remindDays => integer().nullable()();

  /// Hora del programado («HH:mm»), para el aviso del mismo día. null = sin hora (a la de los avisos de su tipo).
  TextColumn get time => text().nullable()();

  /// Si la fecha cae en festivo o fin de semana, el movimiento va al siguiente día hábil (calendario de
  /// `core/business_days.dart`). La ocurrencia sigue siendo la fecha nominal (`occurrence_date`).
  BoolColumn get businessDay => boolean().withDefault(const Constant(false))();

  /// Transferencias: días hábiles que tarda en llegar el dinero a la otra cuenta (p. ej. del banco al bróker). Informativo
  /// (el movimiento va con la fecha de salida); null = no se sabe o el mismo día.
  IntColumn get arrivalDays => integer().nullable()();
}

/// Cuenta remunerada: tasa, frecuencia y día de pago (SPEC §11.2). Histórico por [validFrom].
class InterestRules extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get accountId => text()();
  TextColumn get validFrom => text()();

  /// Decimal en texto, en %: «2» = 2 % TAE o «0.15» = 0,15 % por periodo.
  TextColumn get rate => text()();

  /// `apy` (TAE anual) | `period` (por periodo de pago)
  TextColumn get rateType => text().withDefault(const Constant('apy'))();

  /// `daily` | `weekly` | `monthly` | `quarterly` | `yearly`
  TextColumn get frequency => text().withDefault(const Constant('monthly'))();

  /// Semanal: día de la semana (1 = lunes). Mensual/trimestral/anual: día del mes.
  IntColumn get payDay => integer().withDefault(const Constant(1))();
  BoolColumn get compound => boolean().withDefault(const Constant(true))();

  /// `average` (saldo medio diario) | `end` (saldo del día de pago)
  TextColumn get basis => text().withDefault(const Constant('average'))();
  TextColumn get withholdingPct => text().withDefault(const Constant('0'))();
  IntColumn get capMinor => integer().nullable()();
  TextColumn get incomeCategoryId => text().nullable()();

  /// false: el interés queda pendiente de confirmar (Hoy).
  BoolColumn get autoConfirm => boolean().withDefault(const Constant(false))();

  /// Remuneración compartida (v12): otras cuentas de la hucha que en el banco son la misma (separadas en la app para
  /// organizarse). El interés se calcula sobre la suma de sus saldos y el de esta, y se ingresa en esta. Ids separados
  /// por comas; null = solo esta cuenta.
  TextColumn get pooledAccountIds => text().nullable()();

  /// Última fecha de pago ya generada.
  TextColumn get lastPaid => text().nullable()();
}

/// Presupuesto mensual de una categoría raíz (gasto o ingreso). [validFrom]: primer mes (YYYY-MM-01).
class BudgetItems extends Table with SyncColumns {
  TextColumn get jarId => text()();
  TextColumn get categoryId => text()();
  IntColumn get amountMinor => integer()();

  /// Arrastrar al mes siguiente lo que sobra (o falta).
  BoolColumn get rollover => boolean().withDefault(const Constant(false))();
  TextColumn get validFrom => text()();
}

/// Preferencias del dispositivo/usuario (tema, acento, idioma, hucha activa…). Clave-valor.
class Prefs extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(tables: [Jars, Accounts, Categories, Txns, TxnLines, Sections, Schedules, InterestRules, BudgetItems, Assets, Prices, Prefs, Contacts,
    Payees, Tags, TxnTags, Attachments, Positions, Loans])
class AppDatabase extends _$AppDatabase {
  // Compartida entre isolates: la sincronización en segundo plano usa la misma conexión que la app si está abierta.
  // Con los tiempos de cada orden para «Medir el rendimiento» (sin medir, no hacen nada).
  AppDatabase([QueryExecutor? executor])
      : super(_withPerf(executor ?? openAppDatabase()));

  // Una conexión compartida entre isolates conserva sus avisos de cambios (los de las consultas que se miran).
  static QueryExecutor _withPerf(QueryExecutor e) =>
      e is DatabaseConnection ? ApplyInterceptorConnection(e).interceptWith(PerfInterceptor()) : e.interceptWith(PerfInterceptor());

  @override
  int get schemaVersion => 15;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement('CREATE INDEX idx_lines_account ON transaction_lines(account_id)');
          await customStatement('CREATE INDEX idx_lines_txn ON transaction_lines(transaction_id)');
          await customStatement('CREATE INDEX idx_txn_jar_date ON transactions(jar_id, date)');
        },
        // Índices para consultas frecuentes (uso de categorías, presupuesto, programados). «IF NOT EXISTS»: se crean
        // también en bases de datos de versiones anteriores sin cambiar de esquema.
        beforeOpen: (details) async {
          await customStatement('CREATE INDEX IF NOT EXISTS idx_lines_category ON transaction_lines(category_id)');
          await customStatement('CREATE INDEX IF NOT EXISTS idx_txn_schedule ON transactions(schedule_id)');
          await customStatement('CREATE INDEX IF NOT EXISTS idx_txn_jar_created ON transactions(jar_id, created_at)');
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) await _subcategoryIcons();
          if (from < 3) {
            await m.addColumn(accounts, accounts.sectionId);
            await m.createTable(sections);
          }
          if (from < 4) {
            await m.createTable(schedules);
            await m.createTable(interestRules);
          }
          if (from < 5) await m.createTable(budgetItems);
          if (from < 6) {
            await m.addColumn(accounts, accounts.assetId);
            await m.addColumn(accounts, accounts.unitsSince);
            await m.createTable(assets);
            await m.createTable(prices);
          }
          if (from < 7) await m.addColumn(accounts, accounts.investDelayDays);
          if (from < 8) {
            await m.addColumn(accounts, accounts.counterpartyId);
            await m.addColumn(accounts, accounts.dueDate);
            await m.createTable(contacts);
          }
          if (from < 9) {
            // Si la tabla se creó en esta misma actualización (venía de antes de la v4), ya tiene la columna.
            final cols = (await customSelect("PRAGMA table_info('schedules')").get()).map((r) => r.read<String>('name'));
            if (!cols.contains('remind_days')) await m.addColumn(schedules, schedules.remindDays);
            await m.createTable(payees);
            await m.createTable(tags);
            await m.createTable(txnTags);
            await m.createTable(attachments);
            await m.createTable(positions);
            await m.createTable(loans);
          }
          if (from < 10) {
            final cols = (await customSelect("PRAGMA table_info('schedules')").get()).map((r) => r.read<String>('name'));
            if (!cols.contains('time')) await m.addColumn(schedules, schedules.time);
            // Importaciones antiguas de Money Pro: «Automóvil» se tomaba por «móvil» y salía con el icono del teléfono.
            await customStatement(
                "UPDATE categories SET icon = 'car', updated_at = ? WHERE icon = 'phone' AND lower(name) LIKE '%autom%'", [DateTime.now().toUtc().millisecondsSinceEpoch]);
          }
          if (from < 11) {
            final cols = (await customSelect("PRAGMA table_info('categories')").get()).map((r) => r.read<String>('name'));
            if (!cols.contains('default_account_id')) await m.addColumn(categories, categories.defaultAccountId);
          }
          if (from < 12) {
            final cols = (await customSelect("PRAGMA table_info('interest_rules')").get()).map((r) => r.read<String>('name'));
            if (!cols.contains('pooled_account_ids')) await m.addColumn(interestRules, interestRules.pooledAccountIds);
          }
          if (from < 13) {
            // Aportaciones con días hábiles (festivos) y fracción mínima de compra.
            final sc = (await customSelect("PRAGMA table_info('schedules')").get()).map((r) => r.read<String>('name')).toSet();
            if (!sc.contains('business_day')) await m.addColumn(schedules, schedules.businessDay);
            if (!sc.contains('arrival_days')) await m.addColumn(schedules, schedules.arrivalDays);
            final as = (await customSelect("PRAGMA table_info('assets')").get()).map((r) => r.read<String>('name')).toSet();
            if (!as.contains('min_fraction')) await m.addColumn(assets, assets.minFraction);
          }
          if (from < 14) {
            // Hora opcional de cada movimiento.
            final tx = (await customSelect("PRAGMA table_info('transactions')").get()).map((r) => r.read<String>('name')).toSet();
            if (!tx.contains('time')) await m.addColumn(txns, txns.time);
          }
          if (from < 15) {
            // Cuenta asociada de cada cuenta de inversión: la de donde sale su aportación programada. Las que no tienen
            // aportación se quedan sin ella hasta que se elija.
            final ac = (await customSelect("PRAGMA table_info('accounts')").get()).map((r) => r.read<String>('name')).toSet();
            if (!ac.contains('cash_account_id')) await m.addColumn(accounts, accounts.cashAccountId);
            await fillCashAccounts();
          }
        },
      );

  /// Pone la cuenta asociada a las cuentas de inversión que no la tienen: la cuenta de donde sale su aportación
  /// programada (la intermedia, si va a través de otra cuenta).
  Future<void> fillCashAccounts() => customStatement(
        '''
        UPDATE accounts SET cash_account_id = (
          SELECT s.account_id FROM schedules s JOIN accounts src ON src.id = s.account_id
          WHERE s.to_account_id = accounts.id AND s.kind = 'transfer' AND s.deleted_at IS NULL AND src.deleted_at IS NULL
          ORDER BY s.created_at LIMIT 1
        ), updated_at = ?
        WHERE "group" IN ('investment', 'crypto', 'asset') AND cash_account_id IS NULL AND deleted_at IS NULL AND EXISTS (
          SELECT 1 FROM schedules s WHERE s.to_account_id = accounts.id AND s.kind = 'transfer' AND s.deleted_at IS NULL
        )
        ''',
        [DateTime.now().toUtc().millisecondsSinceEpoch],
      );

  /// v2: las subcategorías genéricas pasan a tener icono propio. Solo cambia las que siguen
  /// con el icono de su categoría padre (las que el usuario personalizó no se tocan).
  Future<void> _subcategoryIcons() async {
    for (final c in [...expenseSeed, ...incomeSeed]) {
      for (final (es, en, icon) in c.subs) {
        await customStatement(
          '''
          UPDATE categories SET icon = ?, updated_at = ?
          WHERE name IN (?, ?) AND icon = ? AND parent_id IN (
            SELECT id FROM categories WHERE parent_id IS NULL AND name IN (?, ?) AND icon = ?
          )
          ''',
          [icon, DateTime.now().toUtc().millisecondsSinceEpoch, es, en, c.icon, c.es, c.en, c.icon],
        );
      }
    }
  }
}

/// Las otras cuentas de una remuneración compartida ([InterestRules.pooledAccountIds]).
extension InterestRulePool on InterestRule {
  List<String> get pooled => [for (final id in (pooledAccountIds ?? '').split(',')) if (id.trim().isNotEmpty) id.trim()];
}
