import 'package:material_ui/material_ui.dart';

/// Textos de los tutoriales (introducción y guías de Más → Tutoriales), en español e inglés.
class TutS {
  final String lang;
  const TutS(this.lang);

  bool get _en => lang == 'en';
  String _(String es, String en) => _en ? en : es;

  static TutS of(BuildContext context) => TutS(Localizations.localeOf(context).languageCode);

  // Controles
  String get skip => _('Saltar', 'Skip');
  String get next => _('Siguiente', 'Next');
  String get back => _('Atrás', 'Back');
  String get start => _('Empezar', 'Get started');
  String get done => _('Listo', 'Done');
  String get later => _('Luego', 'Later');
  String get tryIt => _('Probarlo ahora', 'Try it now');
  String stepOf(int i, int n) => _('Paso $i de $n', 'Step $i of $n');

  // Más → Tutoriales
  String get tutorials => _('Tutoriales', 'Tutorials');
  String get tutorialsSub => _('Guías paso a paso de cada función', 'Step-by-step guides for every feature');
  String get introTitle => _('Introducción', 'Introduction');
  String get introSub => _('Lo principal en un minuto', 'The essentials in a minute');
  String get guides => _('Guías', 'Guides');
  String stepsCount(int n) => _('$n pasos', '$n steps');

  // ───────────── Introducción ─────────────
  String get welcomeTitle => _('Bienvenido a TupuCash', 'Welcome to TupuCash');
  String get welcomeBody => _(
      'Tus cuentas, tus gastos y tus ahorros en un solo sitio. Todo se guarda en este móvil: sin cuentas de usuario y sin nube.',
      'Your accounts, spending and savings in one place. Everything stays on this phone: no sign-up and no cloud.');

  String get jarsTitle => _('Huchas', 'Jars');
  String get jarsBody => _(
      'Una hucha es un conjunto de cuentas, categorías y presupuestos: personal, pareja, negocio… Cada una tiene su color, y la app se pinta con él mientras la usas. Se cambia tocando su nombre arriba.',
      'A jar is a set of accounts, categories and budgets: personal, couple, business… Each one has its own colour, and the app takes it on while you use it. Switch by tapping its name at the top.');
  String get jarPersonal => _('Personal', 'Personal');
  String get jarCouple => _('Pareja', 'Couple');
  String get jarBusiness => _('Negocio', 'Business');

  String get accountsTitle => _('Tus cuentas', 'Your accounts');
  String get accountsBody => _(
      'Ya tienes «Efectivo» y «Banco». Crea las tuyas con el saldo que tienen hoy, o trae tus datos de Money Pro, Monefy, Bluecoins o un CSV del banco. También puedes dejarlo para luego.',
      'You already have “Cash” and “Bank”. Add yours with today’s balance, or bring your data from Money Pro, Monefy, Bluecoins or a bank CSV. You can also leave it for later.');
  String get createAccount => _('Crear cuenta', 'Add account');
  String get importData => _('Importar datos', 'Import data');

  String get entryTitle => _('Apuntar es rápido', 'Logging is quick');
  String get entryBody => _(
      'Toca el botón + y escribe el importe: el teclado también suma y resta (12+3,5). Elige gasto, ingreso o transferencia, toca la categoría y listo.',
      'Tap + and type the amount: the keypad also adds and subtracts (12+3.5). Pick expense, income or transfer, tap the category and you’re done.');

  String get tabsTitle => _('Las pestañas', 'The tabs');
  String get tabsBody => _('Abajo tienes todo a mano:', 'Everything is at hand at the bottom:');
  String get tabToday => _('Lo de hoy, lo pendiente y los últimos movimientos.', 'Today, what’s pending and your latest activity.');
  String get tabBalance => _('Saldo de cada cuenta y tu patrimonio.', 'Every account balance and your net worth.');
  String get tabBudget => _('Cuánto te queda este mes en cada categoría.', 'How much is left this month in each category.');
  String get tabReports => _('Gráficas e informes para entender tu dinero.', 'Charts and reports to understand your money.');
  String get tabMore => _('Ajustes, copias, importar y estas guías.', 'Settings, backups, import and these guides.');

  String get remindTitle => _('Programados y avisos', 'Schedules and reminders');
  String get remindBody => _(
      'Recibos, nómina o los intereses de una cuenta remunerada se apuntan solos. Te avisamos el mismo día, a la hora que pongas, y desde el aviso puedes marcarlo como pagado.',
      'Bills, salary or interest from a savings account are logged on their own. You get a reminder on the day, at the time you choose, and can mark it paid right from it.');
  String get enableReminders => _('Activar avisos', 'Turn on reminders');
  String get remindersOn => _('Avisos activados', 'Reminders on');
  String get sampleRent => _('Alquiler', 'Rent');
  String get sampleToday => _('Hoy', 'Today');
  String get samplePaid => _('Pagado', 'Paid');
  String get sampleTomorrow => _('Mañana', 'Tomorrow');

  String get protectTitle => _('Protege tus datos', 'Protect your data');
  String get protectBody => _(
      'Como todo está en tu móvil, conviene tener copia: la app hace una cada 12 horas y puede guardar otra en Google Drive. Puedes bloquearla con PIN o huella, y el ojo oculta los importes si alguien mira.',
      'As everything lives on your phone, keep a backup: the app makes one every 12 hours and can save another to Google Drive. You can lock it with a PIN or fingerprint, and the eye hides amounts if someone is looking.');
  String get protectBackup => _('Copia automática', 'Automatic backup');
  String get protectLock => _('Bloqueo con PIN o huella', 'PIN or fingerprint lock');
  String get protectPrivacy => _('Modo privado', 'Privacy mode');
  String get setUpBackup => _('Copias', 'Backups');
  String get setUpLock => _('Poner PIN', 'Set a PIN');

  // ───────────── Guías ─────────────
  String get gEntry => _('Apuntar movimientos', 'Logging transactions');
  String get gEntrySub => _('Importes, categorías, detalles y repartos', 'Amounts, categories, details and splits');
  String get gEntry1T => _('El botón +', 'The + button');
  String get gEntry1 => _(
      'En Hoy, el + abre la entrada rápida. Arriba eliges gasto, ingreso, transferencia o deuda (o deslizas a los lados para cambiar). La cuenta es la de la categoría o, si no tiene, la predeterminada de la hucha (Ajustes → Al apuntar).',
      'On Today, + opens quick entry. At the top pick expense, income, transfer or debt (or swipe sideways to switch). The account is the category’s or, if it has none, the jar’s default account (Settings → When adding).');
  String get gEntry2T => _('Importe con cuentas', 'Amounts with maths');
  String get gEntry2 => _(
      'El teclado hace cuentas: 12,50+3,20 o 40/2. El resultado es lo que se guarda.',
      'The keypad does maths: 12.50+3.20 or 40/2. The result is what gets saved.');
  String get gEntry3T => _('Categoría y subcategoría', 'Category and subcategory');
  String get gEntry3 => _(
      'Toca una categoría para guardar. Si tiene subcategorías, eliges una (Comida → Supermercado) o la general. Mantenla pulsada para cambiarle el nombre, el icono o el color.',
      'Tap a category to save. If it has subcategories, pick one (Food → Groceries) or the general one. Long-press it to change its name, icon or colour.');
  String get gEntry4T => _('Fecha, nota y detalles', 'Date, note and details');
  String get gEntry4 => _(
      'Las fichas de debajo cambian la fecha, añaden una nota o abren los detalles: comercio, etiquetas y la foto del ticket.',
      'The chips below change the date, add a note or open the details: payee, tags and a photo of the receipt.');
  String get gEntry5T => _('Dividir un gasto', 'Splitting an expense');
  String get gEntry5 => _(
      '«Dividir» reparte un mismo pago entre varias categorías (por ejemplo, la compra entre Comida y Casa). La primera se queda con lo que falte.',
      '“Split” divides one payment between several categories (for example, shopping between Food and Home). The first one gets whatever is left.');
  String get gEntry7T => _('Dejarlo a medias', 'Leaving it half done');
  String get gEntry7 => _(
      'Desliza hacia abajo (o pulsa atrás) y lo que llevabas escrito queda como borrador: una barra rojiza encima de la navegación. Tócala para seguir o usa la ✕ para descartarlo. Se puede desactivar en Ajustes → Al apuntar.',
      'Swipe down (or press back) and whatever you typed is kept as a draft: a reddish bar above the navigation. Tap it to carry on or use ✕ to discard it. You can turn it off in Settings → When adding.');
  String get gEntry6T => _('Editar o borrar', 'Edit or delete');
  String get gEntry6 => _(
      'Toca un movimiento para editarlo, duplicarlo o borrarlo. Lo borrado va a la Papelera 30 días por si te arrepientes.',
      'Tap a transaction to edit, duplicate or delete it. Deleted items stay in the Trash for 30 days in case you change your mind.');

  String get gSched => _('Programados y avisos', 'Schedules and reminders');
  String get gSchedSub => _('Recibos, nómina, hora y notificaciones', 'Bills, salary, time and notifications');
  String get gSched1T => _('Crear un programado', 'Create a schedule');
  String get gSched1 => _(
      'Al apuntar, toca «Repetir» y elige cada cuánto. También desde Más → Programados → Nuevo.',
      'When logging, tap “Repeat” and choose how often. Or from More → Schedules → New.');
  String get gSched2T => _('Con hora', 'With a time');
  String get gSched2 => _(
      'En «Repetir» puedes ponerle hora. El aviso saldrá justo a esa hora el día que toque.',
      'In “Repeat” you can give it a time. The reminder goes off right at that time on the day.');
  String get gSched3T => _('Automático o pendiente', 'Automatic or pending');
  String get gSched3 => _(
      'Si es automático, se apunta solo al llegar la fecha. Si no, queda pendiente en Hoy hasta que lo confirmes (por si el importe cambia).',
      'If automatic, it is logged by itself on the date. Otherwise it waits in Today until you confirm it (in case the amount changes).');
  String get gSched4T => _('Avisos por tipo', 'Reminders by type');
  String get gSched4 => _(
      'En Más → Avisos ajustas por separado los gastos, ingresos, transferencias, intereses y deudas: si avisar, cuántos días antes y a qué hora.',
      'In More → Reminders you set expenses, income, transfers, interest and debts separately: whether to remind, how many days before and at what time.');
  String get gSched5T => _('Desde la notificación', 'From the notification');
  String get gSched5 => _(
      '«Pagado» lo apunta hoy sin abrir la app; «Mañana» lo deja para el día siguiente.',
      '“Paid” logs it today without opening the app; “Tomorrow” moves it to the next day.');
  String get openSchedules => _('Abrir Programados', 'Open Schedules');
  String get openReminders => _('Abrir Avisos', 'Open Reminders');

  String get gBudget => _('Presupuesto', 'Budget');
  String get gBudgetSub => _('Límites por categoría y cómo vas', 'Limits per category and how you’re doing');
  String get gBudget1T => _('Qué es', 'What it is');
  String get gBudget1 => _(
      'Un límite mensual por categoría. La barra te dice cuánto llevas y cuánto te queda.',
      'A monthly limit per category. The bar shows what you’ve spent and what’s left.');
  String get gBudget2T => _('Ponerlo', 'Setting it');
  String get gBudget2 => _(
      'En la pestaña Presupuesto pulsa «Editar» y pon un límite mensual a las categorías que quieras controlar.',
      'In the Budget tab tap “Edit” and set a monthly limit for the categories you want to keep an eye on.');
  String get gBudget3T => _('Si te pasas', 'If you overspend');
  String get gBudget3 => _(
      'La barra cambia de color y se ve cuánto te has pasado. Arriba, el resumen compara lo que entra con lo que sale.',
      'The bar changes colour and shows how much you went over. At the top, the summary compares money in with money out.');
  String get openBudget => _('Ir a Presupuesto', 'Go to Budget');

  String get gReports => _('Informes', 'Reports');
  String get gReportsSub => _('Gráficas, periodos y exportar', 'Charts, periods and export');
  String get gReports1T => _('Elegir informe', 'Pick a report');
  String get gReports1 => _(
      'Hay informes de gastos por categoría, evolución, flujo de caja, ahorro, inversiones, intereses, deudas y más.',
      'There are reports on spending by category, trends, cash flow, savings, investments, interest, debts and more.');
  String get gReports2T => _('El «?» de cada informe', 'The “?” on each report');
  String get gReports2 => _(
      'Explica qué muestra y cómo leerlo; «Más información» da el detalle técnico.',
      'It explains what it shows and how to read it; “More info” gives the technical detail.');
  String get gReports3T => _('Periodo y exportar', 'Period and export');
  String get gReports3 => _(
      'Cambia el periodo arriba y exporta a PDF, CSV o QIF desde el menú del informe.',
      'Change the period at the top and export to PDF, CSV or QIF from the report menu.');
  String get openReports => _('Ir a Informes', 'Go to Reports');

  String get gInvest => _('Inversiones y carteras', 'Investments and portfolios');
  String get gInvestSub => _('Fondos, cripto, aportaciones y precios', 'Funds, crypto, contributions and prices');
  String get gInvest1T => _('Una cuenta de inversión', 'An investment account');
  String get gInvest1 => _(
      'Crea una cuenta de tipo inversión. Puede seguir un solo fondo o ser una cartera con varias posiciones.',
      'Create an investment-type account. It can track a single fund or be a portfolio with several positions.');
  String get gInvest2T => _('Posiciones y reparto', 'Positions and allocation');
  String get gInvest2 => _(
      'En una cartera añades cada fondo con su porcentaje. Las aportaciones se reparten solas según ese porcentaje.',
      'In a portfolio you add each fund with its percentage. Contributions are split automatically by that percentage.');
  String get gInvest3T => _('Aportaciones programadas', 'Scheduled contributions');
  String get gInvest3 => _(
      'Programa la transferencia mensual desde tu banco; si el bróker tarda unos días en comprar, también se tiene en cuenta.',
      'Schedule the monthly transfer from your bank; if the broker takes a few days to buy, that is taken into account too.');
  String get gInvest4T => _('Precios y rentabilidad', 'Prices and returns');
  String get gInvest4 => _(
      'Los precios se actualizan solos y la cuenta muestra valor, aportado y rentabilidad en varios plazos.',
      'Prices update by themselves and the account shows value, contributed and returns over several periods.');
  String get openBalance => _('Ir a Saldo', 'Go to Balance');

  String get gLoans => _('Préstamos', 'Loans');
  String get gLoansSub => _('Hipoteca o préstamo con su cuadro', 'Mortgage or loan with its schedule');
  String get gLoans1T => _('Una cuenta de deuda', 'A liability account');
  String get gLoans1 => _(
      'Crea una cuenta de tipo préstamo o hipoteca con lo que debes hoy.',
      'Create a loan or mortgage account with what you owe today.');
  String get gLoans2T => _('Interés y plazo', 'Interest and term');
  String get gLoans2 => _(
      'Dentro de la cuenta, «Préstamo con interés» pide el interés, las cuotas que quedan y la cuenta desde la que pagas. Verás la cuota y el cuadro de amortización.',
      'Inside the account, “Loan with interest” asks for the rate, the term and the account you pay from. You’ll see the payment and the amortization schedule.');
  String get gLoans3T => _('Cuotas solas', 'Automatic payments');
  String get gLoans3 => _(
      'Cada mes se apunta la cuota separando capital e intereses, para que la deuda baje lo que toca.',
      'Each month the payment is logged split into principal and interest, so the debt goes down by the right amount.');

  String get gDebts => _('Deudas con personas', 'Debts with people');
  String get gDebtsSub => _('Personas y entidades: lo que te deben y lo que debes', 'People and entities: what you’re owed and what you owe');
  String get gDebts1T => _('Apuntar una deuda', 'Log a debt');
  String get gDebts1 => _(
      'Desde el + (Deuda) o en Más → Deudas: eliges la persona o entidad, si le prestas o te presta, de qué es (cena, alquiler…), el importe y, si quieres, una fecha límite. Cada deuda va aparte y la persona muestra el neto: si te debe 10 y le debes 20, le debes 10.',
      'From + (Debt) or in More → Debts: pick the person or entity, whether you lend or borrow, what it is for (dinner, rent…), the amount and, optionally, a due date. Each debt is separate and the person shows the net: if they owe you 10 and you owe them 20, you owe them 10.');
  String get gDebts2T => _('Pagos parciales', 'Partial payments');
  String get gDebts2 => _(
      'Cada pago o cobro baja lo pendiente; al devolver se propone la cuenta de la que salió la deuda. Cuando llega a cero, la deuda pasa a Saldadas.',
      'Each payment lowers what’s pending; when paying back, the account the debt came from is suggested. When it reaches zero, the debt moves to Settled.');
  String get gDebts3T => _('Recordatorio', 'Reminder');
  String get gDebts3 => _(
      'Si tiene fecha límite, te avisamos ese día.',
      'If it has a due date, you’ll get a reminder that day.');
  String get openDebts => _('Abrir Deudas', 'Open Debts');

  String get gReconcile => _('Conciliación', 'Reconciliation');
  String get gReconcileSub => _('Cuadrar con el extracto del banco', 'Match your bank statement');
  String get gReconcile1T => _('Para qué sirve', 'What it’s for');
  String get gReconcile1 => _(
      'Comprobar que lo apuntado coincide con el extracto del banco, movimiento a movimiento.',
      'Checking that what you logged matches your bank statement, line by line.');
  String get gReconcile2T => _('Activarla', 'Turning it on');
  String get gReconcile2 => _(
      'Entra en la cuenta y activa «Conciliar con el banco». Marca cada movimiento que veas en el extracto.',
      'Open the account and turn on “Reconcile”. Tick each transaction you see on the statement.');
  String get gReconcile3T => _('Saldo conciliado', 'Reconciled balance');
  String get gReconcile3 => _(
      'Arriba ves el saldo de lo marcado: si coincide con el del banco, está cuadrado.',
      'At the top you see the balance of what’s ticked: if it matches the bank’s, you’re square.');

  String get gImport => _('Importar datos', 'Importing data');
  String get gImportSub => _('Money Pro, Monefy, Bluecoins, CSV, OFX y QIF', 'Money Pro, Monefy, Bluecoins, CSV, OFX and QIF');
  String get gImport1T => _('De otra app', 'From another app');
  String get gImport1 => _(
      'Desde la copia de seguridad de Money Pro o Monefy se traen cuentas, categorías, saldos iniciales y transferencias.',
      'From a Money Pro or Monefy backup you get accounts, categories, opening balances and transfers.');
  String get gImport2T => _('Del banco', 'From your bank');
  String get gImport2 => _(
      'Un CSV, OFX o QIF del banco: eliges la cuenta de destino y los repetidos se saltan.',
      'A CSV, OFX or QIF from your bank: pick the destination account and duplicates are skipped.');
  String get gImport3T => _('Revisar', 'Review');
  String get gImport3 => _(
      'Antes de importar ves un resumen. Si algo no cuadra, «Reparar importación» lo arregla sin empezar de cero.',
      'Before importing you see a summary. If something is off, “Repair import” fixes it without starting over.');
  String get openImport => _('Abrir Importar', 'Open Import');

  String get gSafety => _('Copias y seguridad', 'Backups and security');
  String get gSafetySub => _('Copia automática, Drive, PIN y modo privado', 'Auto backup, Drive, PIN and privacy mode');
  String get gSafety1T => _('Copia automática', 'Automatic backup');
  String get gSafety1 => _(
      'La app guarda una copia cada 12 horas (puedes cambiarlo) y conserva las últimas.',
      'The app saves a backup every 12 hours (you can change it) and keeps the latest ones.');
  String get gSafety2T => _('En Google Drive', 'On Google Drive');
  String get gSafety2 => _(
      'En Copias → Copia externa elige un fichero en Drive u otra carpeta. Se actualiza cada semana por defecto.',
      'In Backups → External copy pick a file on Drive or another folder. It’s updated weekly by default.');
  String get gSafety3T => _('Bloqueo', 'Lock');
  String get gSafety3 => _(
      'Más → Seguridad: PIN y huella. Se pide al abrir la app y tras un minuto fuera.',
      'More → Security: PIN and fingerprint. Asked when opening the app and after a minute away.');
  String get gSafety4T => _('Modo privado', 'Privacy mode');
  String get gSafety4 => _(
      'El ojo de Hoy y Saldo cambia los importes por ••••. Útil si enseñas el móvil.',
      'The eye on Today and Balance swaps amounts for ••••. Handy when showing your phone.');
  String get openBackup => _('Abrir Copias', 'Open Backups');

  String get gJars => _('Huchas', 'Jars');
  String get gJarsSub => _('Separar personal, pareja o negocio', 'Separate personal, couple or business');
  String get gJars1T => _('Varias huchas', 'Several jars');
  String get gJars1 => _(
      'Cada hucha tiene sus cuentas, categorías y presupuesto, sin mezclarse con las demás.',
      'Each jar has its own accounts, categories and budget, without mixing with the others.');
  String get gJars2T => _('Cambiar de hucha', 'Switching jars');
  String get gJars2 => _(
      'Toca el nombre de la hucha arriba o ve a Más → Cambiar de hucha. La app toma su color.',
      'Tap the jar name at the top or go to More → Switch jar. The app takes on its colour.');
  String get gJars3T => _('Su color', 'Its colour');
  String get gJars3 => _(
      'En Más → Apariencia eliges el color de la hucha que estás usando.',
      'In More → Appearance you choose the colour of the jar you’re using.');
  String get openJars => _('Ver huchas', 'See jars');

  // ───────────── Guías sobre la app (resaltando la interfaz real) ─────────────
  String get guideDone => _('¡Listo! Puedes repetir esta guía cuando quieras en Más → Tutoriales.', 'Done! You can repeat this guide any time in More → Tutorials.');
  String get exitGuide => _('Salir', 'Exit');
  String get tapHighlighted => _('Toca lo resaltado', 'Tap the highlighted spot');
  String get guidePaused => _('La guía espera a que vuelvas a ese paso.', 'The guide is waiting for you to get back to that step.');
  String get guideMe => _('Guíame', 'Guide me');
  String get guideMeSub => _('Paso a paso sobre la app, practicando', 'Step by step on the app, hands-on');
  String get readIt => _('Leer', 'Read');
  String get readItSub => _('Explicación con dibujos', 'Explanation with pictures');
  String get practiceNote => _('Practicarás en una hucha de prácticas que se borra al terminar: tus datos no se tocan.',
      'You will practise in a practice jar that is deleted at the end: your data is not touched.');

  String get iWelcome => _('¡Bienvenido a TupuCash! Te enseño lo principal sobre la app de verdad, en un par de minutos. ',
      'Welcome to TupuCash! Let me show you the essentials on the real app, in a couple of minutes. ');
  String get iJar => _('Esta es tu hucha: un conjunto de cuentas, categorías y presupuestos (personal, pareja, negocio…). Tócala para cambiar de hucha o crear otra.',
      'This is your jar: a set of accounts, categories and budgets (personal, couple, business…). Tap it to switch jars or create another.');
  String get iFab => _('Con este botón apuntas un gasto, un ingreso, una transferencia o una deuda. Tócalo.', 'This button logs an expense, income, transfer or debt. Tap it.');
  String get iKind => _('Arriba eliges el tipo (también deslizando a los lados). Vamos con un gasto.', 'At the top pick the type (or swipe sideways). Let’s do an expense.');
  String get iCat => _('Toca una categoría, por ejemplo esta.', 'Tap a category, for example this one.');
  String get iSub => _('Si tiene subcategorías, elige una (o la general).', 'If it has subcategories, pick one (or the general one).');
  String get iKeypad => _('Escribe el importe. El teclado también suma y resta: 12+3,5.', 'Type the amount. The keypad also adds and subtracts: 12+3.5.');
  String get iAccount => _('La cuenta de la que sale: la de la categoría (en su ficha) o, si no tiene, la predeterminada de la hucha.',
      'The account it comes from: the category’s (in its settings) or, if it has none, the jar’s default account.');
  String get iSave => _('Guárdalo.', 'Save it.');
  String get iSaved => _('¡Apuntado! Aparece en Hoy. Ahora mira tus cuentas: toca Saldo.', 'Logged! It shows up in Today. Now look at your accounts: tap Balance.');
  String get iNet => _('Tu patrimonio y cada cuenta con su saldo. Toca una cuenta para ver sus movimientos y gráficas.',
      'Your net worth and every account with its balance. Tap an account to see its activity and charts.');
  String get iNewAccount => _('Aquí creas tus cuentas con el saldo que tienen hoy. Lo harás al terminar la guía.',
      'Here you add your accounts with today’s balance. You will do it after the guide.');
  String get iBudgetTab => _('Toca Presupuesto.', 'Tap Budget.');
  String get iBudget => _('Pulsa «Editar» para poner un límite al mes a las categorías que quieras controlar; los círculos te dicen cuánto te queda.',
      'Tap “Edit” to set a monthly limit for the categories you want to watch; the circles show what is left.');
  String get iReportsTab => _('Toca Informes.', 'Tap Reports.');
  String get iReports => _('Informes agrupados por temas. Cada uno tiene un «?» que explica cómo leerlo.', 'Reports grouped by topic. Each has a “?” explaining how to read it.');
  String get iMoreTab => _('Toca Más.', 'Tap More.');
  String get iBackup => _('Copias: la app guarda una cada 12 horas y puede guardar otra en Google Drive. Conviene activarla.',
      'Backups: the app saves one every 12 hours and can keep another on Google Drive. Worth turning on.');
  String get iSettings => _('En Ajustes tienes el tema y el idioma, la cuenta predeterminada, los avisos y el bloqueo con PIN o huella. Los avisos te recuerdan recibos y cobros el mismo día.',
      'Settings has theme and language, the default account, reminders and the PIN or fingerprint lock. Reminders tell you about bills and income on the day.');
  String get iTutorials => _('Y aquí tienes estas guías para cada función, cuando quieras.', 'And here are these guides for every feature, whenever you like.');
  String get iEnd => _('¡Listo! La hucha de prácticas se borra. ¿Empiezas creando tus cuentas o trayendo tus datos de otra app?',
      'Done! The practice jar is deleted. Start by adding your accounts or bringing your data from another app?');
  String get iEndShort => _('¡Listo! La hucha de prácticas se borra al terminar.', 'Done! The practice jar is deleted when you finish.');

  String get eDate => _('Aquí cambias la fecha (por defecto, hoy).', 'Change the date here (today by default).');
  String get eDetails => _('Detalles: comercio, etiquetas y la foto del ticket.', 'Details: payee, tags and a photo of the receipt.');
  String get eSplit => _('Dividir reparte un pago entre varias categorías.', 'Split divides one payment between several categories.');
  String get eTile => _('Toca un movimiento para editarlo, duplicarlo o borrarlo. Lo borrado va a la papelera 30 días.',
      'Tap a transaction to edit, duplicate or delete it. Deleted items stay in the trash for 30 days.');

  String get sRepeat => _('Toca «Repetir» para que se apunte solo cada cierto tiempo.', 'Tap “Repeat” so it is logged automatically every so often.');
  String get sMonthly => _('Elige cada cuánto: por ejemplo, cada mes.', 'Choose how often: for example, every month.');
  String get sTime => _('Ponle hora si quieres: el aviso saldrá justo a esa hora el día que toque.', 'Give it a time if you like: the reminder goes off right then on the day.');
  String get sAuto => _('Automático: se apunta solo. Si no, queda pendiente en Hoy hasta que lo confirmes.', 'Automatic: logged by itself. Otherwise it waits in Today until you confirm it.');
  String get sSaveSheet => _('Guarda la repetición.', 'Save the repeat.');
  String get sSaveEntry => _('Y guarda el movimiento.', 'And save the transaction.');
  String get sMore => _('Toca Más.', 'Tap More.');
  String get sSchedules => _('Toca Programados: ahí está todo lo que se repite.', 'Tap Schedules: everything that repeats is there.');
  String get sList => _('Toca uno para cambiar importe, hora, aviso o terminarlo. Los avisos de cada tipo se ajustan en Ajustes → Avisos.',
      'Tap one to change amount, time, reminder or end it. Reminders per type are set in Settings → Reminders.');

  String get bTab => _('Toca Presupuesto.', 'Tap Budget.');
  String get bPeriods => _('Elige el periodo: semana, mes, trimestre…', 'Pick the period: week, month, quarter…');
  String get bEdit => _('Toca «Editar».', 'Tap “Edit”.');
  String get bList => _('Toca una categoría y escribe su límite mensual. Cuando termines, vuelve atrás.', 'Tap a category and type its monthly limit. Then go back.');

  String get rTab => _('Toca Informes.', 'Tap Reports.');
  String get rCard => _('Abre este informe.', 'Open this report.');
  String get rHelp => _('El «?» explica qué muestra y cómo leerlo.', 'The “?” explains what it shows and how to read it.');
  String get rExport => _('Desde aquí lo exportas a PDF, CSV o QIF.', 'Export it to PDF, CSV or QIF from here.');

  String get kMore => _('Toca Más.', 'Tap More.');
  String get kBackup => _('Toca Copias.', 'Tap Backups.');
  String get kAuto => _('Copia automática en el móvil cada 12 horas (puedes cambiarlo).', 'Automatic copy on the phone every 12 hours (you can change it).');
  String get kExternal => _('Toca aquí para elegir un fichero en Google Drive u otra carpeta: se actualiza solo cada semana.',
      'Tap here to choose a file on Google Drive or another folder: it updates itself every week.');
  String get kSettings => _('Ahora la seguridad: toca Ajustes.', 'Now security: tap Settings.');
  String get kLock => _('Activa el bloqueo con PIN o huella: se pide al abrir y tras un minuto fuera.', 'Turn on the PIN or fingerprint lock: asked on opening and after a minute away.');
  String get kPrivacy => _('El modo privado cambia los importes por ••••. También con el ojo de Hoy y Saldo.', 'Privacy mode swaps amounts for ••••. Also with the eye on Today and Balance.');

  String get jJar => _('Toca tu hucha.', 'Tap your jar.');
  String get jList => _('Aquí cambias de hucha o creas otra. Cada una tiene sus cuentas, categorías, presupuesto y color.',
      'Switch jars or create another here. Each has its own accounts, categories, budget and colour.');

  String get dMore => _('Toca Más.', 'Tap More.');
  String get dDebts => _('Toca Deudas.', 'Tap Debts.');
  String get dAdd => _('Apunta lo que te deben o lo que debes, cada cosa con su concepto y fecha límite si quieres: te avisamos ese día. También desde el + (Deuda).',
      'Log what you are owed or owe, each with its concept and a due date if you like: you get a reminder that day. Also from + (Debt).');

  String get mMore => _('Toca Más.', 'Tap More.');
  String get mImport => _('Toca Importar.', 'Tap Import.');
  String get mList => _('Elige de dónde: Money Pro, Monefy, Bluecoins, o un CSV, OFX o QIF del banco. Antes de importar verás un resumen.',
      'Choose the source: Money Pro, Monefy, Bluecoins, or a bank CSV, OFX or QIF. You will see a summary before importing.');

  String get aTab => _('Toca Saldo.', 'Tap Balance.');
  String get aAccount => _('Abre una cuenta.', 'Open an account.');
  String get aSettings => _('Toca el engranaje: ahí están los ajustes de la cuenta.', 'Tap the gear: the account settings are there.');
  String get aReconcile => _('Activa «Conciliar con el banco». Después, en la ficha de la cuenta, marca cada movimiento que veas en el extracto y arriba verás el saldo conciliado.',
      'Turn on “Reconcile with the bank”. Then, on the account page, tick each transaction you see on the statement and the reconciled balance shows at the top.');

  String get vTab => _('Toca Saldo.', 'Tap Balance.');
  String get vNew => _('Toca «Nueva cuenta».', 'Tap “New account”.');
  String get vType => _('Elige el tipo: Inversión (fondos, acciones), Cripto o un préstamo/hipoteca. Luego, dentro de la cuenta, configuras posiciones, aportaciones o el cuadro del préstamo.',
      'Choose the type: Investment (funds, stocks), Crypto or a loan/mortgage. Then, inside the account, set up positions, contributions or the loan schedule.');
}
