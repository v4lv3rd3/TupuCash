import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../l10n/tutorial_strings.dart';
import 'backup_page.dart';
import 'categories.dart';
import 'csv_import_page.dart';
import 'debts.dart';
import 'inflation_page.dart';
import 'jar_picker.dart';
import 'more.dart';
import 'schedules.dart';
import 'sync_page.dart';
import 'theme.dart';
import 'tutorial.dart';
import 'txn_pages.dart';
import 'update_ui.dart' show UpdatesPage;
import 'widgets.dart';

/// Quita tildes y mayúsculas, para encontrar «sincronizacion» o «Tema» igual.
String foldText(String s) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñç', to = 'aaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = from.indexOf(c);
    b.write(i >= 0 ? to[i] : c);
  }
  return b.toString();
}

/// Una opción que se puede buscar: título, dónde está, palabras que la encuentran (es y en) y qué abre.
typedef SearchOption = ({String title, String where, IconData icon, List<String> words, void Function(BuildContext, WidgetRef) open});

List<SearchOption> searchOptions(BuildContext context) {
  final s = context.s;
  final t = TutS.of(context);
  void push(BuildContext c, Widget page) => Navigator.push(c, appPageRoute(builder: (_) => page));
  void settings(BuildContext c, String focus) => push(c, SettingsPage(focus: focus));
  final more = s.more, set = s.settings;
  return [
    (title: s.schedules, where: more, icon: Icons.event_repeat_rounded,
        words: ['programados', 'recibos', 'nomina', 'recurrentes', 'repetir', 'suscripciones', 'scheduled', 'recurring', 'bills'],
        open: (c, r) => push(c, const SchedulesPage())),
    (title: s.debtsShort, where: more, icon: Icons.handshake_rounded,
        words: ['deudas', 'prestamos', 'me deben', 'debo', 'personas', 'debts', 'loans', 'owe'], open: (c, r) => push(c, const DebtsPage())),
    (title: s.categories, where: more, icon: Icons.category_rounded,
        words: ['categorias', 'subcategorias', 'iconos', 'cuenta por defecto', 'categories'], open: (c, r) => push(c, const CategoriesPage())),
    (title: s.searchShort, where: more, icon: Icons.search_rounded,
        words: ['buscar movimientos', 'encontrar', 'search transactions'], open: (c, r) => push(c, const SearchPage())),
    (title: s.trash, where: more, icon: Icons.delete_sweep_rounded,
        words: ['papelera', 'borrados', 'recuperar borrado', 'trash', 'deleted'], open: (c, r) => push(c, const TrashPage())),
    (title: s.backupShort, where: more, icon: Icons.backup_rounded,
        words: ['copia de seguridad', 'copias', 'google drive', 'automatica', 'backup'], open: (c, r) => push(c, const BackupPage())),
    (title: s.sync, where: more, icon: Icons.cloud_sync_rounded,
        words: ['sincronizar', 'sincronizacion', 'servidor', 'nube', 'dispositivos', 'segundo plano', 'app cerrada', 'direcciones', 'sync', 'server'],
        open: (c, r) => push(c, const SyncPage())),
    (title: s.changeJar, where: '$more · ${s.jar}', icon: Icons.swap_horiz_rounded,
        words: ['cambiar de hucha', 'huchas', 'switch jar'], open: (c, r) => showJarPicker(c, r)),
    (title: s.manageJars, where: '$more · ${s.jar}', icon: Icons.savings_rounded,
        words: ['gestionar huchas', 'nueva hucha', 'crear hucha', 'color de la hucha', 'jars'], open: (c, r) => push(c, const JarsPage())),
    (title: s.tagsAndPayees, where: '$more · ${s.jar}', icon: Icons.sell_rounded,
        words: ['etiquetas', 'beneficiarios', 'comercios', 'tags', 'payees'], open: (c, r) => push(c, const TagsPayeesPage())),
    (title: s.importTitle, where: '$more · ${s.jar}', icon: Icons.download_rounded,
        words: ['importar', 'money pro', 'monefy', 'csv', 'ofx', 'qif', 'bluecoins', 'firefly', 'banco', 'extracto', 'import'],
        open: (c, r) => push(c, const ImportPage())),
    (title: t.tutorials, where: more, icon: Icons.school_rounded,
        words: ['tutoriales', 'guias', 'ayuda', 'aprender', 'tutorials', 'help'], open: (c, r) => push(c, const TutorialsPage())),
    (title: s.jarDefaultAccount, where: set, icon: Icons.account_balance_wallet_rounded,
        words: ['cuenta predeterminada', 'cuenta por defecto', 'cuenta principal', 'default account'],
        open: (c, r) => settings(c, 'quick')),
    (title: s.members, where: set, icon: Icons.group_rounded,
        words: ['miembros', 'compartir', 'compartida', 'invitar', 'invitacion', 'codigo', 'solo lectura', 'members', 'share', 'invite'],
        open: (c, r) => settings(c, 'jar')),
    (title: s.thisJar, where: set, icon: Icons.savings_rounded,
        words: ['renombrar hucha', 'divisas', 'moneda', 'tipos de cambio', 'inversion como gasto', 'borrar hucha', 'currency', 'rename'],
        open: (c, r) => settings(c, 'jar')),
    (title: s.reminders, where: set, icon: Icons.notifications_active_rounded,
        words: ['avisos', 'notificaciones', 'recordatorios', 'reminders', 'notifications'], open: (c, r) => settings(c, 'reminders')),
    (title: s.quickEntrySection, where: set, icon: Icons.edit_note_rounded,
        words: ['borrador', 'deslizar', 'gesto', 'apuntar', 'entrada rapida', 'draft', 'swipe', 'gesture'],
        open: (c, r) => settings(c, 'quick')),
    (title: s.security, where: set, icon: Icons.lock_rounded,
        words: ['seguridad', 'pin', 'bloqueo', 'bloquear', 'huella', 'contraseña', 'security', 'lock', 'fingerprint'],
        open: (c, r) => settings(c, 'security')),
    (title: s.yourData, where: set, icon: Icons.ios_share_rounded,
        words: ['tus datos', 'exportar', 'recuperar', 'restaurar', 'datos y ajustes', 'export', 'restore'], open: (c, r) => settings(c, 'data')),
    (title: s.inflTitle, where: set, icon: Icons.show_chart_rounded,
        words: ['inflacion', 'ipc', 'ine', 'precios', 'poder de compra', 'inflation', 'cpi'], open: (c, r) => push(c, const InflationPage())),
    (title: s.updates, where: more, icon: Icons.update_rounded,
        words: ['actualizaciones', 'version nueva', 'actualizar', 'github', 'updates'], open: (c, r) => push(c, const UpdatesPage())),
    (title: s.debugLogTitle, where: set, icon: Icons.bug_report_outlined,
        words: ['registro', 'log', 'depuracion', 'error', 'fallo', 'enviar', 'debug'], open: (c, r) => settings(c, 'help')),
    (title: s.appearance, where: set, icon: Icons.palette_rounded,
        words: ['apariencia', 'acento', 'color', 'tema', 'oscuro', 'claro', 'idioma', 'ingles', 'español', 'theme', 'dark', 'light', 'language'],
        open: (c, r) => settings(c, 'appearance')),
    (title: s.modesSection, where: set, icon: Icons.tune_rounded,
        words: ['modos', 'modo sencillo', 'ocultar importes', 'privado', 'privacidad', 'resumen del mes', 'simple mode', 'privacy'],
        open: (c, r) => settings(c, 'modes')),
  ];
}

/// Buscador de opciones de Más (la lupa): accesos, secciones de Ajustes y tutoriales.
class OptionsSearchPage extends ConsumerStatefulWidget {
  const OptionsSearchPage({super.key});
  @override
  ConsumerState<OptionsSearchPage> createState() => _OptionsSearchPageState();
}

class _OptionsSearchPageState extends ConsumerState<OptionsSearchPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final all = searchOptions(context);
    final words = foldText(q).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool matches(SearchOption o) {
      final hay = foldText([o.title, o.where, ...o.words].join(' '));
      return words.every(hay.contains);
    }

    var found = words.isEmpty ? all : all.where(matches).toList();
    if (found.isEmpty && words.isNotEmpty) {
      // Nada exacto: se prueba con el principio de cada palabra («sincronizacion» → «sincr»).
      final stems = [for (final w in words) w.length > 5 ? w.substring(0, 5) : w];
      found = all.where((o) => stems.every(foldText([o.title, o.where, ...o.words].join(' ')).contains)).toList();
    }
    return Scaffold(
      appBar: AppBar(
        backgroundColor: T.bg,
        titleSpacing: 0,
        title: TextField(
          autofocus: true,
          onChanged: (v) => setState(() => q = v),
          style: T.tx(17, FontWeight.w600, T.text),
          decoration: InputDecoration(hintText: s.optionsSearchHint, border: InputBorder.none, filled: false),
        ),
      ),
      body: found.isEmpty
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.optionsNotFound, style: T.tx(14, FontWeight.w500, T.textDim))))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(children: [
                  for (final o in found)
                    moreRow(o.icon, o.title, o.where, () => o.open(context, ref)),
                ]),
              ),
            ]),
    );
  }
}
