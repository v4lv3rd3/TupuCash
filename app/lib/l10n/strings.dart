import 'package:material_ui/material_ui.dart';

/// Textos de la app en español e inglés. Tipado: si falta una traducción, no compila.
class S {
  final String lang;
  const S(this.lang);

  bool get _en => lang == 'en';
  String _(String es, String en) => _en ? en : es;

  static S of(BuildContext context) => S(Localizations.localeOf(context).languageCode);

  // Navegación
  String get home => _('Inicio', 'Home');
  String get movements => _('Movimientos', 'Activity');
  String get reports => _('Informes', 'Reports');
  String get more => _('Más', 'More');
  String get addMovement => _('Apuntar movimiento', 'Add transaction');

  // Huchas
  String get jar => _('Hucha', 'Jar');
  String get yourJars => _('Tus huchas', 'Your jars');
  String get newJar => _('Nueva hucha', 'New jar');
  String get changeJar => _('Cambiar de hucha', 'Switch jar');
  String get jarSettings => _('Ajustes de la hucha', 'Jar settings');
  String get onlyYou => _('Solo tú', 'Only you');
  String get jarName => _('Nombre de la hucha', 'Jar name');

  // Inicio
  String get netWorth => _('Patrimonio neto', 'Net worth');
  String get accounts => _('Cuentas', 'Accounts');
  String get income => _('Ingresos', 'Income');
  String get expenses => _('Gastos', 'Expenses');
  String get balance => _('Balance', 'Balance');
  String get recent => _('Últimos movimientos', 'Recent activity');
  String get seeAll => _('Ver todo', 'See all');
  String get synced => _('Solo en este dispositivo', 'On this device only');

  // Entrada rápida
  String get expense => _('Gasto', 'Expense');
  String get incomeOne => _('Ingreso', 'Income');
  String get transferShort => _('Transf.', 'Transfer');
  String get favorites => _('Favoritas', 'Favorites');
  String get all => _('Todas', 'All');
  String get newCategory => _('Nueva', 'New');
  String searchIn(String jar) => _('Buscar en $jar', 'Search in $jar');
  String create(String q) => _('+ Crear «$q»', '+ Create "$q"');
  String allOf(String cat) => _('Todo $cat', 'All $cat');
  String get noSubcategory => _('sin subcategoría', 'no subcategory');
  String get newSubcategory => _('+ Nueva subcategoría', '+ New subcategory');
  String get from => _('Desde', 'From');
  String get to => _('Hacia', 'To');
  String get account => _('Cuenta', 'Account');
  String get toAccount => _('Hacia la cuenta', 'To account');
  String get date => _('Fecha', 'Date');
  String get today => _('Hoy', 'Today');
  String get yesterday => _('Ayer', 'Yesterday');
  String get dayBefore => _('Anteayer', 'Day before');
  String get pickDate => _('Elegir en el calendario…', 'Pick a date…');
  String get noteEtc => _('Nota…', 'Note…');
  String get note => _('Nota', 'Note');
  String get saveExpense => _('Guardar gasto', 'Save expense');
  String get saveIncome => _('Guardar ingreso', 'Save income');
  String get doTransfer => _('Transferir', 'Transfer');
  String get delete => _('Borrar', 'Delete');
  String get close => _('Cerrar', 'Close');
  String get back => _('Atrás', 'Back');
  String get cancel => _('Cancelar', 'Cancel');
  String get save => _('Guardar', 'Save');
  String get undo => _('Deshacer', 'Undo');
  String get saved => _('Guardado', 'Saved');
  String get deleted => _('Movimiento borrado', 'Transaction deleted');
  String get duplicate => _('Duplicar', 'Duplicate');
  String get duplicateHint => _('Crea uno igual con fecha de hoy', 'Creates a copy dated today');
  String get cantDuplicate => _('Este tipo de movimiento no se puede duplicar', 'This kind of transaction can’t be duplicated');
  String get deleteQ1 => _('¿Borrar este movimiento?', 'Delete this transaction?');
  String get deleteQ2 => _('¿Seguro?', 'Are you sure?');
  String deleteQ2Body(String what) =>
      _('Se borrará «$what». Podrás deshacerlo justo después.', '"$what" will be deleted. You can undo it right after.');
  String get yesDelete => _('Sí, borrar', 'Yes, delete');
  String get sameAccount => _('Elige dos cuentas distintas', 'Pick two different accounts');
  String get changeCategory => _('Cambiar categoría', 'Change category');
  String get categoryName => _('Nombre de la categoría', 'Category name');

  // Movimientos
  String get filterAll => _('Todo', 'All');
  String get planned => _('Planificado', 'Planned');
  String get overdue => _('Vencido', 'Overdue');
  String get noMovements => _('Aún no hay movimientos este mes.\nPulsa + para apuntar el primero.',
      'No transactions this month yet.\nTap + to add the first one.');
  String get prevMonth => _('Mes anterior', 'Previous month');
  String get nextMonth => _('Mes siguiente', 'Next month');
  String get transfer => _('Transferencia', 'Transfer');
  String get adjustment => _('Ajuste de saldo', 'Balance adjustment');
  String get opening => _('Saldo inicial', 'Opening balance');

  // Más
  String get appearance => _('Apariencia', 'Appearance');
  String get accent => _('Color de acento', 'Accent color');
  String get jarColor => _('Color de la hucha', 'Jar colour');
  String get jarColorHint => _('Es el color de la app mientras usas esta hucha: así sabes en cuál estás.',
      'It is the app colour while you use this jar, so you always know which one you are in.');
  String accentOfJar(String jar) => _('Es el color de la hucha «$jar»: cada hucha tiene el suyo.', 'It is the colour of the “$jar” jar: each jar has its own.');
  String get theme => _('Tema', 'Theme');
  String get dark => _('Oscuro', 'Dark');
  String get light => _('Claro', 'Light');
  String get auto => _('Auto', 'Auto');
  String get language => _('Idioma', 'Language');
  String get accentHint => _('«Sistema» usa los colores de tu fondo de pantalla (Android 12+). Es una preferencia tuya.',
      '"System" uses your wallpaper colors (Android 12+). It is your own preference.');
  String get newAccount => _('Nueva cuenta', 'New account');
  String get accountName => _('Nombre de la cuenta', 'Account name');
  String get openingBalance => _('Saldo inicial', 'Opening balance');
  String get currentBalance => _('Saldo actual', 'Current balance');
  String get adjustBalance => _('Ajustar saldo', 'Adjust balance');
  String get realBalance => _('Saldo real', 'Actual balance');
  String get groupAvailable => _('Disponible', 'Available');
  String get groupAsset => _('Activo', 'Asset');
  String get groupCredit => _('Tarjeta de crédito', 'Credit card');
  String get groupLiability => _('Pasivo', 'Liability');
  String get comingSoon => _('Próximamente', 'Coming soon');
  String get version => _('código abierto (Apache-2.0)', 'open source (Apache-2.0)');
  String get rename => _('Cambiar nombre', 'Rename');

  // 0.3: Hoy, calendario, Saldo, cuentas, Más
  String get today_ => _('Hoy', 'Today');
  String get balanceTab => _('Saldo', 'Balance');
  String get budgetTab => _('Presupuesto', 'Budget');
  String get tomorrow => _('Mañana', 'Tomorrow');
  String get nothingToday => _('No hay movimientos hoy', 'Nothing today');
  String get nothingDay => _('No hay movimientos este día', 'Nothing on this day');
  String get calendar => _('Calendario', 'Calendar');
  String get openCalendar => _('Abrir calendario', 'Open calendar');
  String get add => _('Añadir', 'Add');
  String get investment => _('Inversión', 'Investment');
  String get revaluation => _('Revalorización', 'Revaluation');
  String get groupInvestment => _('Inversión', 'Investment');
  String get groupCrypto => _('Cripto', 'Crypto');
  String get groupOtherAsset => _('Otro activo', 'Other asset');
  String get total => _('Total', 'Total');
  String get edit => _('Editar', 'Edit');
  String get editSections => _('Editar secciones', 'Edit sections');
  String get newSection => _('Nueva sección', 'New section');
  String get sectionName => _('Nombre de la sección', 'Section name');
  String get deleteSection => _('Borrar sección', 'Delete section');
  String get deleteSectionHint => _('Sus cuentas vuelven a la sección de su tipo.', 'Its accounts go back to their type’s section.');
  String get moveTo => _('Mover a…', 'Move to…');
  String get sectionByType => _('Según su tipo', 'By its type');
  String get section => _('Sección', 'Section');
  String get accountType => _('Tipo de cuenta', 'Account type');
  String get description => _('Descripción', 'Description');
  String get hiddenAccount => _('Ocultar en Saldo', 'Hide in Balance');
  String get remunerated => _('Cuenta remunerada', 'Interest-bearing account');
  String get sharedRemuneration => _('Comparte la remuneración', 'Shared interest');
  String get sharedRemunerationSub => _(
      'Cuentas de la app que en el banco son una sola: el interés se calcula sobre la suma de sus saldos.',
      'Accounts in the app that are one account at the bank: interest is calculated on the sum of their balances.');
  String sharedRemunerationNone(String cur) =>
      _('No hay otras cuentas en $cur para juntar.', 'No other $cur accounts to combine.');
  String sharedRemunerationBlocked(String cur, String names) => _(
      'No hay otras cuentas en $cur sin remuneración propia. $names ya la tienen: quítasela para juntarlas aquí.',
      'No other $cur accounts without their own interest. $names already have it: turn it off to combine them here.');
  String sharedRemunerationSomeBlocked(String names) =>
      _('$names no salen: ya tienen su propia remuneración.', '$names are not listed: they already have their own interest.');
  String get interestGoesTo => _('El interés se ingresa en', 'Interest is paid into');
  String remuneratedVia(String account) => _('Cobra intereses a través de «$account»', 'Earns interest through “$account”');
  String remunerationShared(int n) => n == 1 ? _('compartida con 1 cuenta', 'shared with 1 account') : _('compartida con $n cuentas', 'shared with $n accounts');
  String get remuneratedOff => _('Actívala para calcular el interés automáticamente', 'Turn on to calculate interest automatically');
  String get accountMovements => _('Movimientos de la cuenta', 'Account activity');
  String get noAccountMovements => _('Esta cuenta aún no tiene movimientos.', 'No transactions in this account yet.');
  String get budgetSoon => _('Los presupuestos llegan en la versión 0.5: límites por categoría, barras por mes y lo que te queda.',
      'Budgets arrive in version 0.5: limits per category, monthly bars and what you have left.');
  String get jars => _('Huchas', 'Jars');
  String get deleteJar => _('Borrar hucha', 'Delete jar');
  String deleteJarQ1(String n) => _('¿Borrar la hucha «$n»?', 'Delete jar "$n"?');
  String get deleteJarQ2 => _('Se borrarán todas sus cuentas, categorías y movimientos. No se puede deshacer.',
      'All its accounts, categories and transactions will be deleted. This can’t be undone.');
  String get deleteJarLast => _('Es tu única hucha: después se creará una nueva vacía.', 'It’s your only jar: a new empty one will be created.');
  String get jarDeleted => _('Hucha borrada', 'Jar deleted');
  String get manageJars => _('Gestionar huchas', 'Manage jars');
  String get useJar => _('Usar esta hucha', 'Use this jar');
  String get inUse => _('En uso', 'In use');
  String get cantUndo => _('No se puede deshacer.', 'This can’t be undone.');
  String get deleteAccount => _('Eliminar cuenta', 'Delete account');
  String deleteAccountQ1(String n) => _('¿Eliminar la cuenta «$n»?', 'Delete account "$n"?');
  String deleteAccountBody(int n) => n == 0
      ? _('La cuenta no tiene movimientos.', 'The account has no transactions.')
      : _('Se borrarán también sus $n movimientos y sus programados. Las transferencias desaparecerán también de la otra cuenta. '
              'Si solo quieres que no se vea, mejor ocúltala.',
          'Its $n transactions and schedules will be deleted too. Transfers will also disappear from the other account. '
              'If you just want it out of sight, hide it instead.');
  String get accountDeleted => _('Cuenta eliminada', 'Account deleted');
  String get todaySummary => _('Resumen del mes en Hoy', 'Month summary on Today');
  String get todaySummaryHint => _('Ingresos, gastos y balance. Siempre está en Presupuesto.', 'Income, expenses and balance. Always shown in Budget.');
  String get bkWeek => _('Semana', 'Week');
  String get bkMonth => _('Mes', 'Month');
  String get bkQuarter => _('Trimestre', 'Quarter');
  String get bkHalf => _('Semestre', 'Half-year');
  String get bkYear => _('Año', 'Year');
  String quarterTitle(int q, int y) => _('$q.º trimestre $y', 'Q$q $y');
  String halfTitle(int h, int y) => _('$h.º semestre $y', 'H$h $y');
  String quarterShort(int q) => _('T$q', 'Q$q');
  String halfShort(int h) => _('S$h', 'H$h');
  String get prevPeriod => _('Periodo anterior', 'Previous period');
  String get nextPeriod => _('Periodo siguiente', 'Next period');
  String get noMovementsPeriod => _('No hay movimientos en este periodo.', 'No transactions in this period.');
  String get importTitle => _('Importar', 'Import');
  String get importSub => _('CSV genérico o desde otra app', 'Generic CSV or from another app');
  String get csvGeneric => _('CSV genérico', 'Generic CSV');
  String get csvGenericSub => _('Extracto del banco o cualquier hoja de cálculo', 'Bank statement or any spreadsheet');
  String get fromOtherApp => _('Desde otra app', 'From another app');
  String get monefySub => _('Archivo .csv exportado desde Monefy', 'CSV file exported from Monefy');
  String emptyJarRemoved(String n) => _('La hucha «$n» estaba vacía y se ha quitado.', 'Jar "$n" was empty and has been removed.');
  String get pickCsvFile => _('Elegir archivo .csv', 'Choose .csv file');
  String get notACsv => _('No se ha podido leer el archivo como CSV.', 'Could not read the file as CSV.');
  String get notMonefy => _('No parece un CSV de Monefy: faltan las columnas de fecha, categoría o importe.',
      "This doesn't look like a Monefy CSV: date, category or amount columns are missing.");
  String get csvIntro => _('Elige un CSV, por ejemplo el extracto de tu banco. La app propone qué es cada columna y tú lo corriges si hace falta. '
          'Lo que ya esté apuntado no se repite.',
      "Choose a CSV, e.g. your bank statement. The app suggests what each column is and you fix it if needed. "
          "Transactions already recorded aren't duplicated.");
  String get monefyIntro => _('Mejor con una copia de seguridad de Monefy (se crea desde sus ajustes; el fichero se llama «monefy_backup_…»): trae también el saldo inicial de cada cuenta. '
          'También vale el CSV (Exportar a archivo), pero sin saldos iniciales. Se importa en una hucha nueva con sus cuentas, categorías y transferencias.',
      'Best with a Monefy backup (created from its settings; the file is called "monefy_backup_…"): it also has each account’s opening balance. '
          'The CSV (Export to file) works too, but without opening balances. It is imported into a new jar with its accounts, categories and transfers.');
  String get pickMonefyFile => _('Elegir la copia o el .csv', 'Choose the backup or the .csv');
  String get monefyBackupRead => _('Copia de seguridad de Monefy: con saldos iniciales', 'Monefy backup: with opening balances');
  String get bluecoinsSub => _('Archivo .csv exportado desde Bluecoins', 'CSV file exported from Bluecoins');
  String get bluecoinsIntro => _('En Bluecoins: Ajustes → Exportar → Hoja de cálculo (CSV). Se importa en una hucha nueva con sus cuentas, '
          'categorías y transferencias.',
      'In Bluecoins: Settings → Export → Spreadsheet (CSV). It is imported into a new jar with its accounts, categories and transfers.');
  String get notBluecoins => _('No parece un CSV de Bluecoins: faltan las columnas de tipo, fecha, importe o cuenta.',
      "This doesn't look like a Bluecoins CSV: type, date, amount or account columns are missing.");
  String get firstRowHeader => _('La primera fila son los títulos', 'First row is the header');
  String columnN(int i) => _('Columna $i', 'Column $i');
  String get columns => _('Columnas', 'Columns');
  String get dateFormat => _('Formato de fecha', 'Date format');
  String get decimals => _('Decimales', 'Decimals');
  String get invertSign => _('Los gastos vienen en positivo', 'Expenses come as positive amounts');
  String get destination => _('Destino', 'Destination');
  String currentJarOpt(String n) => _('Hucha actual · $n', 'Current jar · $n');
  String get newJarOpt => _('Hucha nueva', 'New jar');
  String get targetAccount => _('Cuenta', 'Account');
  String get newAccountOpt => _('Cuenta nueva…', 'New account…');
  String get preview => _('Vista previa', 'Preview');
  String readyRows(int n, int bad) => _('$n movimientos listos${bad > 0 ? ' · $bad filas sin fecha o importe' : ''}',
      '$n transactions ready${bad > 0 ? ' · $bad rows without date or amount' : ''}');
  String get savePreset => _('Guardar esta configuración', 'Save these settings');
  String get presetName => _('Nombre (p. ej. «Extracto de mi banco»)', 'Name (e.g. "My bank statement")');
  String usingPreset(String n) => _('Usando la configuración «$n»', 'Using saved settings "$n"');
  String get presetSaved => _('Configuración guardada', 'Settings saved');
  String importN(int n) => _('Importar $n movimientos', 'Import $n transactions');
  String get needDateAmount => _('Indica al menos qué columna es la fecha y cuál el importe.', 'Mark at least the date and amount columns.');
  String csvImported(int n, int t) => _('$n movimientos importados${t > 0 ? ' y $t transferencias' : ''}', '$n transactions imported${t > 0 ? ' and $t transfers' : ''}');
  String duplicatesSkipped(int n) => _('$n ya estaban apuntados y no se han repetido', "$n were already recorded and weren't duplicated");
  String invalidSkipped(int n) => _('$n filas sin fecha o importe válidos', '$n rows without a valid date or amount');
  String get unitsShort => _('uds.', 'units');
  String get tradeBuy => _('Compra', 'Purchase');
  String get tradeSell => _('Venta', 'Sale');
  /// Compra o venta dentro de una cartera: mueve dinero entre su efectivo y un fondo (el total no cambia).
  String get tradeInside => _('dentro de la cartera', 'within the portfolio');
  String get awaitingPrice => _('pendiente de precio', 'awaiting price');
  String get noPriceForUnits => _('Aún no hay precio para pasar esas unidades a dinero: actualiza el precio en la cuenta o pon uno a mano.',
      'There is no price yet to convert those units: update the price on the account or set one by hand.');
  // ── Movimientos: dividir, detalles (0.8.3) ──
  String get split => _('Dividir', 'Split');
  String splitN(int n) => _('Dividido · $n', 'Split · $n');
  String get splitTitle => _('Dividir entre categorías', 'Split across categories');
  String splitHint(String total) => _('Reparte los $total. Lo que no asignes queda en la primera.', 'Share out the $total. Whatever you do not assign stays in the first one.');
  String get splitRest => _('Lo que queda', 'What is left');
  String get splitTooMuch => _('Las partes suman más que el total.', 'The parts add up to more than the total.');
  String get splitRemove => _('Quitar reparto', 'Remove split');
  String get addCategory => _('Añadir categoría', 'Add category');
  String get apply => _('Aplicar', 'Apply');
  String get details => _('Detalles', 'Details');
  String detailsN(int n) => _('Detalles · $n', 'Details · $n');
  String get payee => _('Beneficiario o comercio', 'Payee or shop');
  String get payees => _('Beneficiarios', 'Payees');
  String get tags => _('Etiquetas', 'Tags');
  String get newTag => _('Nueva etiqueta', 'New tag');
  String get attachments => _('Fotos y adjuntos', 'Photos and attachments');
  String get camera => _('Cámara', 'Camera');
  String get gallery => _('Galería', 'Gallery');
  String splitCategories(int n) => _('$n categorías', '$n categories');
  // ── Conciliación, búsqueda, papelera, etiquetas (0.8.3) ──
  String get reconciled => _('Conciliado', 'Reconciled');
  String get reconcileAccount => _('Conciliar con el banco', 'Reconcile with the bank');
  String get reconcileAccountSub => _('Marca lo que ya ves en el extracto; la cuenta muestra el saldo conciliado', 'Tick what you see on your statement; the account shows the reconciled balance');
  String get reconcile => _('Conciliar', 'Reconcile');
  String get clearedBalance => _('Saldo conciliado', 'Reconciled balance');
  String get unclearedLabel => _('Sin conciliar', 'Not reconciled');
  String get bankBalance => _('Saldo que dice el banco', 'Balance your bank shows');
  String reconcileDiff(String d) => _('Diferencia con el banco: $d', 'Difference with the bank: $d');
  String get reconcileOk => _('Cuadra con el banco', 'Matches your bank');
  String get reconcileHint => _('Toca cada movimiento que aparezca en el extracto del banco. Si el saldo conciliado no coincide con el del banco, falta algo, sobra algo o hay un importe mal.',
      'Tap each transaction that appears on your bank statement. If the reconciled balance does not match the bank, something is missing, extra or wrong.');
  String get markReconciled => _('Marcar como conciliado', 'Mark as reconciled');
  String get unmarkReconciled => _('Quitar conciliado', 'Unmark reconciled');
  String get searchTxns => _('Buscar movimientos', 'Search transactions');
  String get searchHint => _('Nota, categoría, comercio, etiqueta, importe…', 'Note, category, shop, tag, amount…');
  String resultsN(int n) => _('$n movimientos', '$n transactions');
  String get anyTime => _('Siempre', 'Any time');
  String get thisMonth => _('Este mes', 'This month');
  String get thisYear => _('Este año', 'This year');
  String get allKinds => _('Todo', 'All');
  String get expensesKind => _('Gastos', 'Expenses');
  String get incomeKind => _('Ingresos', 'Income');
  String get transfersKind => _('Transferencias', 'Transfers');
  String get trash => _('Papelera', 'Trash');
  String get trashSub => _('Lo borrado se puede recuperar durante 30 días', 'Deleted items can be restored for 30 days');
  String get trashEmpty => _('La papelera está vacía', 'The trash is empty');
  String get restore => _('Recuperar', 'Restore');
  String get deleteForever => _('Borrar para siempre', 'Delete forever');
  String get emptyTrash => _('Vaciar papelera', 'Empty trash');
  String get emptyTrashQ => _('¿Vaciar la papelera?', 'Empty the trash?');
  String deletedOn(String d) => _('Borrado el $d', 'Deleted on $d');
  String get restored => _('Recuperado', 'Restored');
  String get tagsAndPayees => _('Etiquetas y beneficiarios', 'Tags and payees');
  String get noTags => _('Aún no hay etiquetas. Se crean al apuntar un movimiento (Detalles) o aquí.', 'No tags yet. Create them when recording a transaction (Details) or here.');
  String get noPayees => _('Aún no hay beneficiarios. Se crean al apuntar un movimiento (Detalles).', 'No payees yet. They are created when recording a transaction (Details).');
  String get viewAttachments => _('Fotos y adjuntos', 'Photos and attachments');
  String attachmentsN(int n) => _('$n adjuntos', '$n attachments');
  String get investmentAsExpense => _('Contar las aportaciones a inversión como gasto', 'Count investment contributions as spending');
  String get investmentAsExpenseSub => _('En presupuesto e informes, lo que pasas de tus cuentas a fondos o cripto sale como gasto en «Inversión»', 'In budget and reports, money moved from your accounts to funds or crypto shows as spending under “Investment”');
  // ── Cartera (0.8.3) ──
  String get positions => _('Posiciones', 'Positions');
  String get addPosition => _('Añadir posición', 'Add position');
  String get positionCost => _('Lo que te costó (opcional)', 'What it cost you (optional)');
  String get positionCostHint => _('Sale del efectivo de la cuenta. Vacío = lo que vale hoy.', 'Taken from the account cash. Empty = today’s value.');
  String get singleFund => _('Un solo fondo', 'A single fund');
  String get singleFundSub => _('Toda la cuenta es un fondo o una cripto', 'The whole account is one fund or crypto');
  String get portfolioSub => _('Varios fondos, ETF o acciones en la misma cuenta (p. ej. un bróker)', 'Several funds, ETFs or stocks in the same account (e.g. a broker)');
  String get uninvestedCash => _('Efectivo sin invertir', 'Uninvested cash');
  String get tapToSetCash => _('Toca para poner el que dice tu banco', 'Tap to set what your bank shows');
  String get setCashTitle => _('Efectivo sin invertir', 'Uninvested cash');
  String get setCashHint => _('El que te dice el banco o el bróker. La diferencia se apunta como ajuste.',
      'What your bank or broker shows. The difference is recorded as an adjustment.');
  String autoAllocationOn(int pct) => _('Lo que llega se invierte solo ($pct %)', 'New money is invested automatically ($pct%)');
  String get buy => _('Comprar', 'Buy');
  String get buyWhich => _('¿Qué compras?', 'What are you buying?');
  String buyAmount(String name) => _('Importe para $name', 'Amount for $name');
  String get buyAmountHint => _('Sale del efectivo de la cuenta; en negativo, vendes', 'Taken from the account cash; negative to sell');
  String allocationOf(int pct) => _('Reparto automático: $pct %', 'Automatic allocation: $pct%');
  String get allocationHint => _('Qué parte de cada aportación se compra de esta posición', 'Share of each contribution bought for this position');
  String allocationTitle(String name) => _('% de cada aportación para $name', '% of each contribution for $name');
  String allocationShort(int pct) => _('$pct % de lo que llega', '$pct% of new money');
  String get removePosition => _('Quitar posición', 'Remove position');
  String get removePositionHint => _('Se vende por lo que vale hoy: pasa al efectivo', 'Sold at today’s value: goes to cash');
  String get privacyMode => _('Ocultar importes', 'Hide amounts');
  String get privacyModeHint => _('Para enseñar la app sin que se vea lo que tienes. También con el ojo de Hoy y Saldo.', 'To show the app without revealing what you have. Also with the eye on Today and Balance.');
  String get hideAmounts => _('Ocultar importes', 'Hide amounts');
  String get showAmounts => _('Mostrar importes', 'Show amounts');
  String get simpleMode => _('Modo sencillo', 'Simple mode');
  String get simpleModeHint => _('Solo lo básico: apuntar, cuentas y presupuesto. Oculta informes, inversiones, deudas, programados e importar.',
      'Just the basics: record, accounts and budget. Hides reports, investments, debts, schedules and import.');
  // ── Bloqueo (0.8.3) ──
  String get security => _('Seguridad', 'Security');
  String get lockApp => _('Bloquear la app', 'Lock the app');
  String get lockAppSub => _('Pide el PIN al abrirla y al volver tras 1 minuto fuera', 'Asks for the PIN when opening it and after 1 minute away');
  String get useBiometrics => _('Usar huella o cara', 'Use fingerprint or face');
  String get useBiometricsSub => _('La cara solo funciona si tu móvil deja usarla en las apps: en muchos Android solo sirve para desbloquear el propio móvil, y entonces sale la huella.',
      'Face only works if your phone lets apps use it: on many Android phones it only unlocks the phone itself, and then fingerprint is used.');
  String get changePin => _('Cambiar PIN', 'Change PIN');
  // Cliente web: bloqueo por inactividad.
  String get webLockAfter => _('Bloquear tras un rato sin usar', 'Lock after a while unused');
  String get webLockAfterSub => _('Pide la contraseña (o el PIN de este navegador) para seguir', 'Asks for the password (or this browser\'s PIN) to continue');
  String get moreActions => _('Más acciones', 'More actions');
  String get pickTxnToSee => _('Elige un movimiento para ver su detalle', 'Pick a transaction to see its details');
  String get pickAccountToSee => _('Elige una cuenta para ver sus movimientos', 'Pick an account to see its transactions');
  String get lockNever => _('Nunca', 'Never');
  String minutesShort(int m) => _('$m min', '$m min');
  String get webPin => _('PIN de este navegador', 'PIN for this browser');
  String get webPinSub => _('Para desbloquear sin escribir la contraseña (también sin conexión)', 'To unlock without typing the password (also offline)');
  String get lockedTitle => _('TupuCash está bloqueado', 'TupuCash is locked');
  String get lockedPasswordSub => _('Escribe tu contraseña para seguir', 'Enter your password to continue');
  String get unlock => _('Desbloquear', 'Unlock');
  String get usePassword => _('Usar la contraseña', 'Use the password');
  String get signOut => _('Cerrar sesión', 'Sign out');
  String get signOutQ => _('¿Cerrar sesión?', 'Sign out?');
  String get signOutWebSub => _('Se borra todo lo de este navegador (lo tuyo sigue en el servidor)', 'Everything in this browser is erased (your data stays on the server)');
  String get wrongPassword => _('Contraseña incorrecta', 'Wrong password');
  String get unlockOffline => _('Sin conexión con el servidor: usa el PIN o prueba en un momento', 'No connection to the server: use the PIN or try again in a moment');
  String get webSessionClosed => _('La sesión se ha cerrado en el servidor', 'The session was closed on the server');
  String get unlockTooMany => _('Demasiados intentos: la sesión se ha cerrado', 'Too many attempts: the session has been closed');
  String get enterPin => _('Escribe tu PIN', 'Enter your PIN');
  String get wrongPin => _('PIN incorrecto', 'Wrong PIN');
  String pinWait(int seconds) {
    final t = '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return _('Demasiados intentos. Espera $t', 'Too many attempts. Wait $t');
  }
  String get setPin => _('Elegir PIN', 'Choose a PIN');
  String get newPinHint => _('Elige un PIN de 4 a 8 cifras', 'Choose a 4 to 8 digit PIN');
  String get repeatPin => _('Repítelo para confirmar', 'Enter it again to confirm');
  String get pinMismatch => _('No coinciden. Empieza otra vez.', 'They do not match. Start again.');
  String get pinWarning => _('Si lo olvidas no se puede recuperar: guarda antes una copia de seguridad.', 'It cannot be recovered if you forget it: save a backup first.');
  String get retry => _('Reintentar', 'Retry');
  String get lockCheckFailed => _('No se ha podido comprobar el PIN. Vuelve a intentarlo.', "Couldn't check the PIN. Try again.");
  String get bioUnavailable => _('La huella no está disponible ahora. Usa el PIN o vuelve a tocar el icono.',
      "Fingerprint isn't available right now. Use the PIN or tap the icon again.");
  String get bioLocked => _('Demasiados intentos con la huella: usa el PIN.', 'Too many fingerprint attempts: use the PIN.');
  String get unlockReason => _('Desbloquear TupuCash', 'Unlock TupuCash');
  String get next => _('Siguiente', 'Next');
  // ── Avisos (0.8.3) ──
  String get reminders => _('Avisos', 'Reminders');
  String get remindersSub => _('Programados, recibos, intereses y deudas: cuándo avisar de cada cosa', 'Schedules, bills, interest and debts: when to remind you of each');
  String remindKindName(String k) => switch (k) {
        'expense' => _('Gastos programados y recibos', 'Scheduled expenses and bills'),
        'income' => _('Ingresos programados', 'Scheduled income'),
        'transfer' => _('Transferencias y aportaciones', 'Transfers and contributions'),
        'interest' => _('Intereses de cuentas remuneradas', 'Interest from savings accounts'),
        _ => _('Deudas con fecha límite', 'Debts with a due date'),
      };
  String remindKindSub(String k) => switch (k) {
        'expense' => _('Antes de que se cobre un gasto programado', 'Before a scheduled expense is charged'),
        'income' => _('Antes de que llegue un ingreso programado', 'Before scheduled income arrives'),
        'transfer' => _('Antes de una transferencia o aportación programada', 'Before a scheduled transfer or contribution'),
        'interest' => _('Cuando toca confirmar el interés de una cuenta remunerada', 'When interest from a savings account is due to confirm'),
        _ => _('Antes de la fecha límite de lo que te deben o debes', 'Before the due date of money owed to you or that you owe'),
      };
  String get remindBefore => _('Avisar antes', 'Remind before');
  String remindBeforeDays(int d) => d == 0 ? _('No', 'No') : _(d == 1 ? '1 día antes' : '$d días antes', d == 1 ? '1 day before' : '$d days before');
  String get remindSameDay => _('También el mismo día', 'Also on the day');
  String get remindAt => _('Hora', 'Time');
  String get remindToday => _('Hoy', 'Today');
  String get remindTomorrow => _('Mañana', 'Tomorrow');
  String remindInDays(int d) => _('En $d días', 'In $d days');
  String get markPaidShort => _('Pagado', 'Paid');
  String get snoozeTomorrow => _('Mañana', 'Tomorrow');
  String get defaultAccount => _('Cuenta por defecto', 'Default account');
  String get defaultAccountHint => _('Se elige sola al apuntar con esta categoría', 'Picked automatically when you use this category');
  String get defaultAccountNone => _('Ninguna: la predeterminada de la hucha', 'None: the jar’s default account');
  String defaultAccountParent(String parent, String? account) =>
      account == null ? _('La de «$parent» (ninguna)', 'Same as “$parent” (none)') : _('La de «$parent»: $account', 'Same as “$parent”: $account');
  String get settingsSub => _('Apariencia, seguridad, avisos e idioma', 'Appearance, security, reminders and language');
  String get appSection => _('App', 'App');
  String get searchShort => _('Buscar', 'Search');
  String get backupShort => _('Copias', 'Backups');
  String get thisJar => _('Esta hucha', 'This jar');
  String get rgSpending => _('Gastos e ingresos', 'Spending and income');
  String get rgSaving => _('Ahorro y previsión', 'Savings and outlook');
  String get rgWealth => _('Patrimonio', 'Net worth');
  String get rgInvest => _('Inversiones', 'Investments');
  String get rgDebts => _('Deudas', 'Debts');
  String rShort(String key) => switch (key) {
        'incomeExpense' => _('En qué se va y de dónde viene', 'Where it goes and comes from'),
        'categoryTrend' => _('Cada categoría mes a mes', 'Each category month by month'),
        'comparison' => _('Este periodo frente a otro', 'This period against another'),
        'fixedVariable' => _('Recibos fijos y gasto variable', 'Fixed bills and variable spending'),
        'transactions' => _('Lista filtrable para exportar', 'Filterable list to export'),
        'savingsRate' => _('Qué parte de lo que entra ahorras', 'How much of your income you save'),
        'cashFlow' => _('Entradas, salidas y neto', 'Money in, out and net'),
        'projected' => _('Saldo de los próximos meses', 'Balance in the coming months'),
        'scheduled' => _('Lo programado que viene', 'Upcoming scheduled items'),
        'assetsLiabilities' => _('Lo que tienes y lo que debes', 'What you own and owe'),
        'netWorth' => _('Tu patrimonio en el tiempo', 'Your net worth over time'),
        'investments' => _('Valor, aportado y ganancia', 'Value, contributed and gain'),
        'interest' => _('Intereses y dividendos cobrados', 'Interest and dividends received'),
        'debt' => _('Tarjetas, préstamos y personas', 'Cards, loans and people'),
        'personalDebts' => _('Quién te debe y desde cuándo', 'Who owes you and since when'),
        _ => '',
      };
  String get remindHourHint => _('La hora de cada tipo es para lo que no tiene hora propia: un programado con hora avisa a la suya.',
      'Each type’s time is for items without their own time: a schedule with a time reminds you at that time.');
  String get updates => _('Actualizaciones', 'Updates');
  String get updatesEvery => _('Buscar versiones nuevas', 'Check for new versions');
  String get updatesEverySub => _('Solo consulta la lista pública de versiones en GitHub; no envía nada tuyo', 'Only reads the public list of versions on GitHub; sends nothing of yours');
  String updateEveryLabel(String k) => switch (k) {
        'open' => _('Al abrir la app', 'When opening the app'),
        'day' => _('Cada día', 'Every day'),
        'week' => _('Cada semana', 'Every week'),
        'month' => _('Cada mes', 'Every month'),
        _ => _('Nunca (solo a mano)', 'Never (manual only)'),
      };
  String get checkNow => _('Buscar ahora', 'Check now');
  String currentVersion(String v) => _('Tienes la versión $v', 'You have version $v');
  String get upToDate => _('Tienes la última versión', 'You have the latest version');
  String get updateCheckFailed => _('No se ha podido comprobar (¿sin conexión?)', 'Could not check (offline?)');
  String updateAvailable(String v) => _('TupuCash $v disponible', 'TupuCash $v available');
  String get updateNow => _('Actualizar', 'Update');
  String get notNow => _('Ahora no', 'Not now');
  String get whatsNew => _('Novedades', 'What’s new');
  String updateDownloading(int pct) => _('Descargando… $pct %', 'Downloading… $pct%');
  String get updateInstalling => _('Abriendo el instalador de Android…', 'Opening the Android installer…');
  String get updateNeedsPermission => _('Permite «Instalar apps desconocidas» para TupuCash y vuelve a pulsar Actualizar. Tus datos no se tocan.',
      'Allow “Install unknown apps” for TupuCash and tap Update again. Your data is not touched.');
  String get updateFailed => _('No se ha podido descargar. Inténtalo de nuevo o descárgala desde la página.', 'Download failed. Try again or get it from the page.');
  String get updateCorrupt => _('La descarga no coincide con la versión publicada (comprobación SHA-256), así que no se instala. Inténtalo de nuevo.',
      'The download does not match the published version (SHA-256 check), so it won’t be installed. Try again.');
  String get openReleasePage => _('Abrir la página', 'Open the page');
  String get updateDataSafe => _('Se instala encima: tus datos se conservan.', 'It installs over the current one: your data is kept.');
  String cryptoSetupTitle(String account) => _('¿Qué criptomoneda es «$account»?', 'Which cryptocurrency is “$account”?');
  String get cryptoSetupSub => _('Para apuntar en su moneda (BTC…), la cuenta tiene que saber cuál es y su precio. Solo una vez.',
      'To log in its own coin (BTC…), the account needs to know which one it is and its price. Only once.');
  String get cryptoSearch => _('Buscar (btc, ethereum…)', 'Search (btc, ethereum…)');
  String get cryptoNoResults => _('Sin resultados (¿sin conexión?)', 'No results (offline?)');
  String cryptoUnitsQ(String unit) => _('¿Cuántos $unit tienes hoy en esta cuenta?', 'How many $unit do you hold in this account today?');
  String cryptoUnitsHint(String balance) => _('Calculado con su saldo ($balance) y el precio de hoy. Corrígelo si no es exacto.',
      'Worked out from its balance ($balance) and today’s price. Correct it if it isn’t exact.');
  String get change => _('Cambiar', 'Change');
  String get scheduleTime => _('Hora', 'Time');
  String get noTime => _('Sin hora', 'No time');
  String get scheduleTimeHint => _('El aviso sale a esta hora', 'The reminder goes off at this time');
  String get scheduleRemind => _('Aviso de este programado', 'Reminder for this schedule');
  String get remindDefault => _('El de su tipo (Ajustes → Avisos)', 'Its type’s default (Settings → Reminders)');
  String get remindNone => _('Sin aviso', 'No reminder');
  String remindScheduled(int n) => _('$n avisos programados', '$n reminders scheduled');
  String overdueBadge(int n) => _('$n vencidos', '$n overdue');
  String get autoRates => _('Tipos de cambio automáticos', 'Automatic exchange rates');
  String get autoRatesSub => _('Se actualizan solos cada 12 h; en «Monedas» puedes corregirlos a mano', 'Updated every 12 h; you can correct them by hand in “Currencies”');
  // ── Préstamos (0.8.3) ──
  String get loanTitle => _('Préstamo con interés', 'Loan with interest');
  String get loanTileSub => _('Hipoteca o préstamo: cuota, intereses y cuadro de amortización', 'Mortgage or loan: payment, interest and schedule');
  String get loanIntro => _('Escribe lo que queda por pagar hoy, el interés (TIN) y las cuotas que quedan. Se programan las cuotas: cada una baja la deuda por su parte de capital y apunta los intereses como gasto.',
      'Enter what is left to pay today, the interest rate and the remaining payments. Payments are scheduled: each one lowers the debt by its principal and records the interest as spending.');
  String get loanPending => _('Pendiente hoy', 'Outstanding today');
  String get loanRate => _('Interés (TIN anual)', 'Interest rate (annual)');
  String get loanMonths => _('Cuotas que quedan (meses)', 'Payments left (months)');
  String get loanFirst => _('Próxima cuota', 'Next payment');
  String get loanPayFrom => _('Se paga desde', 'Paid from');
  String get loanAutoPost => _('Apuntar las cuotas solas', 'Record payments automatically');
  String get loanAutoPostSub => _('Si no, quedan pendientes hasta que las confirmes', 'Otherwise they stay pending until you confirm them');
  String get loanPayment => _('Cuota mensual', 'Monthly payment');
  String loanTotals(String interest, String end) => _('Intereses en total: $interest · última cuota: $end', 'Total interest: $interest · last payment: $end');
  String get loanTable => _('Cuadro de amortización', 'Amortization schedule');
  String get loanInterest => _('Intereses', 'Interest');
  String get loanCapital => _('Capital', 'Principal');
  String get loanLeft => _('Pendiente', 'Left');
  String get loanRemove => _('Quitar préstamo (borra las cuotas pendientes)', 'Remove loan (deletes pending payments)');
  String get loanInterestCategory => _('Intereses de préstamos', 'Loan interest');
  String get pickAnyFile => _('Elegir archivo', 'Choose file');
  String get ofxSub => _('Extracto del banco en OFX o QFX', 'Bank statement in OFX or QFX');
  String get qifSub => _('Fichero QIF (Quicken, bancos, otras apps)', 'QIF file (Quicken, banks, other apps)');
  String get fireflySub => _('Exportación CSV de Firefly III', 'Firefly III CSV export');
  String fileTooLarge(int mb) => _('El fichero es demasiado grande (máximo $mb MB).', 'The file is too large (maximum $mb MB).');
  String notThisFormat(String f) => _('No parece un fichero $f.', 'It does not look like a $f file.');
  String get ofxIntro => _('Descarga el extracto de tu banco en formato OFX, QFX o QIF y elígelo. Se apunta en la cuenta que elijas; lo que ya esté apuntado no se repite.',
      'Download your bank statement as OFX, QFX or QIF and choose it. It goes to the account you pick; anything already recorded is not repeated.');
  String get fireflyIntro => _('En Firefly III: Exportar datos → movimientos (CSV). Se importa en una hucha nueva con sus cuentas, categorías y transferencias.',
      'In Firefly III: Export data → transactions (CSV). It is imported into a new jar with its accounts, categories and transfers.');
  String get exportCsvSub => _('Para Excel o Google Sheets', 'For Excel or Google Sheets');
  String get exportPdfSub => _('Para imprimir o enviar', 'To print or send');
  String get exportQifSub => _('Para otras apps de finanzas (Quicken y compatibles)', 'For other finance apps (Quicken and compatible)');
  String get concept => _('Concepto', 'Description');
  String get exportAll => _('Exportar todo (para migrar)', 'Export everything (to migrate)');
  String get exportAllSub => _('Un .zip con todos los datos en JSON y las fotos, para pasarlos a un servidor u otra app', 'A .zip with all data as JSON and the photos, to move them to a server or another app');
  String get autoBackup => _('Copia automática', 'Automatic backup');
  String get autoBackupInternal => _('En el móvil', 'On this phone');
  String get autoBackupExternal => _('Fuera del móvil (Drive, Descargas…)', 'Off the phone (Drive, Downloads…)');
  String get autoBackupExternalHint => _('Toca para elegir dónde (por ejemplo, una carpeta de Google Drive)', 'Tap to choose where (e.g. a Google Drive folder)');
  String get autoBackupNote => _('Se hacen al abrir o volver a la app cuando toca. En el móvil se guardan las 10 últimas; fuera, se sobrescribe el mismo fichero.',
      'They run when you open or return to the app and one is due. On the phone the last 10 are kept; outside, the same file is overwritten.');
  String everyHours(int h) => h == 0 ? _('Nunca', 'Never') : (h % 24 == 0 ? _(h == 24 ? 'Cada día' : 'Cada ${h ~/ 24} días', h == 24 ? 'Daily' : 'Every ${h ~/ 24} days') : _('Cada $h h', 'Every $h h'));
  String everyDays(int d) => d == 0 ? _('Nunca', 'Never') : _(d == 1 ? 'Cada día' : (d == 7 ? 'Cada semana' : 'Cada $d días'), d == 1 ? 'Daily' : (d == 7 ? 'Weekly' : 'Every $d days'));
  String lastCopy(String d) => _('Última: $d', 'Last: $d');
  String get never => _('nunca', 'never');
  String get backupNow => _('Hacer copia ahora', 'Back up now');
  String remindUnavailable(String e) => _('Los avisos no están disponibles en este móvil${e.isEmpty ? '' : ' ($e)'}', 'Reminders are not available on this phone${e.isEmpty ? '' : ' ($e)'}');
  String get repairs => _('Reparaciones', 'Repairs');
  String get repairMoneyPro => _('Reparar importación de Money Pro', 'Repair Money Pro import');
  String get repairMoneyProSub => _('Si importaste antes de la 0.8.3 y no te cuadraban los saldos', 'If you imported before 0.8.3 and balances did not match');
  String repairMoneyProIntro(String jar) => _('Las versiones anteriores a la 0.8.3 importaban como movimientos las «plantillas» de los programados de Money Pro (no son movimientos de verdad: Money Pro no las cuenta). '
          'Elige la misma copia .back que importaste y se quitarán de la hucha «$jar», junto con el ajuste que las compensaba si pulsaste «Ajustar a los saldos de Money Pro». Lo que hayas apuntado después no se toca y lo quitado va a la papelera.',
      'Versions before 0.8.3 imported Money Pro schedule "templates" as transactions (they are not real: Money Pro does not count them). '
          'Choose the same .back you imported and they will be removed from the "$jar" jar, together with the adjustment that offset them if you pressed "Adjust to Money Pro balances". Anything recorded later is untouched and what is removed goes to the trash.');
  String get pickMoneyProFile => _('Elegir la copia .back', 'Choose the .back backup');
  String get notMoneyPro => _('Ese fichero no es una copia de Money Pro (.back).', 'That file is not a Money Pro backup (.back).');
  String get repairNothing => _('No hay nada que reparar en esta hucha: ya cuadra.', 'Nothing to repair in this jar: it already matches.');
  String repairFound(int n) => _('$n movimientos que en realidad eran plantillas:', '$n transactions that were actually templates:');
  String get repairCompensation => _('También se deshace lo que los compensaba, así que el saldo de hoy no cambia: solo desaparecen de la historia, los informes y las gráficas.',
      'What offset them is undone too, so today’s balance does not change: they just disappear from history, reports and charts.');
  String get repairNoCompensation => _('No se ha encontrado ningún ajuste que los compensara: al quitarlos, el saldo de esas cuentas cambiará en esos importes (y quedará como en Money Pro).',
      'No offsetting adjustment was found: removing them changes those accounts’ balances by these amounts (matching Money Pro).');
  String get repairDo => _('Reparar', 'Repair');
  String get repairDone => _('Reparado. Los movimientos quitados están en la papelera por si los necesitas.', 'Repaired. The removed transactions are in the trash if you need them.');
  String get checkBalances => _('Revisa los saldos', 'Check the balances');
  String checkBalancesHint(String? app) => app == null
      ? _('Un CSV solo trae movimientos, no el saldo que tenía cada cuenta al empezar. Si alguna no cuadra (sobre todo si sale en negativo), tócala y escribe su saldo real: la diferencia se pone como saldo inicial en la fecha de su primer movimiento, así el historial también cuadra.',
          'A CSV only has transactions, not the balance each account started with. If one does not match (especially if it is negative), tap it and enter its real balance: the difference becomes the opening balance on the date of its first transaction, so the history matches too.')
      : _('$app no guarda en el fichero el saldo inicial de las cuentas, solo los movimientos. Si alguna no cuadra con $app (sobre todo si sale en negativo), tócala y escribe su saldo real: la diferencia se pone como saldo inicial en la fecha de su primer movimiento, así el historial también cuadra.',
          '$app does not export the accounts’ opening balance, only the transactions. If one does not match $app (especially if it is negative), tap it and enter its real balance: the difference becomes the opening balance on the date of its first transaction, so the history matches too.');
  String realBalanceOf(String name) => _('Saldo real de «$name»', 'Real balance of “$name”');
  String get maybeMissingOpening => _('En negativo: ¿le falta el saldo inicial?', 'Negative: missing opening balance?');
  String get openingFixed => _('Saldo inicial ajustado', 'Opening balance adjusted');
  String invalidRowLine(int line, String raw) => _('Línea $line: $raw', 'Line $line: $raw');
  String createdSummary(int a, int c) => _('Cuentas nuevas: $a · Categorías nuevas: $c', 'New accounts: $a · New categories: $c');
  String monefyFound(int rows, int accounts) => _('$rows movimientos · $accounts cuentas', '$rows transactions · $accounts accounts');
  String roleLabel(String r) => switch (r) {
        'date' => _('Fecha', 'Date'),
        'amount' => _('Importe (con signo)', 'Amount (signed)'),
        'debit' => _('Cargo (gasto)', 'Debit (expense)'),
        'credit' => _('Abono (ingreso)', 'Credit (income)'),
        'note' => _('Concepto', 'Description'),
        'category' => _('Categoría', 'Category'),
        'subcategory' => _('Subcategoría', 'Subcategory'),
        'account' => _('Cuenta', 'Account'),
        'currency' => _('Moneda', 'Currency'),
        _ => _('No importar', "Don't import"),
      };
  String get evolution => _('Evolución', 'Evolution');
  String get r6m => _('6 meses', '6 months');
  String get r1y => _('1 año', '1 year');
  String get rAll => _('Todo', 'All');
  String rMonths(int n) => n == 1 ? _('1 mes', '1 month') : _('$n meses', '$n months');
  String get performance => _('Rentabilidad', 'Return');
  String balanceChangeWithFlows(String change, String flows, bool inFlow) => inFlow
      ? _('El saldo ha cambiado $change, de los que $flows son aportaciones', 'Balance changed $change, of which $flows are contributions')
      : _('El saldo ha cambiado $change, con $flows retirados', 'Balance changed $change, with $flows withdrawn');
  // ── Deudas y préstamos (0.8) ──
  String get debts => _('Deudas y préstamos', 'Debts & loans');
  String get debtsShort => _('Deudas', 'Debts');
  String get debtsEmptyHint => _('Apunta lo que prestas o te prestan: no cuenta como gasto ni como ingreso.',
      'Track money you lend or borrow: it is neither an expense nor income.');
  String get peopleAndEntities => _('Personas y entidades', 'People and entities');
  String get editPerson => _('Editar persona', 'Edit person');
  String get personName => _('Nombre (persona o entidad)', 'Name (person or entity)');
  String newDebtWith(String n) => _('Nueva deuda con $n', 'New debt with $n');
  String get debtConcept => _('¿De qué es?', 'What is it for?');
  String get debtConceptHint => _('Restaurante, pantalón, alquiler…', 'Restaurant, trousers, rent…');
  String get editDebt => _('Editar deuda', 'Edit debt');
  String debtsCount(int n) => n == 1 ? _('1 deuda', '1 debt') : _('$n deudas', '$n debts');
  String get owesMeSection => _('Lo que te debe', 'What they owe you');
  String get iOweSection => _('Lo que le debes', 'What you owe them');
  String get settledDebts => _('Saldadas', 'Settled');
  String get showHistory => _('Ver historial', 'Show history');
  String get hideHistory => _('Ocultar historial', 'Hide history');
  String addToDebt(String c) => _('Añadir a «$c»', 'Add to "$c"');
  String get netWithPerson => _('En total', 'In total');
  // Cuenta predeterminada (0.9.4)
  String get modesSection => _('Modos', 'Modes');
  String get jarDefaultAccount => _('Cuenta predeterminada', 'Default account');
  String jarDefaultAccountSub(String n) => _('$n · cuando nada indica otra', '$n · when nothing points to another');
  String get jarDefaultAccountNone => _('Aún no hay cuentas', 'No accounts yet');
  // Entrada rápida: modo deuda, borrador y gestos (0.9.3)
  String get debtShort => _('Deuda', 'Debt');
  String get lendTo => _('Le presto', 'I lend');
  String get borrowFrom => _('Me presta', 'They lend me');
  String get lendToSub => _('Sale de tu cuenta y te lo debe', 'Leaves your account; they owe you');
  String get borrowFromSub => _('Llega a tu cuenta y se lo debes', 'Arrives in your account; you owe them');
  String get theyRepaySub => _('Te devuelve lo que te debe', 'They pay back what they owe');
  String get iRepaySub => _('Le devuelves lo que le debes', 'You pay back what you owe');
  String get nothingOwedToMe => _('No te debe nada', 'They owe you nothing');
  String get nothingIOwe => _('No le debes nada', 'You owe them nothing');
  String get searchOrNewPerson => _('Buscar o escribir un nombre', 'Search or type a name');
  String get newPerson => _('Nueva persona o entidad', 'New person or entity');
  String newPersonNamed(String n) => _('+ Nueva: «$n»', '+ New: "$n"');
  String get noPeopleYet => _('Aún no hay nadie. Escribe un nombre arriba.', 'Nobody yet. Type a name above.');
  String get whichDebt => _('¿Qué deuda?', 'Which debt?');
  String get newDebtOpt => _('Una deuda nueva', 'A new debt');
  String get newDebtOptSub => _('Con su propio concepto y fecha límite', 'With its own concept and due date');
  String pendingAmount(String a) => _('Pendiente: $a', 'Outstanding: $a');
  String get dueShort => _('Límite', 'Due');
  String get conceptShort => _('Concepto', 'Concept');
  String get pickDueDate => _('Elegir fecha límite', 'Pick a due date');
  String get draftSaved => _('Borrador guardado', 'Draft saved');
  String get draftOpen => _('Abrir el borrador', 'Open the draft');
  String get draftDiscard => _('Descartar borrador', 'Discard draft');
  String get draftDiscarded => _('Borrador descartado', 'Draft discarded');
  String get draftAsk => _('Tienes un borrador sin guardar', 'You have an unsaved draft');
  String get draftContinue => _('Seguir con el borrador', 'Continue the draft');
  String get draftStartOver => _('Empezar de nuevo', 'Start over');
  String get draftStartOverSub => _('El borrador se descarta', 'The draft is discarded');
  String get quickEntrySection => _('Al apuntar', 'When adding');
  String get qeDraftsOpt => _('Guardar borrador al salir', 'Save a draft when leaving');
  String get qeDraftsOptSub => _('Si sales (atrás o deslizando hacia abajo) con algo escrito, se queda como borrador',
      'If you leave (back or swiping down) with something typed, it is kept as a draft');
  String get qeSwipeOpt => _('Deslizar para cambiar de tipo', 'Swipe to change type');
  String get qeSwipeOptSub => _('Desliza a los lados para pasar de Gasto a Ingreso, Transferencia o Deuda',
      'Swipe sideways to go between Expense, Income, Transfer and Debt');
  String get owedToMe => _('Te deben', 'Owed to you');
  String get iOweLabel => _('Debes', 'You owe');
  String get netLabel => _('Neto', 'Net');
  String get newDebt => _('Nueva deuda', 'New debt');
  String get iLend => _('Presto', 'I lend');
  String get iBorrow => _('Me prestan', 'I borrow');
  String get iLendHint => _('El dinero sale de tu cuenta y queda «por cobrar». No es un gasto: sigue siendo tuyo.',
      'The money leaves your account and becomes "receivable". It is not an expense: it is still yours.');
  String get iBorrowHint => _('El dinero llega a tu cuenta y queda «por pagar». No es un ingreso: lo tienes que devolver.',
      'The money arrives in your account and becomes "payable". It is not income: you have to pay it back.');
  String get person => _('Persona', 'Person');
  String get debtAmount => _('Importe', 'Amount');
  String get leavesFrom => _('Sale de', 'From');
  String get arrivesTo => _('Llega a', 'To');
  String get dueDateOpt => _('Fecha límite (opcional)', 'Due date (optional)');
  String get noDueDate => _('Sin fecha límite', 'No due date');
  String get noteOpt => _('Nota (opcional)', 'Note (optional)');
  String owesMe(String a) => _('Te debe $a', 'Owes you $a');
  String iOwe(String a) => _('Le debes $a', 'You owe $a');
  String get settledUp => _('Estáis en paz', 'All settled');
  String get settledSection => _('Saldadas', 'Settled');
  String dueOn(String d) => _('Vence el $d', 'Due $d');
  String overdueSince(String d) => _('Vencida desde el $d', 'Overdue since $d');
  String pendingSince(String d, int days) => days <= 0
      ? _('Pendiente desde hoy', 'Outstanding since today')
      : days == 1
          ? _('Pendiente desde ayer ($d)', 'Outstanding since yesterday ($d)')
          : _('Pendiente desde el $d (hace $days días)', 'Outstanding since $d ($days days ago)');
  String get theyRepay => _('Me devuelve', 'They pay back');
  String get iRepay => _('Le devuelvo', 'I pay back');
  String get lendMore => _('Prestar más', 'Lend more');
  String get borrowMore => _('Me presta más', 'Borrow more');
  String get forgiveRest => _('Condonar el resto', 'Forgive the rest');
  String forgiveQ(String a) => _('¿Condonar $a?', 'Forgive $a?');
  String forgiveOwedBody(String a) => _('Se apunta como gasto en «Deudas perdonadas» y la deuda queda a cero.',
      'It is recorded as an expense in "Forgiven debts" and the debt goes to zero.');
  String forgiveMineBody(String a) => _('Se apunta como ingreso en «Deudas perdonadas» y la deuda queda a cero.',
      'It is recorded as income in "Forgiven debts" and the debt goes to zero.');
  String get forgive => _('Condonar', 'Forgive');
  String get repayTo => _('Llega a', 'To');
  String get repayFrom => _('Sale de', 'From');
  String get history => _('Historial', 'History');
  String get renamePerson => _('Cambiar nombre', 'Rename');
  String opportunityCost(String acc, String amount, String rate) =>
      _('Si siguiera en $acc ganarías unos $amount al mes ($rate TAE)', 'If it stayed in $acc you would earn about $amount a month ($rate APY)');
  String debtsReminder(int n) => _(n == 1 ? '1 deuda vence pronto o ya ha vencido' : '$n deudas vencen pronto o ya han vencido',
      n == 1 ? '1 debt is due soon or overdue' : '$n debts are due soon or overdue');
  String get save_ => _('Guardar', 'Save');
  String get clear => _('Quitar', 'Clear');

  // ── Copia de seguridad (0.8) ──
  String get backupTitle => _('Copia de seguridad', 'Backup');
  String get backupSub => _('Guardar o recuperar todos tus datos en un fichero', 'Save or restore all your data to a file');
  String get backupExport => _('Guardar copia', 'Save backup');
  String get yourData => _('Tus datos', 'Your data');
  String get exportDataSettings => _('Exportar datos y ajustes', 'Export data and settings');
  String get exportDataSettingsSub => _('Un fichero .tupucash con todas tus huchas, movimientos y ajustes, para guardarlo o enviarlo', 'A .tupucash file with all your jars, transactions and settings, to keep or send');
  String get restoreDataSettings => _('Copias y recuperar', 'Backups and restore');
  String get restoreDataSettingsSub => _('Copias automáticas, recuperar una copia y exportar todo', 'Automatic backups, restore a backup and export everything');
  String get restoreWhat => _('¿Qué quieres recuperar?', 'What do you want to restore?');
  String get restoreAll => _('Datos y ajustes', 'Data and settings');
  String get restoreAllSub => _('Tema, idioma, avisos, copias automáticas, plantillas de CSV… (el PIN no: lo pones de nuevo en este dispositivo)', 'Theme, language, reminders, automatic backups, CSV templates… (not the PIN: set it again on this device)');
  String get restoreDataOnly => _('Solo los datos', 'Data only');
  String get restoreDataOnlySub => _('Los ajustes de este dispositivo se quedan como están', 'This phone’s settings stay as they are');
  String get backupExportSub => _('Un fichero con todas tus huchas, movimientos y ajustes', 'One file with all your jars, transactions and settings');
  String get backupShare => _('Compartir copia', 'Share backup');
  String get backupShareSub => _('Enviarla a Drive, al correo…', 'Send it to Drive, email…');
  String get backupRestore => _('Recuperar una copia', 'Restore a backup');
  String get backupRestoreSub => _('Sustituye los datos de este dispositivo por los de la copia', 'Replaces the data on this device with the backup');
  String get backupSaved => _('Copia guardada', 'Backup saved');
  String get backupInvalid => _('Ese fichero no es una copia de TupuCash', 'That file is not a TupuCash backup');
  String get backupTooNew => _('La copia es de una versión más nueva de la app: actualiza antes de recuperarla',
      'The backup is from a newer version of the app: update before restoring it');
  String backupRestoreQ(String file) => _('¿Recuperar «$file»?', 'Restore "$file"?');
  String get backupRestoreBody => _('Se borrará todo lo que hay ahora en este dispositivo y se pondrá lo de la copia. Si quieres, guarda antes una copia de lo actual.',
      'Everything on this device will be erased and replaced with the backup. You may want to save a backup of the current data first.');
  String get backupRestoreOk => _('Recuperar', 'Restore');
  String backupRestored(int jars, int txns) => _('Copia recuperada: $jars ${jars == 1 ? 'hucha' : 'huchas'}, $txns movimientos',
      'Backup restored: $jars ${jars == 1 ? 'jar' : 'jars'}, $txns transactions');
  String backupLast(String d) => _('Última copia: $d', 'Last backup: $d');
  String get backupNever => _('Aún no has guardado ninguna copia', 'You have not saved a backup yet');

  // ── Informes nuevos (0.8.3) ──
  String get rCategoryTrend => _('Evolución por categoría', 'Category trend');
  String get rSavingsRate => _('Tasa de ahorro', 'Savings rate');
  String get rFixedVariable => _('Gastos fijos y variables', 'Fixed and variable spending');
  String get rInvestments => _('Inversiones', 'Investments');
  String get rInterest => _('Intereses y rendimientos', 'Interest and yields');
  String get rPersonalDebts => _('Deudas personales', 'Personal debts');
  String get allExpenses => _('Todos los gastos', 'All spending');
  String get monthlyAverage => _('Media al mes', 'Monthly average');
  String viewing(String period) => _('Viendo $period', 'Showing $period');
  String byCategoryIn(String m) => _('Por categoría en $m', 'By category in $m');
  String get wholePeriod => _('Todo el periodo', 'Whole period');
  String get thisMonth_ => _('Ese mes', 'That month');
  String get vsAverage => _('Frente a la media', 'Vs. average');
  String get ofTotal => _('Del total', 'Of the total');
  String savingsRateOf(String m) => _('Has ahorrado en $m', 'Saved in $m');
  String get highestMonth => _('Mes más alto', 'Highest month');
  String get byCategoryAverage => _('Media mensual por categoría', 'Monthly average by category');
  String get monthShort => _('mes', 'mo');
  String get savingsRateOfPeriod => _('Has ahorrado de tus ingresos', 'Share of income saved');
  String savedOf(String saved, String income) => _('$saved de $income', '$saved of $income');
  String get bestMonth => _('Mejor mes', 'Best month');
  String get worstMonth => _('Peor mes', 'Worst month');
  String get rate => _('Tasa', 'Rate');
  String get inflows => _('Entradas', 'In');
  String get outflows => _('Salidas', 'Out');
  String get liquidBalance => _('Saldo líquido', 'Liquid balance');
  String get fixedExpenses => _('Fijos', 'Fixed');
  String get variableExpenses => _('Variables', 'Variable');
  String get fixedBarsHint => _('Barras: gasto fijo (de programados) de cada mes', 'Bars: fixed spending (from schedules) each month');
  String monthlyCommitments(String a) => _('Compromisos fijos: $a al mes', 'Fixed commitments: $a a month');
  String get portfolioValue => _('Valor de la cartera', 'Portfolio value');
  String get annualized => _('anualizada', 'annualized');
  String get perYearAtThisPace => _('Al año, a este ritmo', 'Per year at this pace');
  String get cardsAndLiabilities => _('Tarjetas y pasivos', 'Cards and liabilities');
  String get owedToPeople => _('A personas', 'To people');
  String get byAge => _('Por antigüedad', 'By age');
  String get byPerson => _('Por persona', 'By person');
  String get ageUnder30 => _('Menos de 30 días', 'Under 30 days');
  String get age30to90 => _('De 30 a 90 días', '30 to 90 days');
  String get age90to180 => _('De 90 a 180 días', '90 to 180 days');
  String get ageOver180 => _('Más de 180 días', 'Over 180 days');
  String daysAgo(int d) => _(d == 1 ? 'Hace 1 día' : 'Hace $d días', d == 1 ? '1 day ago' : '$d days ago');
  String get moreInfo => _('Más información', 'More information');
  String get reportHelpTooltip => _('Qué es este informe', 'About this report');

  /// Para qué sirve cada informe y en qué se basa (breve).
  String reportHelp(String t) => switch (t) {
        'incomeExpense' => _('Cuánto has ganado y gastado en el periodo y en qué categorías. Sirve para ver a dónde se va el dinero. Se basa en tus gastos e ingresos; las transferencias entre tus cuentas no cuentan.',
            'How much you earned and spent in the period and in which categories. It shows where your money goes. Based on your expenses and income; transfers between your accounts do not count.'),
        'categoryTrend' => _('Cuánto gastas cada mes en una categoría (o en total). Sirve para ver tendencias: si la comida sube, si un mes se disparó algo. Se basa en tus gastos, mes a mes.',
            'How much you spend each month in a category (or in total). It shows trends: whether groceries go up, or a month spiked. Based on your expenses, month by month.'),
        'comparison' => _('Cada categoría de este periodo frente al anterior (o frente al mismo periodo del año pasado, con el botón de vista). Sirve para ver en qué gastas más o menos que antes.',
            'Each category in this period against the previous one (or the same period last year, with the view button). It shows where you spend more or less than before.'),
        'savingsRate' => _('Qué parte de lo que ingresas no te gastas, mes a mes. Es el mejor indicador de si vas bien: un 20 % significa que de cada 100 € ahorras 20.',
            'What share of your income you do not spend, month by month. It is the best sign of how you are doing: 20% means you keep 20 of every 100.'),
        'cashFlow' => _('El dinero que entra y sale de tus cuentas corrientes cada mes, y lo que queda neto. Con el botón de vista, cómo ha ido tu saldo líquido día a día.',
            'Money coming into and out of your current accounts each month, and what is left. With the view button, how your liquid balance moved day by day.'),
        'projected' => _('Cómo quedará el saldo de tus cuentas corrientes en los próximos meses con lo que tienes programado (nómina, recibos, aportaciones). Sirve para ver si algún mes vas justo.',
            'How your current accounts will look in the coming months with your scheduled items (salary, bills, contributions). It shows if a month will be tight.'),
        'fixedVariable' => _('Qué parte de tus gastos es fija (lo programado: alquiler, recibos, suscripciones) y cuál variable, y cuánto te comprometen al mes tus programados.',
            'Which part of your spending is fixed (scheduled: rent, bills, subscriptions) and which is variable, and how much your schedules commit each month.'),
        'assetsLiabilities' => _('Una foto, en la fecha final del periodo, de lo que tienes (activos) y lo que debes (pasivos), cuenta por cuenta.',
            'A snapshot, at the end of the period, of what you own (assets) and what you owe (liabilities), account by account.'),
        'netWorth' => _('Cómo ha cambiado tu patrimonio (todo lo que tienes menos lo que debes) a lo largo del tiempo.',
            'How your net worth (everything you own minus what you owe) changed over time.'),
        'investments' => _('Lo que vale tu cartera, lo que has aportado y lo que has ganado, en total y por cuenta, con una rentabilidad anualizada aproximada.',
            'What your portfolio is worth, how much you put in and what you gained, in total and per account, with an approximate annualized return.'),
        'inflation' => _('Si tu dinero le gana a la inflación: lo que has metido en tus cuentas de ahorro e inversión, lo que vale hoy y lo que debería valer para poder comprar lo mismo que cuando lo metiste.',
            'Whether your money beats inflation: what you put into your savings and investment accounts, what it is worth today and what it should be worth to buy the same as when you put it in.'),
        'interest' => _('Los intereses y rendimientos que has cobrado: cuentas remuneradas, stablecoins, dividendos, cashback. Útil para la declaración de la renta.',
            'Interest and yields you received: savings accounts, stablecoins, dividends, cashback. Handy for your tax return.'),
        'debt' => _('Cómo ha evolucionado lo que debes: por un lado tarjetas y pasivos y, por otro, lo que debes a personas.',
            'How what you owe has evolved: cards and liabilities on one side and money owed to people on the other.'),
        'personalDebts' => _('Lo que te deben y lo que debes a otras personas, por antigüedad y por persona. Sirve para no olvidarte de reclamar ni de devolver.',
            'What others owe you and what you owe them, by age and by person. So you do not forget to claim or to pay back.'),
        'transactions' => _('La lista de movimientos del periodo agrupada por tipo, para revisarlos o exportarlos a una hoja de cálculo.',
            'The list of transactions in the period grouped by type, to review them or export them to a spreadsheet.'),
        'scheduled' => _('Lo que está programado y pendiente en el periodo, por fecha. Sirve para saber qué cargos vienen.',
            'What is scheduled and pending in the period, by date. It shows which charges are coming.'),
        _ => '',
      };

  /// Detalle técnico de cada informe: qué movimientos cuenta, cuáles no y cómo se calcula.
  String reportHelpMore(String t) => switch (t) {
        'incomeExpense' => _('• Cuenta los movimientos pagados del periodo (no los programados pendientes ni los saldos iniciales).\n• Los repartos entre varias categorías se reparten igual en el informe.\n• Las transferencias, ajustes de saldo y revalorizaciones de fondos no son ingresos ni gastos. Si la hucha cuenta las aportaciones a inversión como gasto, aparecen en «Inversión».\n• Importes en la moneda principal de la hucha (cada movimiento se convierte con el tipo que tenía al apuntarlo).\n• El filtro limita a las cuentas elegidas.',
            '• Counts paid transactions in the period (not pending scheduled ones or opening balances).\n• Splits across categories are split in the report too.\n• Transfers, balance adjustments and fund revaluations are not income or spending. If the jar counts investment contributions as spending, they show under “Investment”.\n• Amounts in the jar’s main currency (each converted at the rate it had when recorded).\n• The filter limits to the chosen accounts.'),
        'categoryTrend' => _('• Suma, mes a mes, los gastos pagados de la categoría elegida y de todas sus subcategorías.\n• «Media al mes» divide el total entre todos los meses del periodo, también los que no tuvieron gasto.\n• La barra resaltada es el mes más alto.\n• La lista de abajo ordena las categorías por gasto total y muestra su media mensual; tócala para verla en las barras.',
            '• Adds up, month by month, paid spending in the chosen category and all its subcategories.\n• “Monthly average” divides the total by every month in the period, including months with no spending.\n• The highlighted bar is the highest month.\n• The list below sorts categories by total spending with their monthly average; tap one to chart it.'),
        'comparison' => _('• Compara categoría a categoría (y subcategoría) los gastos e ingresos pagados de dos periodos del mismo tamaño.\n• Por defecto, el periodo inmediatamente anterior; con el botón de vista, las mismas fechas del año anterior (mejor para gastos de temporada como la luz o las vacaciones).\n• La diferencia es «este periodo − el otro»: en gastos, subir sale en rojo; en ingresos, en verde.',
            '• Compares paid spending and income category by category (and subcategory) between two periods of the same length.\n• By default, the period right before; with the view button, the same dates last year (better for seasonal costs like heating or holidays).\n• The difference is “this period − the other”: for spending, going up is red; for income, green.'),
        'savingsRate' => _('• Tasa de un mes = (ingresos − gastos) ÷ ingresos de ese mes. Si un mes no tuvo ingresos, no tiene tasa.\n• La tasa del periodo se calcula con los totales, no como media de los meses (así un mes con pocos ingresos no pesa igual).\n• Usa los mismos ingresos y gastos que «Ingresos/gastos»: las transferencias (por ejemplo, a inversión) no restan, así que lo invertido cuenta como ahorrado, salvo que la hucha cuente las aportaciones como gasto.\n• Negativa = gastaste más de lo que ingresaste.',
            '• A month’s rate = (income − spending) ÷ that month’s income. A month with no income has no rate.\n• The period rate uses the totals, not an average of months (so a low-income month does not weigh the same).\n• Uses the same income and spending as “Income/expenses”: transfers (for example to investments) do not subtract, so what you invest counts as saved, unless the jar counts contributions as spending.\n• Negative = you spent more than you earned.'),
        'cashFlow' => _('• Mira solo las cuentas corrientes (o las del filtro).\n• Entradas: todo lo que suma a esas cuentas (nóminas, ingresos, transferencias desde otras cuentas, como una retirada de un fondo). Salidas: todo lo que resta (gastos, transferencias a inversión, pagos de tarjeta).\n• Los traspasos entre esas mismas cuentas no cuentan: el dinero no sale de tu bolsillo.\n• Neto = entradas − salidas: es lo que creció (o bajó) tu dinero líquido ese mes.\n• Vista alternativa: el saldo sumado de esas cuentas día a día.',
            '• Looks only at current accounts (or the filtered ones).\n• In: everything added to them (salary, income, transfers from other accounts such as a fund withdrawal). Out: everything taken (spending, transfers to investments, card payments).\n• Transfers between those same accounts do not count: the money does not leave your pocket.\n• Net = in − out: how much your liquid money grew (or shrank) that month.\n• Alternative view: the combined balance of those accounts day by day.'),
        'projected' => _('• Parte del saldo real de cada cuenta corriente y le suma, día a día, lo programado y pendiente (también lo vencido sin confirmar).\n• La parte futura se dibuja como previsión.\n• No inventa nada: si un gasto no está programado, no aparece.',
            '• Starts from each current account’s real balance and adds, day by day, what is scheduled and pending (overdue unconfirmed items too).\n• The future part is drawn as a forecast.\n• It invents nothing: unscheduled spending does not appear.'),
        'fixedVariable' => _('• Gasto fijo = gastos pagados que vienen de un programado (alquiler, recibos, suscripciones). El resto es variable.\n• Las barras muestran el fijo de cada mes; arriba, el total y su porcentaje sobre todo el gasto.\n• «Compromisos fijos» convierte cada gasto programado activo a su coste mensual (uno anual cuenta 1/12; uno semanal, unas 4,3 veces) y los ordena de mayor a menor.\n• Si apuntas a mano algo que en realidad es fijo, cuenta como variable: prográmalo para que cuente bien.',
            '• Fixed spending = paid spending that comes from a schedule (rent, bills, subscriptions). The rest is variable.\n• Bars show each month’s fixed spending; on top, the total and its share of all spending.\n• “Fixed commitments” turns each active scheduled expense into a monthly cost (yearly counts 1/12; weekly about 4.3 times) and sorts them.\n• If you record a fixed cost by hand, it counts as variable: schedule it to count properly.'),
        'assetsLiabilities' => _('• Saldos de todas las cuentas en la fecha final del periodo, convertidos a la moneda principal.\n• Activos: cuentas corrientes, inversión, cripto, otros activos y lo que te deben. Pasivos: tarjetas, pasivos y lo que debes a personas.\n• Los fondos seguidos por participaciones valen participaciones × precio de esa fecha.',
            '• Balances of all accounts at the end of the period, converted to the main currency.\n• Assets: current, investment, crypto, other assets and money owed to you. Liabilities: cards, liabilities and money you owe people.\n• Funds tracked by units are worth units × that day’s price.'),
        'netWorth' => _('• Suma de los saldos de todas las cuentas (activos − pasivos) en cada día del periodo.\n• Incluye las revalorizaciones de fondos y cripto, así que sube o baja también con la bolsa.\n• Los préstamos a personas no cambian el patrimonio: el dinero pasa de tu cuenta a «Por cobrar».',
            '• Sum of all account balances (assets − liabilities) on each day of the period.\n• Includes fund and crypto revaluations, so it also moves with the market.\n• Loans to people do not change net worth: money moves from your account to “Receivable”.'),
        'investments' => _('• Cuentas de inversión, cripto y otros activos (no las deudas).\n• Valor: saldo a la fecha final (para los fondos por participaciones, participaciones × precio).\n• Aportado: todo lo que ha entrado menos lo que ha salido (transferencias, saldo inicial, ingresos), sin contar revalorizaciones ni ajustes de saldo.\n• Ganancia = valor − aportado.\n• Anualizada (aproximada): la ganancia repartida en el tiempo medio que ha estado invertido cada euro aportado. Con menos de un mes invertido no se calcula. No es una TIR exacta, pero sirve para comparar cuentas.',
            '• Investment, crypto and other asset accounts (not debts).\n• Value: balance at the end date (units × price for funds tracked by units).\n• Invested: everything that came in minus what went out (transfers, opening balance, income), excluding revaluations and balance adjustments.\n• Gain = value − invested.\n• Annualized (approximate): the gain spread over the average time each invested euro has been in. Not computed with less than a month. Not an exact IRR, but good to compare accounts.'),
        'inflation' => _('• «Lo que has metido»: lo que entra en esas cuentas desde fuera de ellas (ingresos, transferencias desde otras cuentas) menos lo que sale; los intereses, rendimientos y revalorizaciones no cuentan, son ganancia.\n• «Para no perder poder de compra»: cada euro metido, multiplicado por lo que ha subido el IPC desde su mes hasta el final de cada año (hasta hoy en el año en curso).\n• IPC del INE (índice general nacional). Los meses que aún no ha publicado se estiman con la inflación futura elegida en Ajustes → Inflación.\n• «Ahorro e inversión»: cuentas remuneradas, de inversión y de cripto. Con el filtro eliges otras.',
            '• “What you put in”: what enters those accounts from outside them (income, transfers from other accounts) minus what leaves; interest, yields and revaluations do not count, they are gains.\n• “To keep purchasing power”: each euro put in, times how much the CPI has risen from its month to each year end (to today in the current year).\n• CPI from INE (national general index). Months not yet published are estimated with the future inflation chosen in Settings → Inflation.\n• “Savings and investments”: interest-bearing, investment and crypto accounts. Use the filter to pick others.'),
        'interest' => _('• Cuenta los rendimientos de las cuentas remuneradas (los que genera la app) y los ingresos en categorías cuyo nombre contiene interés, rendimiento, dividendo, staking o cashback (o cuya categoría padre lo contiene).\n• Solo los cobrados (pagados); los pendientes de confirmar no.\n• «Al año, a este ritmo» = media mensual × 12.\n• Importes brutos tal como los apuntaste: si tu banco retiene, apunta lo cobrado o configura la retención en la cuenta remunerada.',
            '• Counts yields from savings accounts (generated by the app) and income in categories whose name contains interest, yield, dividend, staking or cashback (or whose parent does).\n• Only received (paid) ones, not pending confirmation.\n• “Per year at this pace” = monthly average × 12.\n• Amounts as recorded: if your bank withholds tax, record the net amount or set withholding on the savings account.'),
        'debt' => _('• Tarjetas y pasivos: saldo en contra de tarjetas de crédito y cuentas de pasivo (préstamos, hipoteca…).\n• A personas: lo que debes en «Por pagar» de Deudas y préstamos.\n• Se dibuja en positivo (lo que debes); bajar es bueno.',
            '• Cards and liabilities: what you owe on credit cards and liability accounts (loans, mortgage…).\n• To people: what you owe in “Payable” under Debts & loans.\n• Drawn as a positive amount (what you owe); going down is good.'),
        'personalDebts' => _('• Solo lo pendiente (las personas con las que estás en paz no salen).\n• Antigüedad: días desde que empezó lo que sigue pendiente (si se saldó y volviste a prestar, cuenta desde el préstamo nuevo).\n• Por antigüedad suma el neto de cada persona en su tramo.\n• Las vencidas (fecha límite pasada) salen en naranja.',
            '• Only what is outstanding (people you are even with are hidden).\n• Age: days since what is still owed started (if it was settled and you lent again, it counts from the new loan).\n• By age adds each person’s net into its bucket.\n• Overdue ones (due date passed) are orange.'),
        'transactions' => _('• Movimientos pagados del periodo agrupados por tipo (gasto, ingreso, transferencia, ajuste, intereses), del más reciente al más antiguo.\n• El filtro limita a las cuentas elegidas.\n• Exportar crea un CSV con «;» y decimales con coma, listo para Excel o Google Sheets.',
            '• Paid transactions in the period grouped by type (expense, income, transfer, adjustment, interest), newest first.\n• The filter limits to the chosen accounts.\n• Export creates a CSV with “;” and decimal commas, ready for Excel or Google Sheets.'),
        'scheduled' => _('• Movimientos programados aún pendientes en el periodo (por defecto, el próximo mes), ordenados por fecha.\n• Incluye los vencidos sin confirmar si caen dentro del periodo.\n• Exportar crea un CSV igual que el de Transacciones.',
            '• Scheduled transactions still pending in the period (next month by default), sorted by date.\n• Includes overdue unconfirmed ones within the period.\n• Export creates a CSV like the Transactions one.'),
        _ => '',
      };

  String get chartRange => _('Periodo de la gráfica', 'Chart period');
  String get trackUnits => _('Seguir por participaciones', 'Track by units');
  String get trackUnitsSub => _('Fondo, ETF o cripto: valor = participaciones × precio', 'Fund, ETF or crypto: value = units × price');
  String get trackUnitsIntro => _(
      'Busca el fondo por su ISIN o su nombre y elige el listado correcto (bolsa y moneda): por ejemplo, el de XETRA en euros si lo '
          'compraste en Trade Republic. La app solo envía lo que buscas. Si no aparece, pon el precio a mano.',
      'Search the fund by ISIN or name and pick the right listing (exchange and currency). The app only sends what you search for. '
          "If it isn't there, enter the price yourself.");
  String get trackUnitsIntroCrypto => _(
      'Busca la moneda (BTC, ETH, USDC…). El precio viene de CoinGecko en la moneda de la cuenta. Elige la correcta: hay muchos tokens '
          'con símbolos parecidos.',
      'Search the coin (BTC, ETH, USDC…). The price comes from CoinGecko in the account currency. Pick the right one: many tokens share symbols.');
  String get cryptoQuery => _('Moneda (BTC, USDC…)', 'Coin (BTC, USDC…)');
  String get pickListing => _('Elige el correcto', 'Pick the right one');
  String get noneOfThese => _('No es ninguno: poner el precio a mano', "None of these: enter the price myself");
  String get qtCrypto => _('Cripto', 'Crypto');
  String get qtFund => _('Fondo', 'Fund');
  String get qtStock => _('Acción', 'Stock');
  String get qtOther => _('Otro', 'Other');
  String get currentUnitsCrypto => _('Cantidad que tienes hoy', 'Amount you hold today');
  String get investedSoFar => _('Aportado en total (opcional)', 'Total invested (optional)');
  String get investedSoFarHint => _('Lo que has metido de tu bolsillo. Si lo dejas vacío, se toma lo ya apuntado o, si no hay nada, el valor de hoy.',
      "What you've put in. Leave empty to use what's already recorded or, if nothing, today's value.");
  String quotedIn(String c) => _('Cotiza en $c · convertido con el cambio del día', 'Quoted in $c · converted at the daily rate');
  String get newSchedule => _('Nuevo', 'New');
  String contributionTo(String f) => _('Aportación a $f', 'Contribution to $f');
  String get contribViaOther => _('A través de otra cuenta', 'Through another account');
  String get contribDirect => _('Directa', 'Direct');
  String contribViaOtherHint(String f) => _(
      'El dinero sale de tu banco hacia otra cuenta (p. ej. el bróker) y desde ahí se compra $f otro día. Se crean dos programados: '
          'el envío y la compra. Entre medias, el dinero se ve en la cuenta intermedia, como en tu bróker.',
      'Money leaves your bank for another account (e.g. your broker) and buys $f on another day. Two schedules are created: '
          'the transfer and the purchase. In between, the money shows in the middle account, like at your broker.');
  String contribDirectHint(String f) => _(
      'El dinero va directo a $f el día de envío. Si tu bróker tarda en invertirlo, indica cuántos días: mientras tanto se ve como '
          '«pendiente de invertir» y las participaciones se compran al precio del día real de compra.',
      'Money goes straight to $f on the transfer day. If your broker takes a few days to invest it, say how many: meanwhile it shows as '
          '"pending investment" and units are bought at the price of the actual purchase day.');
  String get fromAccountLabel => _('Sale de', 'From');
  String get middleAccount => _('Cuenta intermedia (bróker)', 'Middle account (broker)');
  String get amountEachMonth => _('Importe cada mes', 'Amount each month');
  String get sendDay => _('Día de envío', 'Transfer day');
  String get buyDay => _('Día de compra', 'Purchase day');
  String get dayHint => _('Del 1 al 28 (existe todos los meses)', 'From 1 to 28 (exists every month)');
  String get investDelay => _('Días hasta que se invierte', 'Days until invested');
  String get editContribution => _('Aportación programada', 'Scheduled contribution');
  String get arrivalDays => _('Días hábiles hasta que llega', 'Business days until it arrives');
  String get arrivalDaysHint => _('Del banco al bróker (p. ej. 2: sale el 28 y llega el 30)', 'From your bank to your broker (e.g. 2: leaves on the 28th, arrives on the 30th)');
  String get businessDayOpt => _('Si cae en festivo o fin de semana, el siguiente día hábil', 'If it falls on a holiday or weekend, the next business day');
  String get businessDayOptSub => _('Para el día de salida y el de compra', 'For both the transfer day and the purchase day');
  String get nextDates => _('Próximas fechas', 'Next dates');
  String flowDates(String send, String arrive, String buy) => _('Sale el $send · llega el $arrive · se compra el $buy', 'Leaves on $send · arrives on $arrive · bought on $buy');
  String flowDatesDirect(String send, String buy) => _('Sale el $send · se invierte el $buy', 'Leaves on $send · invested on $buy');
  String get deleteContribution => _('Borrar esta aportación', 'Delete this contribution');
  String get deleteContributionQ => _('¿Borrar la aportación programada?', 'Delete the scheduled contribution?');
  String get deleteContributionBody => _('Lo ya apuntado se queda; se quitan las próximas.', 'What is already recorded stays; the upcoming ones are removed.');
  String get onBusinessDays => _('en día hábil', 'on business days');
  String arrivesIn(int d) => _(d == 1 ? 'llega en 1 día hábil' : 'llega en $d días hábiles', d == 1 ? 'arrives in 1 business day' : 'arrives in $d business days');
  String get minFraction => _('Fracción mínima de compra', 'Minimum purchase fraction');
  String get minFractionHint => _('Lo más pequeño que se puede comprar: 1 (enteras), 0,01… Lo que no llega a otra fracción se queda como efectivo.',
      'The smallest amount you can buy: 1 (whole), 0.01… Whatever does not reach another fraction stays as cash.');
  String get minFractionAny => _('Cualquier cantidad', 'Any amount');
  String minFractionValue(String f) => _('De $f en $f', 'In steps of $f');
  String get holidays => _('Días hábiles y festivos', 'Business days and holidays');
  String get holidaysHint => _('Se calculan solos cada año. Si algún día tu banco o tu bróker no abre (o abre en uno de estos), cámbialo aquí.',
      'They are worked out every year. If your bank or broker is closed on another day (or open on one of these), change it here.');
  String get regionMadrid => _('Nacionales y de Madrid', 'Spain and Madrid');
  String get regionSpain => _('Solo nacionales', 'Spain only');
  String get addHoliday => _('Añadir un festivo', 'Add a holiday');
  String get addedByYou => _('Añadido por ti', 'Added by you');
  String get notAHoliday => _('No cuenta como festivo', 'Not counted as a holiday');
  String holidaysRowSub(String region) => _('$region · tocar para verlos o cambiarlos', '$region · tap to see or change them');
  String get investDelayHint => _('0 si se compra el mismo día que llega el dinero', '0 if bought the same day the money arrives');
  String contribSummaryVia(String from, String mid, int send, int buy) =>
      _('Cada mes: el día $send de $from a $mid, y el día $buy se compra.', 'Every month: on day $send from $from to $mid, and on day $buy it is bought.');
  String contribSummaryDirect(String from, int send, int delay) => _(
      'Cada mes, el día $send desde $from${delay > 0 ? '; se invierte $delay días después' : ''}.',
      'Every month on day $send from $from${delay > 0 ? '; invested $delay days later' : ''}.');
  String pendingInvest(String amount, String date) => _('$amount pendientes de invertir · se compran el $date', '$amount pending investment · bought on $date');
  String pendingInvestWaiting(String amount) => _('$amount pendientes de invertir · esperando el precio de compra', '$amount pending investment · waiting for the buy price');
  String investDelayRow(int d) => _(d == 0 ? 'Se invierte el mismo día que llega' : 'Se invierte $d días después de llegar',
      d == 0 ? 'Invested the day it arrives' : 'Invested $d days after it arrives');
  String get stopTrackingQ => _('¿Dejar de seguir por participaciones?', 'Stop tracking by units?');
  String get stopTrackingBody => _('Se quitan las valoraciones calculadas y el precio: el saldo vuelve a ser el de antes de activarlo. '
          'Lo que hayas apuntado tú se queda.',
      "Calculated valuations and prices are removed: the balance goes back to what it was before. What you recorded stays.");
  String get stopTrackingOk => _('Dejar de seguir', 'Stop tracking');
  String get isinOrSymbol => _('ISIN o símbolo', 'ISIN or symbol');
  String get search => _('Buscar', 'Search');
  String get fundNotFound => _('No se ha encontrado el precio. Puedes ponerlo a mano abajo.', 'Price not found. You can enter it below.');
  String otherCurrency(String c) => _('Cotiza en $c: se convierte con el cambio de cada día.', 'Quoted in $c: converted with each day\'s exchange rate.');
  String get fundName => _('Nombre del fondo', 'Fund name');
  String get currentUnits => _('Participaciones que tienes hoy', 'Units you hold today');
  String get pricePerUnit => _('Precio por participación', 'Price per unit');
  String get manualPriceHint => _('El valor liquidativo que ves en tu banco o bróker', 'The NAV shown by your bank or broker');
  String valueWillBe(String v) => _('Valor: $v', 'Value: $v');
  String unitsTimesPrice(String u, String p) => _('$u participaciones × $p', '$u units × $p');
  String unitsNoPrice(String u) => _('$u participaciones · sin precio', '$u units · no price');
  String get priceOf => _('Precio del', 'Price as of');
  String get manualPriceOf => _('Precio manual del', 'Manual price as of');
  String priceOld(int d) => _('hace $d días', '$d days ago');
  String get invested => _('Aportado', 'Invested');
  String get gain => _('Ganancia', 'Gain');
  String get updatePrice => _('Actualizar precio', 'Update price');
  String get setPriceShort => _('Poner precio', 'Set price');
  String setPrice(String n) => _('Precio de $n', 'Price of $n');
  String get priceFetchFailed => _('No se ha podido obtener el precio. Puedes ponerlo a mano.', "Couldn't get the price. You can enter it yourself.");
  String get contributions => _('Aportaciones programadas', 'Scheduled contributions');
  String get noContributions => _('Ninguna todavía.', 'None yet.');
  // Asistente de inversión.
  String get wizTitle => _('Nueva inversión', 'New investment');
  String get wizOpen => _('¿Fondos o una cartera? Te ayudo a montarlo', 'Funds or a portfolio? Let me help you set it up');
  String get wizOpenSub => _('Crea las cuentas enlazadas según cómo lo tienes en tu banco', 'Creates the linked accounts the way your bank has them');
  String get wizQuestion => _('¿Cómo lo tienes?', 'How do you hold it?');
  String get wizBrokerTitle => _('Fondos en un banco o bróker, cada uno por su lado', 'Funds at a bank or broker, each on its own');
  String get wizBrokerSub => _('Con una cuenta de efectivo de donde sale el dinero para comprar. P. ej. MyInvestor, Openbank, Renta 4.',
      'With a cash account the money to buy comes from. E.g. MyInvestor, Openbank, Renta 4.');
  String get wizPortfolioTitle => _('Una cartera que lo reparte sola', 'A portfolio that splits it for you');
  String get wizPortfolioSub => _('Una sola cuenta con su efectivo y varios fondos, y lo que metes se reparte por porcentajes. P. ej. Indexa Capital, Finizens.',
      'One account with its cash and several funds; what you put in is split by percentages. E.g. Indexa Capital, Finizens.');
  String get wizRecommended => _('Lo más habitual', 'The most common');
  String get wizBrokerHint => _(
      'Se crea la cuenta de efectivo del bróker y una cuenta por cada fondo, enlazadas: el dinero pasa de tu banco a la de efectivo y de ahí a cada fondo. Lo que sobra al comprar se queda en la de efectivo.',
      'This creates the broker cash account and one account per fund, linked: money goes from your bank to the cash account and from there to each fund. Leftovers after buying stay in the cash account.');
  String get wizCashStep => _('Cuenta de efectivo del bróker', 'Broker cash account');
  String get wizCashNew => _('Crear una', 'Create one');
  String get wizCashExisting => _('Ya la tengo', 'I already have it');
  String get wizCashName => _('Nombre de la cuenta de efectivo', 'Cash account name');
  String get wizCashReady => _('Cuenta de efectivo', 'Cash account');
  String get wizCashFirst => _('Antes, la cuenta de efectivo.', 'First, the cash account.');
  String get wizRemunerated => _('Es remunerada', 'It pays interest');
  String get wizRemuneratedSub => _('Al terminar te pregunto el interés', 'You will be asked for the rate at the end');
  String get wizFundsStep => _('Tus fondos', 'Your funds');
  String get wizAddFund => _('Añadir fondo', 'Add fund');
  String get wizAddAnotherFund => _('Añadir otro fondo', 'Add another fund');
  String get wizFundPlaceholder => _('Fondo', 'Fund');
  String get wizHasMonthly => _('Con aportación programada', 'With a scheduled contribution');
  String get wizNoMonthly => _('Sin aportación programada', 'No scheduled contribution');
  String get wizDoneStep => _('Listo', 'Done');
  String get wizBrokerDone => _(
      'Cada fondo es una cuenta. Para meter dinero una vez, «Invertir ahora» en el fondo; para cada mes, «Programar aportación».',
      'Each fund is an account. To put money in once, «Invest now» on the fund; for every month, «Schedule a contribution».');
  String get wizFinish => _('Terminar', 'Finish');
  String get wizPortfolioHint => _(
      'Una cuenta con su efectivo y sus fondos. Pasas dinero desde tu banco (p. ej. Cajamar −500 €, cartera +500 € de efectivo) y la cartera compra: efectivo −10 € y fondo +10 €, así que el total de la cartera no cambia al comprar.',
      'One account with its cash and its funds. You move money from your bank (e.g. bank −500 €, portfolio +500 € cash) and the portfolio buys: cash −10 € and fund +10 €, so buying does not change the portfolio total.');
  String get wizPortfolioName => _('Nombre de la cartera', 'Portfolio name');
  String get wizCreatePortfolio => _('Crear la cartera', 'Create the portfolio');
  String get wizPositionsStep => _('Sus fondos', 'Its funds');
  String get wizMoneyStep => _('Cómo entra el dinero', 'How money comes in');
  String get wizPortfolioMoney => _(
      'Con una aportación programada desde tu banco (o una transferencia cuando quieras). Lo que llega se reparte según el porcentaje de cada fondo, que pones en la cartera.',
      'With a scheduled contribution from your bank (or a transfer whenever you like). What arrives is split by each fund\'s percentage, set in the portfolio.');
  String get investNow => _('Invertir ahora', 'Invest now');
  String get investNowHint => _('Una aportación puntual, solo esta vez', 'A one-off contribution, just this once');
  String get cashAccount => _('Cuenta asociada', 'Linked account');
  String get cashAccountHint =>
      _('La de efectivo del bróker (p. ej. MyInvestor): de ahí sale «Invertir ahora» y lo que sobra al comprar se queda ahí',
          'Your broker cash account: «Invest now» takes the money from it, and leftovers after buying stay there');
  String get cashAccountNone => _('Ninguna: tócala para elegirla', 'None: tap to choose one');
  String get noCashAccount => _('Ninguna', 'None');
  String get investNowDate => _('Día de la compra', 'Purchase date');
  String get investNowFailed => _('No se ha podido apuntar. Prueba otra vez.', 'Could not save it. Try again.');
  String investNowDone(String amount) => _('Apuntado: $amount invertidos', 'Saved: $amount invested');
  String get addContribution => _('Programar aportación', 'Schedule a contribution');
  String get addContributionHint => _('Cada mes, directa o a través del bróker', 'Every month, direct or through your broker');
  String fromAccountOnDay(String acc, int day) => _('Desde $acc el día $day', 'From $acc on day $day');
  String get noInvestmentAccounts => _('No tienes cuentas de inversión, cripto ni activos', 'You have no investment, crypto or asset accounts');
  String get contributionWhere => _('¿A qué cuenta aportas?', 'Which account are you contributing to?');
  String get scheduleKindQ => _('¿Qué quieres programar?', 'What do you want to schedule?');
  String get scheduleNormal => _('Movimiento', 'Transaction');
  String get scheduleNormalSub => _('Gasto, ingreso o transferencia que se repite', 'A repeating expense, income or transfer');
  String get scheduleInvest => _('Aportación a inversión', 'Investment contribution');
  String get scheduleInvestSub => _('Cada mes a un fondo o cripto, directa o por el bróker', 'Monthly into a fund or crypto, direct or via your broker');
  String fromAccount(String n) => _('Desde $n', 'From $n');
  String get stopTracking => _('Dejar de seguir por participaciones', 'Stop tracking by units');
  String get changesSaved => _('Cambios guardados', 'Changes saved');
  String get saveChanges => _('Guardar cambios', 'Save changes');
  String get editHint => _('Categoría, importe, cuenta, fecha o nota', 'Category, amount, account, date or note');
  String get cantDeleteLastJar => _('No puedes borrar tu única hucha', 'You can’t delete your only jar');
  String get data => _('Datos', 'Data');
  String get settings => _('Ajustes', 'Settings');
  String get currencies => _('Divisas', 'Currencies');
  String currencyRate(String base, String cur) => _('1 $base = ? $cur', '1 $base = ? $cur');
  String get mainCurrency => _('Moneda principal', 'Main currency');
  String get backup => _('Copia de seguridad', 'Backup');
  String get about => _('Acerca de', 'About');
  String groupLabel(String g) => switch (g) {
        'investment' => groupInvestment,
        'crypto' => groupCrypto,
        'asset' => groupOtherAsset,
        'credit_card' => groupCredit,
        'liability' => groupLiability,
        _ => groupAvailable,
      };
  String get assets => _('Activos', 'Assets');
  String get liabilities => _('Pasivos', 'Liabilities');
  String nAccountsShort(int n) => _(n == 1 ? '1 cuenta' : '$n cuentas', n == 1 ? '1 account' : '$n accounts');
  String get reportsSoon => _('Más informes (periodos, gráficos, comparación, exportar) llegan en la 0.5.',
      'More reports (periods, charts, comparison, export) arrive in 0.5.');

  // 0.4: programados, pendientes, remuneradas
  String get pending => _('Pendiente', 'Pending');
  String get markPaid => _('Pagado', 'Paid');
  String get reschedule => _('Reprogramar', 'Reschedule');
  String get recordIncome => _('Apuntar ingreso', 'Record income');
  String get changeAmount => _('Cambiar importe', 'Change amount');
  String interestOf(String acc) => _('Interés · $acc', 'Interest · $acc');
  String sinceDays(int n) => _(n == 0 ? 'de hoy' : (n == 1 ? 'de ayer' : 'hace $n días'), n == 0 ? 'today' : (n == 1 ? 'yesterday' : '$n days ago'));
  String get whenReceived => _('¿Qué día lo recibiste?', 'When did you receive it?');
  String dueDay(String d) => _('$d — el día que tocaba', '$d — the due date');
  String get recommended => _('recomendado', 'recommended');
  String todayIs(String d) => _('Hoy, $d', 'Today, $d');
  String get otherDay => _('Otro día…', 'Another day…');
  String recorded(String d) => _('Apuntado el $d', 'Recorded on $d');
  String get repeat => _('Repetir', 'Repeat');
  String get noRepeat => _('No repetir', 'Don’t repeat');
  String get everyDay => _('Cada día', 'Every day');
  String get everyWeek => _('Cada semana', 'Every week');
  String get everyMonth => _('Cada mes', 'Every month');
  String get everyYear => _('Cada año', 'Every year');
  String every(int n, String unit) => _('Cada $n $unit', 'Every $n $unit');
  String unitName(String f, int n) => switch (f) {
        'day' => _(n == 1 ? 'día' : 'días', n == 1 ? 'day' : 'days'),
        'week' => _(n == 1 ? 'semana' : 'semanas', n == 1 ? 'week' : 'weeks'),
        'year' => _(n == 1 ? 'año' : 'años', n == 1 ? 'year' : 'years'),
        _ => _(n == 1 ? 'mes' : 'meses', n == 1 ? 'month' : 'months'),
      };
  String freqLabel(String f, int n) => f == 'once'
      ? onceOnly
      : n == 1
          ? switch (f) { 'day' => everyDay, 'week' => everyWeek, 'year' => everyYear, _ => everyMonth }
          : every(n, unitName(f, n));
  String get timeQ => _('Hora', 'Time');
  String get noTimeQ => _('No tiene hora', 'It has no time');
  String get timeNow => _('La hora de ahora', 'The current time');
  String get noTimeNever => _('Sin hora y no volver a preguntar', 'No time, and don’t ask again');
  String get noTimeNeverSub => _('Se puede volver a activar en Ajustes → Al apuntar', 'You can turn it back on in Settings → When entering');
  String get qeAskTimeOpt => _('Preguntar la hora al guardar', 'Ask for the time when saving');
  String get qeAskTimeOptSub => _('Si lo apuntado no tiene hora: la de ahora, elegir una o sin hora', 'If the entry has no time: the current one, pick one or none');
  String get allDay => _('Todo el día', 'All day');
  String get allDaySub => _('Te avisa a la hora de los avisos de ese día', 'Reminds you at the usual reminder time that day');
  String get atTime => _('A una hora', 'At a time');
  String get planTimeQ => _('¿A qué hora?', 'At what time?');
  String get onceOnly => _('Una sola vez', 'Just once');
  String get onceOnlySub => _('Planificado: te avisa a su hora y espera a que lo confirmes (por si cambia el importe)',
      'Planned: reminds you at its time and waits for you to confirm it (in case the amount changes)');
  String get autoPost => _('Apuntar automáticamente', 'Record automatically');
  String get autoPostHint => _('Si no, queda pendiente en Hoy hasta que lo confirmes.', 'Otherwise it waits in Today until you confirm it.');
  String get until => _('Hasta', 'Until');
  String get noEnd => _('Sin fin', 'No end');
  String get scheduled => _('Programado', 'Scheduled');
  String get schedules => _('Programados', 'Scheduled');
  String get noSchedules => _('No tienes movimientos programados. Al apuntar un movimiento, usa «Repetir».',
      'No scheduled transactions. When adding one, use “Repeat”.');
  String nextOn(String d) => _('Próximo: $d', 'Next: $d');
  String get endSchedule => _('Terminar programado', 'End schedule');
  String get endScheduleHint => _('Se quitan las próximas veces; lo ya apuntado se queda.', 'Upcoming ones are removed; past ones stay.');
  String get interestRate => _('Interés', 'Interest rate');
  String get rateApy => _('% TAE anual', '% APY (yearly)');
  String get ratePeriod => _('% por periodo de pago', '% per pay period');
  String get payFrequency => _('Se paga', 'Paid');
  String get daily => _('Cada día', 'Daily');
  String get weekly => _('Cada semana', 'Weekly');
  String get monthly => _('Cada mes', 'Monthly');
  String get quarterly => _('Cada trimestre', 'Quarterly');
  String get yearly => _('Cada año', 'Yearly');
  String get payDay => _('Día de pago', 'Pay day');
  String get compound => _('Interés compuesto', 'Compound interest');
  String get compoundHint => _('El interés cobrado también genera interés.', 'Interest earned also earns interest.');
  String get basis => _('Se calcula sobre', 'Calculated on');
  String get accountSettings => _('Ajustes de la cuenta', 'Account settings');
  String get accruedInterest => _('Interés acumulado', 'Accrued interest');
  String get nextInterest => _('Próximo interés', 'Next interest');
  String get remunerationSection => _('Remuneración', 'Interest');
  String payIn(int days) => days <= 0 ? _('se abona hoy', 'paid today') : days == 1 ? _('se abona mañana', 'paid tomorrow') : _('se abona en $days días', 'paid in $days days');
  String get accrualNet => _('Neto (lo que te llega)', 'Net (what you get)');
  String get accrualGross => _('Bruto', 'Gross');
  String accrualWithholding(String pct) => _('Retención ($pct %)', 'Withholding ($pct %)');
  String get accrualBase => _('Saldo sobre el que se calcula', 'Balance it is calculated on');
  String accrualProgress(int e, int p) => _('$e de $p días del periodo', '$e of $p days of the period');
  String get accrualProjected => _('Estimación del abono completo (neto)', 'Estimated full payment (net)');
  String get accrualNextPay => _('Próximo abono', 'Next payment');
  String accrualWith(String names) => _('Junto con $names', 'Together with $names');
  String accrualVia(String account) => _('Se ingresa en «$account»', 'Paid into “$account”');
  String get byAccount => _('Por cuenta', 'By account');
  String get perMonth => _('al mes', 'a month');
  String get monthLabel => _('Al mes', 'Per month');
  String get yearLabel => _('Al año', 'Per year');
  String get accruedToday => _('Acumulado hasta hoy (neto)', 'Accrued so far (net)');
  String get accruedShort => _('acumulado', 'accrued');
  String get remunerationNote => _('Con la retención ya descontada. La estimación usa los saldos de hoy.',
      "Withholding already taken off. The estimate uses today's balances.");
  String remunerationRowSub(int n, String perMonth) =>
      n == 1 ? _('1 cuenta · ≈ $perMonth al mes', '1 account · ≈ $perMonth a month') : _('$n cuentas · ≈ $perMonth al mes', '$n accounts · ≈ $perMonth a month');
  String paysOn(String date, String when) => _('Se paga el $date · $when', 'Paid on $date · $when');
  String inDays(int d) => d <= 0 ? _('hoy', 'today') : d == 1 ? _('mañana', 'tomorrow') : _('en $d días', 'in $d days');
  String withholdingPct(String p) => _('Retención $p %', 'Withholding $p %');
  String get noWithholding => _('Sin retención', 'No withholding');
  String ratePer(String freq) => switch (freq) {
        'daily' => _('diario', 'daily'),
        'weekly' => _('semanal', 'weekly'),
        'quarterly' => _('trimestral', 'quarterly'),
        'yearly' => _('anual', 'yearly'),
        _ => _('mensual', 'monthly'),
      };
  String get monthlyNetLabel => _('Al mes (neto)', 'Per month (net)');
  String get yearlyNetLabel => _('Al año (neto)', 'Per year (net)');
  String get accrualHint => _('Toca para ver el bruto y la retención', 'Tap to see gross and withholding');
  String get basisAverage => _('Saldo medio del periodo', 'Average balance');
  String get basisEnd => _('Saldo del día de pago', 'Balance on pay day');
  String get withholding => _('Retención', 'Withholding');
  String get cap => _('Límite', 'Cap');
  String get capHint => _('Sin límite', 'No cap');
  String get confirmYields => _('Confirmar cada interés', 'Confirm each payment');
  String get confirmYieldsHint => _('Queda pendiente en Hoy para que lo revises; si no, se apunta solo.',
      'It waits in Today for you to review; otherwise it is recorded automatically.');
  String get removeRemuneration => _('Quitar remuneración', 'Remove interest');
  String remunerationSummary(String rate, String freq) => _('$rate · $freq', '$rate · $freq');

  String get clientApp => _('Cliente', 'Client');
  String get adminApp => _('Admin', 'Admin');

  // ── Promociones de cuentas remuneradas ──
  String get promoQ => _('¿Es una promoción?', 'Is it a promotion?');
  String get promoSub => _('El tipo cambia en una fecha (cuando acaba la promoción)', 'The rate changes on a date (when the promotion ends)');
  String get promoEnds => _('Acaba el', 'Ends on');
  String get promoPickDate => _('Elegir fecha', 'Pick a date');
  String get promoAfterRate => _('Tipo después (%)', 'Rate afterwards (%)');
  String get promoIncomplete => _('Falta cuándo acaba la promoción (o el tipo de después no es un número).',
      'Pick when the promotion ends (or the rate afterwards is not a number).');
  String get promoUnknownHint => _('Si no sabes cuándo acaba, no la marques como promoción y cambia el tipo aquí cuando llegue.',
      'If you do not know when it ends, do not mark it as a promotion and change the rate here when it does.');
  String promoUntil(String date, String rate) => _('hasta el $date, luego $rate %', 'until $date, then $rate %');
  String get editRemuneration => _('Cambiar la remuneración', 'Change interest settings');

  // ── Calculadora de remuneración (SPEC §11.4) ──
  String get calcTitle => _('Calculadora de remuneración', 'Interest calculator');
  String get calcRowSub => _('Cómo crecerá tu dinero y cuánto necesitas para cobrar lo que quieras',
      'How your money will grow and how much you need to earn what you want');
  String get calcSimulate => _('Simular', 'Simulate');
  String get calcEvolution => _('Evolución', 'Growth');
  String get calcGoal => _('Objetivo', 'Goal');
  String get calcAccounts => _('Cuentas en la simulación', 'Accounts in the simulation');
  String get calcAccountsHint => _('Toca una cuenta para cambiar sus datos solo en la simulación (• = cambiada). Tus cuentas no cambian.',
      'Tap an account to change its data for the simulation only (• = changed). Your accounts stay as they are.');
  String get calcNoAccounts => _('No tienes cuentas remuneradas. Añade una cuenta imaginaria para probar.',
      'You have no interest-bearing accounts. Add an imaginary one to try.');
  String get calcAddImaginary => _('Añadir cuenta imaginaria', 'Add imaginary account');
  String get calcImaginary => _('Imaginaria', 'Imaginary');
  String get calcImaginaryNote => _('Solo existe en la simulación', 'Only exists in the simulation');
  String calcTae(String r) => _('$r % TAE', '$r % APY');
  String calcRatePer(String r) => _('$r % por periodo', '$r % per period');
  String calcCapOf(String x) => _('límite $x', 'cap $x');
  String calcWhOf(String p) => _('retención $p %', 'withholding $p %');
  String calcReal(String p) => _('Rentabilidad real $p', 'Real return $p');
  String get calcRealLoses => _(': pierde poder de compra', ': loses purchasing power');
  String calcChangeOn(String month, String rate) => _('Desde $month: $rate %', 'From $month: $rate %');
  String calcEditTitle(String name) => _('Simular · $name', 'Simulate · $name');
  String get calcName => _('Nombre', 'Name');
  String get calcBalance => _('Saldo de partida', 'Starting balance');
  String get calcRate => _('Tipo (%)', 'Rate (%)');
  String get calcCapLabel => _('Límite remunerado (vacío = sin límite)', 'Interest cap (empty = none)');
  String get calcWithholding => _('Retención (%)', 'Withholding (%)');
  String get calcBackToReal => _('Volver a lo real', 'Back to the real data');
  String get calcRemove => _('Quitar', 'Remove');
  String get calcHorizon => _('Plazo', 'Term');
  String calcYears(int n) => n == 1 ? _('1 año', '1 year') : _('$n años', '$n years');
  String get calcMovements => _('Aportaciones y retiradas', 'Contributions and withdrawals');
  String get calcAddMovement => _('Añadir aportación o retirada', 'Add contribution or withdrawal');
  String get calcMovementTitle => _('Aportación o retirada', 'Contribution or withdrawal');
  String get calcAmount => _('Importe', 'Amount');
  String get calcEvery => _('Cada cuánto', 'How often');
  String get calcOnce => _('Una vez', 'Once');
  String get calcMonthly => _('Cada mes', 'Monthly');
  String get calcQuarterly => _('Cada trimestre', 'Quarterly');
  String get calcYearly => _('Cada año', 'Yearly');
  String get calcFromWhere => _('Desde dónde', 'From');
  String get calcToWhere => _('A dónde', 'To');
  String get calcOutside => _('De fuera (nómina…)', 'Outside (salary…)');
  String get calcOutsideTo => _('Fuera (retirada)', 'Out (withdrawal)');
  String get calcStarting => _('Empieza', 'Starts');
  String get calcIncludeScheduled => _('Incluir lo que ya tengo programado', 'Include what I already have scheduled');
  String calcIncludeScheduledSub(int n) => n == 0
      ? _('Ningún programado toca estas cuentas', 'No scheduled item touches these accounts')
      : n == 1
          ? _('1 programado toca estas cuentas', '1 scheduled item touches these accounts')
          : _('$n programados tocan estas cuentas', '$n scheduled items touch these accounts');
  String get calcTodayMoney => _('En dinero de hoy', "In today's money");
  String calcTodayMoneySub(String p) => _('Descuenta la inflación estimada ($p al año)', 'Takes off the estimated inflation ($p a year)');
  String get calcInflationOff => _('Sin datos de inflación: actívalos en Ajustes → Inflación', 'No inflation data: turn it on in Settings → Inflation');
  String get calcFinalBalance => _('Saldo final', 'Final balance');
  String get calcContributed => _('Aportado por ti', 'Contributed by you');
  String get calcNetInterest => _('Intereses netos', 'Net interest');
  String get calcMonthlyAtEnd => _('Interés al mes al final', 'Monthly interest at the end');
  String calcOnTopOf(String x) => _('Lo que se suma a los $x de hoy', 'What adds up to today’s $x');
  String get calcLegendContrib => _('Aportado', 'Contributed');
  String get calcLegendInterest => _('Intereses', 'Interest');
  String get calcLegendNoContrib => _('Sin aportar', 'Without contributions');
  String get calcEndOfTerm => _('Final del plazo', 'End of term');
  String get calcBalanceAtEnd => _('Saldo al final', 'Balance at the end');
  String get calcGrossInterest => _('Interés bruto', 'Gross interest');
  String get calcWithheld => _('Retención', 'Withholding');
  String get calcNetInterestPeriod => _('Interés neto', 'Net interest');
  String get calcNetCum => _('Intereses netos acumulados', 'Net interest so far');
  String calcWarnCap(String name, String cap, String month) =>
      _('«$name» llega a su límite ($cap) en $month: lo que pase de ahí no rinde.', '“$name” reaches its cap ($cap) in $month: anything above it earns nothing.');
  String calcWarnChange(String name, String month, String rate) =>
      _('En $month «$name» pasa al $rate %.', 'In $month “$name” changes to $rate %.');
  String calcWarnShort(String name, String month) =>
      _('En $month «$name» no tenía bastante: se movió lo que había.', 'In $month “$name” did not have enough: what it had was moved.');
  String get calcMonthCol => _('Mes', 'Month');
  String get calcExport => _('Exportar la tabla mes a mes (CSV)', 'Export the monthly table (CSV)');
  String get calcHowTitle => _('Cómo se calcula', 'How it is calculated');
  String get calcHowText => _(
      'Cada mes rinde el saldo de cada cuenta hasta su límite, con su tipo pasado a un mes (con TAE, (1 + tipo)^(1/12) − 1). '
          'Se quita la retención y el interés neto se ingresa en la cuenta el mes que toca pagarlo (cada mes, trimestre o año), '
          'como hace la app con los abonos de verdad. Después se aplican las aportaciones y retiradas del mes. Es una estimación: '
          'el banco calcula por días y puede dar unos céntimos distintos. No incluye la declaración de la renta, comisiones ni cambios '
          'de tipo que no hayas puesto.',
      'Each month every account earns on its balance up to its cap, at its rate turned into a monthly one (with APY, (1 + rate)^(1/12) − 1). '
          'Withholding is taken off and the net interest is paid into the account in its payment month (monthly, quarterly or yearly), '
          'as the app does with real payments. Then the month’s contributions and withdrawals are applied. It is an estimate: banks '
          'count days and may differ by a few cents. It does not include income tax, fees or rate changes you have not entered.');
  String get calcWant => _('Quiero cobrar', 'I want to earn');
  String get calcPerYear => _('al año', 'a year');
  String get calcNetOpt => _('neto', 'net');
  String get calcGrossOpt => _('bruto', 'gross');
  String get calcNeedTotal => _('Necesitas en total', 'You need in total');
  String get calcMaxReach => _('Con estas cuentas como mucho llegas a', 'With these accounts you reach at most');
  String calcMissing(String x, String today) => _('Te faltan $x (hoy tienes $today)', 'You are $x short (today you have $today)');
  String calcAlready(String today) => _('Ya lo tienes: hoy tienes $today', 'You already have it: $today today');
  String get calcLimitsNote => _('Los límites remunerados no dan para más. Añade una cuenta imaginaria.', 'The interest caps do not allow more. Add an imaginary account.');
  String get calcAllocTitle => _('Cuánto en cada cuenta (primero la que más paga)', 'How much in each account (best rate first)');
  String calcTodayIs(String x) => _('hoy $x', 'today $x');
  String calcMissingShort(String x) => _('faltan $x', '$x short');
  String calcSpare(String x) => _('sobran $x', '$x spare');
  String get calcHaveIt => _('ya lo tienes', 'you have it');
  String get calcWithMoneyToday => _('Con el dinero que ya tienes', 'With the money you already have');
  String calcMove(String from, String to) => _('De «$from» a «$to»', 'From “$from” to “$to”');
  String calcGain(String x) => _('Cobrarías $x netos más al mes', 'You would earn $x more net a month');
  String get calcWellSpread => _('Tu dinero ya está bien repartido', 'Your money is already well spread');
  String get calcIfSave => _('Si ahorro cada mes', 'If I save each month');
  String calcReachIn(int y, int m, String date) => _('Lo alcanzas en $y ${y == 1 ? 'año' : 'años'} y $m ${m == 1 ? 'mes' : 'meses'} ($date).',
      'You get there in $y ${y == 1 ? 'year' : 'years'} and $m ${m == 1 ? 'month' : 'months'} ($date).');
  String get calcReachNow => _('Ya lo tienes con lo que hay hoy (bien repartido).', 'You already have it with today’s money (well spread).');
  String get calcReachNever => _('A ese ritmo, más de 50 años.', 'At that pace, more than 50 years.');
  String get calcReachNoLimit => _('Con los límites de estas cuentas no se llega.', 'The caps of these accounts do not reach it.');
  String get calcReachNote => _('Contando los intereses que vas cobrando, con el tipo de hoy de cada cuenta.', 'Counting the interest you earn on the way, at today’s rate of each account.');
  String calcPromoWarn(String name, String month, String rate, String need) =>
      _('«$name» pasa al $rate % en $month: entonces necesitarías $need en total.', '“$name” changes to $rate % in $month: then you would need $need in total.');

  // ── Inflación (SPEC §11.5) ──
  String get inflTitle => _('Inflación', 'Inflation');
  String get inflIntro => _('El IPC oficial de España (INE), mes a mes. Se usa en la calculadora de remuneración («en dinero de hoy», rentabilidad real) y en el informe «Tu dinero frente a la inflación».',
      'Spain’s official CPI (INE), month by month. Used in the interest calculator (“in today’s money”, real return) and in the “Your money vs inflation” report.');
  String get inflSourceTitle => _('De dónde salen los datos', 'Where the data comes from');
  String get inflAuto => _('Automático', 'Automatic');
  String get inflAutoSub => _('Tu servidor si estás conectado a uno; si no, este dispositivo.', 'Your server if you are connected to one; otherwise this device.');
  String get inflServer => _('Mi servidor', 'My server');
  String get inflServerSub => _('Tu servidor la pide al INE cuando toca (unas pocas veces al mes) y te la pasa al sincronizar. El móvil no habla con nadie más.',
      'Your server asks INE when due (a few times a month) and passes it on when you sync. Your phone talks to no one else.');
  String get inflDevice => _('Este dispositivo', 'This device');
  String get inflDeviceSub => _('Sin servidor: la app la pide al INE por su cuenta, como mucho unas pocas veces al mes.',
      'Without a server: the app asks INE itself, a few times a month at most.');
  String get inflOff => _('Desactivada', 'Off');
  String get inflOffSub => _('Sin datos de inflación: la calculadora no ofrece «en dinero de hoy» ni la rentabilidad real, y el informe no sale.',
      'No inflation data: the calculator has no “today’s money” or real return, and the report is hidden.');
  String inflUpdated(String src, String date, String last) => _('De $src el $date · último mes: $last', 'From $src on $date · last month: $last');
  String inflBundled(String last) => _('Los que vienen con la app · último mes: $last', 'The ones that come with the app · last month: $last');
  String get inflSrcServer => _('tu servidor', 'your server');
  String get inflSrcDevice => _('este dispositivo', 'this device');
  String get inflUpdateNow => _('Actualizar ahora', 'Update now');
  String get inflNoServer => _('No estás conectado a un servidor', 'You are not connected to a server');
  String get inflError => _('No se pudieron traer datos nuevos; se sigue con los que hay.', 'Could not get new data; the current ones are kept.');
  String get inflServerOld => _('Tu servidor no da la inflación: actualízalo (desde la 0.9.16 la da).',
      'Your server does not provide inflation: update it (it does from 0.9.16).');
  String get inflServerOldAuto => _('Tu servidor no da la inflación (actualízalo a la 0.9.16 o posterior); mientras, la pide este dispositivo.',
      'Your server does not provide inflation (update it to 0.9.16 or later); meanwhile this device asks for it.');
  String get inflFutureTitle => _('Inflación futura (estimación)', 'Future inflation (estimate)');
  String get inflFutureIntro => _('Nadie publica la inflación futura de forma fija, así que se calcula con los propios datos del IPC y se actualiza sola cuando llegan meses nuevos.',
      'Nobody publishes future inflation as a fixed figure, so it is worked out from the CPI data itself and updates on its own as new months arrive.');
  String get inflLast12 => _('Media de los últimos 12 meses', 'Average of the last 12 months');
  String get inflLast60 => _('Media de los últimos 5 años', 'Average of the last 5 years');
  String get inflFixed => _('Un valor fijo que pongo yo', 'A fixed value I choose');
  String get inflLastMonths => _('Últimos 12 meses (variación anual)', 'Last 12 months (yearly change)');
  String get inflSourceNote => _('Fuente: INE, índice general nacional. Solo se pide esa serie pública: no se envía nada tuyo.',
      'Source: INE, national general index. Only that public series is requested: nothing of yours is sent.');
  String get inflWebNote => _('En el navegador los datos llegan siempre de tu servidor.', 'In the browser the data always comes from your server.');
  String get rInflation => _('Tu dinero frente a la inflación', 'Your money vs inflation');
  String get inflScopeSavings => _('Ahorro e inversión', 'Savings and investments');
  String get inflScopeAll => _('Todas las cuentas', 'All accounts');
  String get inflScopePick => _('Elijo cuentas…', 'Pick accounts…');
  String get inflBeat => _('Le ganas a la inflación por', 'You beat inflation by');
  String get inflLost => _('La inflación te ha comido', 'Inflation has eaten');
  String inflExplain(String put, String value, String need) => _(
      'Has metido $put. Vale $value. Para comprar lo mismo que con lo que metiste, debería valer $need.',
      'You put in $put. It is worth $value. To buy the same as with what you put in, it should be worth $need.');
  String get inflPut => _('Lo que has metido', 'What you put in');
  String get inflValue => _('Lo que vale', 'What it is worth');
  String get inflNeed => _('Para no perder poder de compra', 'To keep purchasing power');
  String get inflNominal => _('Ganancia nominal', 'Nominal gain');
  String get inflRealGain => _('Ganancia real', 'Real gain');
  String get inflHow => _(
      '«Lo que has metido» suma lo que entra en esas cuentas desde otras partes (ingresos, transferencias de otras cuentas) menos lo que sale; '
          'los intereses y las revalorizaciones no cuentan, son ganancia. «Lo que vale» es su saldo a final de cada año (el de hoy en el año en curso). '
          '«Para no perder poder de compra» lleva cada euro metido hasta hoy con el IPC de cada mes.',
      '“What you put in” adds what enters those accounts from elsewhere (income, transfers from other accounts) minus what leaves; '
          'interest and revaluations do not count, they are gains. “What it is worth” is their balance at each year end (today’s for the current year). '
          '“To keep purchasing power” carries each euro put in up to today with the CPI of each month.');
  String get inflReportOff => _('Activa la inflación en Ajustes → Inflación para ver este informe.', 'Turn inflation on in Settings → Inflation to see this report.');
  String get inflNoAccounts => _('No hay cuentas de ahorro ni de inversión: elige cuentas.', 'There are no savings or investment accounts: pick some.');

  /// «ene 27» / «Jan 27» (mes corto y año en dos cifras).
  String monthShortYear(DateTime d) {
    const es = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${(_en ? en : es)[d.month - 1]} ${(d.year % 100).toString().padLeft(2, '0')}';
  }

  /// «ene» / «Jan».
  String monthAbbr(DateTime d) => (_en
      ? const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
      : const ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'])[d.month - 1];
  List<String> get weekdayNames => _en
      ? const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
      : const ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];

  // Categorías
  String get categories => _('Categorías', 'Categories');
  String get expensesTab => _('Gastos', 'Expenses');
  String get incomeTab => _('Ingresos', 'Income');
  String get editCategory => _('Editar categoría', 'Edit category');
  String get icon => _('Icono', 'Icon');
  String get color => _('Color', 'Color');
  String get parentCategory => _('Dentro de', 'Inside');
  String get topLevel => _('Categoría principal', 'Main category');
  String get archive => _('Archivar', 'Archive');
  String get archiveHint => _('No sale al apuntar, pero conserva sus movimientos.', 'Hidden when adding, keeps its history.');
  String get archived => _('Archivada', 'Archived');
  String get deleteCategory => _('Borrar categoría', 'Delete category');
  String get moveMovementsTo => _('¿A qué categoría pasan sus movimientos?', 'Move its transactions to which category?');
  String deleteCategoryQ(String n, int count) => _(
      '«$n» se borrará${count > 0 ? ' y sus $count movimientos pasarán a la categoría que elijas' : ''}.',
      '"$n" will be deleted${count > 0 ? ' and its $count transactions will move to the category you choose' : ''}.');
  String nMovementsShort(int n) => _(n == 1 ? '1 movimiento' : '$n movimientos', n == 1 ? '1 transaction' : '$n transactions');
  String get addSubcategory => _('Añadir subcategoría', 'Add subcategory');
  String get chooseIcon => _('Elegir icono', 'Choose icon');
  String get searchIcons => _('Buscar icono (p. ej. gasolina, gym)', 'Search icon (e.g. fuel, gym)');
  String get longPressToEdit => _('Mantén pulsada una categoría para editarla', 'Long-press a category to edit it');

  // 0.5: informes
  String get rIncomeExpense => _('Ingresos/gastos', 'Income/expenses');
  String get rAssetsLiabilities => _('Activos/pasivos', 'Assets/liabilities');
  String get rCashFlow => _('Flujo de caja', 'Cash flow');
  String get rProjected => _('Saldo proyectado', 'Projected balance');
  String get rDebt => _('Saldo de deuda', 'Debt balance');
  String get rNetWorth => _('Activo neto', 'Net worth');
  String get rTransactions => _('Transacciones', 'Transactions');
  String get rScheduled => _('Transacciones programadas', 'Scheduled transactions');
  String get rComparison => _('Comparación de ingresos/gastos', 'Income/expense comparison');
  String get start => _('Desde', 'From');
  String get end => _('Hasta', 'To');
  String get pThisMonth => _('Este mes', 'This month');
  String get pLastMonth => _('Mes anterior', 'Last month');
  String get pThisQuarter => _('Este trimestre', 'This quarter');
  String get pThisYear => _('Este año', 'This year');
  String get pLastYear => _('Año anterior', 'Last year');
  String get pLast12 => _('Últimos 12 meses', 'Last 12 months');
  String get pAll => _('Todo', 'All time');
  String get pNext6 => _('Próximos 6 meses', 'Next 6 months');
  String get periodPresets => _('Periodo', 'Period');
  String get filter => _('Filtrar', 'Filter');
  String get allAccounts => _('Todas las cuentas', 'All accounts');
  String nSelected(int n) => _('$n seleccionadas', '$n selected');
  String get changeView => _('Cambiar vista', 'Change view');
  String get profit => _('BENEFICIO', 'PROFIT');
  String get loss => _('PÉRDIDA', 'LOSS');
  String get category => _('Categoría', 'Category');
  String get amount => _('Cantidad', 'Amount');
  String get difference => _('Diferencia', 'Difference');
  String vsPeriod(String a, String b) => _('vs. $a – $b', 'vs. $a – $b');
  String get export => _('Exportar CSV', 'Export CSV');
  String get noData => _('No hay datos en este periodo.', 'No data in this period.');
  String get date_ => _('Fecha', 'Date');
  String get expenseOne => _('Gasto', 'Expense');
  String get tapForDetail => _('Toca una categoría para ver el detalle', 'Tap a category for details');

  // 0.5: presupuesto
  String get budget => _('Presupuesto', 'Budget');
  String get editBudget => _('Editar presupuesto', 'Edit budget');
  String get budgetEmpty => _('Aún no tienes presupuesto. Pulsa «Editar» y pon un límite mensual a las categorías que quieras controlar.',
      'No budget yet. Tap “Edit” and set a monthly limit for the categories you want to track.');
  String budgetOf(String n) => _('Límite mensual · $n', 'Monthly limit · $n');
  String get noLimit => _('Sin límite', 'No limit');
  String get rolloverLabel => _('Arrastrar lo que sobra o falta', 'Carry over leftover/overspend');
  String get rolloverHint => _('Lo no gastado (o lo excedido) se suma al mes siguiente.', 'What’s left (or overspent) is added to next month.');
  String get spentOf => _('gastado de', 'spent of');
  String leftAmount(String a) => _('Quedan $a', '$a left');
  String overAmount(String a) => _('Te pasas $a', '$a over');
  String get totalBudget => _('TOTAL', 'TOTAL');

  // Importar
  String get importMoneyPro => _('Importar desde Money Pro', 'Import from Money Pro');
  String get importMoneyProSub => _('Copia de seguridad .back', 'Backup file (.back)');
  String get importIntro => _(
      'En Money Pro: Más → Copia de seguridad → Añadir. Luego desliza la copia a la izquierda → Exportar, y guárdala en el móvil.',
      'In Money Pro: More → Backup → Add. Then swipe the backup left → Export and save it on your phone.');
  String get pickBackFile => _('Elegir archivo .back', 'Choose .back file');
  String get reading => _('Leyendo la copia…', 'Reading backup…');
  String get importing => _('Importando…', 'Importing…');
  String get notABackup => _('Ese archivo no es una copia de Money Pro (.back).', 'That file is not a Money Pro backup (.back).');
  String get willImport => _('Se importará', 'Will import');
  String nAccounts(int n) => _('$n cuentas', '$n accounts');
  String nCategories(int n, int unused) =>
      _('$n categorías ($unused sin usar)', '$n categories ($unused unused)');
  String nMovements(int n) => _(n == 1 ? '1 movimiento' : '$n movimientos', n == 1 ? '1 transaction' : '$n transactions');
  String period(String a, String b) => _('del $a al $b', 'from $a to $b');
  String nPhotos(int n) => _('$n fotos de tickets (aún no se importan)', '$n receipt photos (not imported yet)');
  String nUnsupported(int n) => _('$n movimientos de tipos aún no soportados', '$n transactions of unsupported types');
  String get skipUnused => _('No importar categorías sin usar', 'Skip unused categories');
  String get intoNewJar => _('Se crea una hucha nueva: tus datos actuales no se tocan.', 'A new jar is created: your current data is untouched.');
  String get doImport => _('Importar', 'Import');
  String get importDone => _('Importación terminada', 'Import finished');
  String importedSummary(int a, int c, int t) =>
      _('$a cuentas, $c categorías y $t movimientos.', '$a accounts, $c categories and $t transactions.');
  String get balancesOk => _('Todos los saldos cuadran con Money Pro.', 'All balances match Money Pro.');
  String get balancesDiffer => _('Estas cuentas no cuadran con el saldo que tenía Money Pro:',
      'These accounts do not match the balance Money Pro had:');
  String get balancesDifferHint => _(
      'Los movimientos se han importado tal cual. Si el saldo bueno es el de Money Pro, ajústalo: se crea un ajuste con fecha de hoy.',
      'Transactions were imported as they are. If Money Pro’s balance is the right one, adjust: a balance adjustment dated today is added.');
  String get adjustToMoneyPro => _('Ajustar a los saldos de Money Pro', 'Adjust to Money Pro balances');
  String get adjusted => _('Saldos ajustados', 'Balances adjusted');
  String get goToJar => _('Ver la hucha importada', 'Open imported jar');
  String get done => _('Hecho', 'Done');

  String accentName(String key) => switch (key) {
        'green' => _('Verde', 'Green'),
        'blue' => _('Azul', 'Blue'),
        'violet' => _('Violeta', 'Violet'),
        'pink' => _('Rosa', 'Pink'),
        'amber' => _('Ámbar', 'Amber'),
        'coral' => _('Coral', 'Coral'),
        'white' => _('Blanco', 'White'),
        _ => _('Sistema', 'System'),
      };

  /// «Martes 17» (o «Hoy · miércoles 9»…). Con [withMonth], también el mes (y el año si no es el actual):
  /// «Martes 17 de diciembre», «Tuesday, December 17».
  String dayLabel(DateTime d, DateTime today, {bool withMonth = false}) {
    final diff = DateTime(today.year, today.month, today.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    final wd = _en
        ? const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][d.weekday - 1]
        : const ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'][d.weekday - 1];
    const esM = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
    const enM = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    final year = d.year != today.year ? (_en ? ', ${d.year}' : ' de ${d.year}') : '';
    final day = !withMonth ? '${d.day}' : (_en ? '${enM[d.month - 1]} ${d.day}$year' : '${d.day} de ${esM[d.month - 1]}$year');
    final wdDay = _en && withMonth ? '$wd, $day' : '$wd $day';
    if (diff == 0) return _('Hoy · $wdDay', 'Today · $wdDay');
    if (diff == 1) return _('Ayer · $wdDay', 'Yesterday · $wdDay');
    if (diff < 0) return _('Próximo · $wdDay', 'Upcoming · $wdDay');
    return _en ? wdDay : '${wdDay[0].toUpperCase()}${wdDay.substring(1)}';
  }

  String monthYear(DateTime d) {
    const es = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre',
      'Noviembre', 'Diciembre'];
    const en = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
      'November', 'December'];
    return '${(_en ? en : es)[d.month - 1]} ${d.year}';
  }

  /// «lun 28 dic» / «Mon, Dec 28».
  String weekdayShortDate(DateTime d) {
    final wd = _en ? const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1] : const ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'][d.weekday - 1];
    return _en ? '$wd, ${shortDate(d)}' : '$wd ${shortDate(d)}';
  }

  String shortDate(DateTime d) {
    const es = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return _en ? '${en[d.month - 1]} ${d.day}' : '${d.day} ${es[d.month - 1]}';
  }
}

extension SContext on BuildContext {
  S get s => S.of(this);
}
