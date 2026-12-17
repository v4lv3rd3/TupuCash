import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/calc.dart';
import '../core/debug_log.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/debts.dart';
import '../data/investments.dart';
import '../data/txn_extras.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/providers.dart';
import '../state/sharing.dart';
import 'categories.dart';
import 'entry_details.dart';
import 'icons.dart';
import 'schedules.dart';
import 'theme.dart';
import 'widgets.dart';
import 'balance.dart' show accountColor, showAccountPicker;
import 'options_search.dart' show foldText;
import 'crypto_setup.dart';
import 'guide.dart';

enum EntryKind { expense, income, transfer, debt }

/// Qué se apunta con una persona o entidad.
enum DebtAction { lend, borrow, theyRepay, iRepay }

/// Lo que devuelve la entrada rápida al guardar: el texto del aviso, si era una edición y cómo deshacerlo.
typedef _Saved = ({String label, bool edited, Future<void> Function() undo});

enum _Step { cats, sub, amount }

/// Entrada rápida (SPEC §4): categoría primero → (subcategoría) → importe → guardar.
class QuickEntryPage extends ConsumerStatefulWidget {
  final EntryKind initialKind;
  final String? initialCategoryId;
  final EntryDraft? draft;
  final DateTime? initialDate;

  /// Desde Programados: al llegar al importe se abre directamente la elección de «Repetir».
  final bool startRepeating;

  /// Se abre el borrador guardado: al salir se vuelve a guardar (o se quita si se ha vaciado) y al apuntar se quita.
  final bool fromSavedDraft;
  const QuickEntryPage(
      {super.key,
      this.initialKind = EntryKind.expense,
      this.initialCategoryId,
      this.draft,
      this.initialDate,
      this.startRepeating = false,
      this.fromSavedDraft = false});

  static Future<void> open(BuildContext context,
      {EntryKind kind = EntryKind.expense,
      String? categoryId,
      EntryDraft? draft,
      DateTime? date,
      bool startRepeating = false,
      bool fromSavedDraft = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    final undo = context.s.undo;
    // Hucha compartida de solo lectura: no se apunta ni se edita.
    if (!ProviderScope.containerOf(context, listen: false).read(canEditJarProvider)) {
      messenger.showSnackBar(notice(context.s.readOnlyJar, kind: NoticeKind.warning));
      return;
    }
    final result = await Navigator.of(context).push<_Saved>(
      appPageRoute(
        name: 'QuickEntryPage', builder: (_) => QuickEntryPage(
            initialKind: draft?.kind ?? kind,
            initialCategoryId: draft?.categoryId ?? categoryId,
            draft: draft,
            initialDate: date,
            startRepeating: startRepeating,
            fromSavedDraft: fromSavedDraft),
        fullscreenDialog: true,
        maxWidth: 560, // en tablet, la entrada rápida no se estira (teclado de tamaño razonable)
      ),
    );
    if (result == null) return;
    if (result.edited) {
      messenger.showSnackBar(notice(result.label, kind: NoticeKind.success));
      return;
    }
    messenger.showSnackBar(notice(
      result.label,
      kind: NoticeKind.success,
      duration: const Duration(seconds: 5),
      action: SnackBarAction(label: undo, onPressed: result.undo),
    ));
  }

  @override
  ConsumerState<QuickEntryPage> createState() => _QuickEntryPageState();
}

class _QuickEntryPageState extends ConsumerState<QuickEntryPage> {
  late EntryKind kind = widget.initialKind;
  _Step step = _Step.cats;
  Category? parent;
  Category? chosen;
  String query = '';
  final searchCtrl = TextEditingController();
  AmountExpression expr = const AmountExpression();
  String? accountId;
  String? toAccountId;
  late DateTime date = widget.initialDate ?? DateTime.now();

  /// Hora de un movimiento con fecha futura («HH:mm»); null = todo el día. Con fecha futura se guarda planificado
  /// (pendiente de confirmar, con el aviso a esa hora).
  String? planTime;

  bool get _future => dateKey(date).compareTo(dateKey(DateTime.now())) > 0;
  String note = '';
  bool showNote = false;

  /// Un solo controlador para la nota (no uno nuevo en cada redibujo: el cursor saltaba al final y se perdía lo que se
  /// estaba corrigiendo).
  final noteCtrl = TextEditingController();
  List<String> recent = const [];
  bool saving = false;

  /// Importe escrito en participaciones / en la moneda de la cripto (cuentas que siguen un fondo o una cripto).
  bool inUnits = false;
  final _assets = <String, Future<Asset?>>{};
  Future<Asset?> _assetOf(Account a) => _assets.putIfAbsent(a.id, () => ref.read(investmentsProvider).assetOf(a));
  RepeatChoice? repeat;

  /// Reparto entre categorías: la primera se queda con lo que no se asigne a las demás (se recalcula al guardar).
  List<(String, int)>? split;

  /// Beneficiario, etiquetas y fotos nuevas.
  EntryDetails details = const EntryDetails();

  // ── Deuda: persona o entidad → qué pasa → importe y cuenta ──
  /// La persona o entidad elegida, o el nombre de una nueva (se crea al guardar).
  Contact? person;
  String? newPerson;
  DebtAction? debtAction;

  /// La deuda que se devuelve o a la que se añade (null: una deuda nueva).
  Account? debtTarget;
  DateTime? dueDate;

  /// Algo cambiado a mano: solo entonces, al salir, se guarda como borrador (duplicar y salir no deja borrador).
  late bool _dirty = widget.fromSavedDraft;

  /// Deslizar hacia abajo (minimizar) y a los lados (cambiar de tipo).
  double _drag = 0;
  double _swipeDx = 0;
  bool _leaving = false;

  bool get _isEdit => widget.draft?.isEdit == true;

  /// En el primer paso, atrás sale; en los demás, vuelve al anterior. Lo que se abre ya relleno (duplicar, editar,
  /// el borrador) empieza en el importe: desde ahí, atrás también sale (la categoría se cambia tocándola).
  bool get _atRoot =>
      _isEdit || kind == EntryKind.transfer || step == _Step.cats || (widget.draft != null && step == _Step.amount);

  bool get _hasContent =>
      expr.text != '0' || chosen != null || note.trim().isNotEmpty || person != null || newPerson != null || split != null || details.count > 0;

  /// Para el borrador: lo escrito hasta ahora (sin las fotos nuevas, que no se guardan).
  EntryDraft _toDraft(String jarId) {
    final now = DateTime.now();
    return EntryDraft(
      kind: kind,
      categoryId: kind == EntryKind.transfer || kind == EntryKind.debt ? null : chosen?.id,
      accountId: accountId,
      toAccountId: toAccountId,
      amountCents: inUnits ? 0 : expr.cents,
      exprText: expr.text,
      inUnits: inUnits,
      note: note,
      date: dateKey(date) == dateKey(now) ? null : date,
      time: planTime,
      split: split,
      jarId: jarId,
      payee: details.payee,
      tagIds: details.tagIds.toList(),
      contactId: person?.id,
      personName: person?.name ?? newPerson,
      debtAction: debtAction,
      debtAccountId: debtTarget?.id,
      dueDate: dueDate,
    );
  }

  /// Salir (atrás en el primer paso o deslizando hacia abajo): con algo escrito, se queda como borrador.
  void _leave() {
    if (_leaving) return;
    _leaving = true;
    final drafts = ref.read(quickDraftProvider.notifier);
    final jar = ref.read(currentJarProvider);
    if (!_isEdit && ref.read(quickEntryOptionsProvider).drafts && _dirty && _hasContent && jar != null) {
      drafts.save(_toDraft(jar.id)).catchError((Object _) {});
    } else if (widget.fromSavedDraft) {
      drafts.clear().catchError((Object _) {});
    }
    Navigator.of(context).pop();
  }

  void _setKind(EntryKind k) {
    if (k == kind) return;
    HapticFeedback.selectionClick();
    setState(() {
      _dirty = true;
      kind = k;
      step = kind == EntryKind.transfer ? _Step.amount : _Step.cats;
      chosen = null;
      parent = null;
      split = null;
      query = '';
      searchCtrl.clear();
      person = null;
      newPerson = null;
      debtAction = null;
      debtTarget = null;
      dueDate = null;
      if (k == EntryKind.debt || k == EntryKind.transfer) inUnits = false;
    });
    if (k != EntryKind.debt) _reloadRecent();
  }

  List<EntryKind> get _kinds => _isEdit ? const [EntryKind.expense, EntryKind.income, EntryKind.transfer] : EntryKind.values;

  /// Deslizar a los lados: el tipo siguiente (hacia la izquierda) o el anterior.
  void _swipeKind(double dx, double velocity) {
    if (!ref.read(quickEntryOptionsProvider).swipe) return;
    if (dx.abs() < 60 && velocity.abs() < 500) return;
    final ks = _kinds;
    final i = ks.indexOf(kind) + ((dx != 0 ? dx : velocity) < 0 ? 1 : -1);
    if (i < 0 || i >= ks.length) return;
    _setKind(ks[i]);
  }

  /// Arrastrar hacia abajo desde la cabecera: pasado un tramo (o rápido), se minimiza.
  Widget _dragDown(Widget child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0, 600)),
        onVerticalDragEnd: (d) {
          if (_drag > 140 || (d.primaryVelocity ?? 0) > 900) {
            HapticFeedback.lightImpact();
            _leave();
          } else {
            setState(() => _drag = 0);
          }
        },
        onVerticalDragCancel: () => setState(() => _drag = 0),
        child: child,
      );

  @override
  void initState() {
    super.initState();
    if (kind == EntryKind.transfer) step = _Step.amount;
    _loadDefaults();
  }

  String get _kindKey => kind == EntryKind.income ? 'income' : 'expense';

  Future<void> _loadDefaults() async {
    final repo = ref.read(repositoryProvider);
    final jarId = ref.read(currentJarIdProvider);
    final r = await repo.recentCategoryIds(jarId, _kindKey);
    if (!mounted) return;
    final d = widget.draft;
    setState(() {
      // Sin cuenta indicada: la predeterminada de la hucha (se resuelve al dibujar, cuando ya están las cuentas).
      accountId = d?.accountId;
      _baseAccountId = accountId;
      recent = r;
      if (d != null) {
        toAccountId = d.toAccountId;
        expr = d.exprText != null ? AmountExpression(d.exprText!, d.inUnits ? 8 : 2) : AmountExpression(d.amountText);
        inUnits = d.inUnits;
        note = d.note;
        noteCtrl.text = d.note;
        if (d.date != null) date = d.date!;
        planTime = d.time;
        if (d.split != null && d.split!.length > 1) split = d.split;
        if (d.payee.isNotEmpty || d.tagIds.isNotEmpty) details = EntryDetails(payee: d.payee, tagIds: d.tagIds.toSet());
        dueDate = d.dueDate;
      }
    });
    // Borrador de una deuda: la persona, qué pasaba y con qué deuda.
    if (d != null && d.kind == EntryKind.debt) {
      final contacts = await ref.read(contactsProvider.future);
      final accs = await ref.read(accountsProvider.future);
      if (!mounted) return;
      setState(() {
        person = contacts.where((c) => c.id == d.contactId).firstOrNull;
        newPerson = person == null ? d.personName : null;
        debtAction = d.debtAction;
        debtTarget = accs.where((b) => b.account.id == d.debtAccountId).firstOrNull?.account;
        final repay = debtAction == DebtAction.theyRepay || debtAction == DebtAction.iRepay;
        if (repay && debtTarget == null) debtAction = null; // la deuda ya no existe
        step = debtAction != null ? _Step.amount : (person != null || newPerson != null ? _Step.sub : _Step.cats);
      });
      return;
    }
    // Al editar un movimiento apuntado en unidades (BTC, participaciones): se abre en unidades.
    if (d != null && d.isEdit && d.unitsMinor != null && d.unitsMinor != 0) {
      final acc = (ref.read(accountsProvider).value ?? const <AccountBalance>[]).where((b) => b.account.id == d.accountId).firstOrNull?.account;
      final asset = acc == null ? null : await _assetOf(acc);
      if (asset != null && mounted) {
        setState(() {
          inUnits = true;
          expr = AmountExpression(unitsText(d.unitsMinor!.abs(), asset.scale), 8);
        });
      }
    }
    // Al editar (o duplicar): beneficiario y etiquetas del original.
    final src = d?.sourceTxnId;
    if (src != null && !widget.fromSavedDraft) {
      final payee = await repo.payeeOf(src);
      final tags = await repo.tagIdsOf(src);
      if (mounted) setState(() => details = EntryDetails(payee: payee?.name ?? '', tagIds: tags));
    }
    if (widget.initialCategoryId != null) {
      final cats = await ref.read(categoriesProvider.future);
      final c = cats.where((c) => c.id == widget.initialCategoryId).firstOrNull;
      if (c != null && mounted) _choose(c, cats, user: false);
    }
  }

  Future<void> _reloadRecent() async {
    final r = await ref.read(repositoryProvider).recentCategoryIds(ref.read(currentJarIdProvider), _kindKey);
    if (mounted) setState(() => recent = r);
  }

  bool _askedRepeat = false;

  /// Cambia entre escribir en dinero o en unidades. Al editar, en unidades se parte de las que tenía el movimiento.
  void _setUnits(bool v, Asset asset) {
    if (v == inUnits) return;
    final d = widget.draft;
    setState(() {
      inUnits = v;
      if (v && d != null && d.isEdit && d.unitsMinor != null && d.unitsMinor != 0 && d.accountId == accountId) {
        expr = AmountExpression(unitsText(d.unitsMinor!.abs(), asset.scale), 8);
      } else if (!v && d != null && d.isEdit) {
        expr = AmountExpression(d.amountText);
      } else {
        expr = expr.withDecimals(v ? 8 : 2);
      }
    });
  }

  /// Cuenta de partida (la última usada o la del borrador) y si el usuario ya eligió una a mano: entonces la cuenta
  /// por defecto de la categoría no la cambia.
  String? _baseAccountId;
  bool _accountPicked = false;

  /// Al elegir categoría: su cuenta por defecto (o la de su categoría padre), solo en movimientos nuevos.
  void _applyCategoryAccount(Category c, List<Category> all) {
    if (widget.draft != null || _accountPicked || kind == EntryKind.transfer) return;
    final p = c.parentId == null ? null : all.where((x) => x.id == c.parentId).firstOrNull;
    final def = c.defaultAccountId ?? p?.defaultAccountId;
    final accounts = ref.read(accountsProvider).value ?? const <AccountBalance>[];
    final ok = def != null && accounts.any((a) => a.account.id == def);
    accountId = ok ? def : _baseAccountId;
  }

  void _choose(Category c, List<Category> all, {bool user = true}) {
    if (user) {
      HapticFeedback.selectionClick();
      _dirty = true;
    }
    if (widget.startRepeating && !_askedRepeat) {
      _askedRepeat = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final (ok, choice) = await showRepeatSheet(context, repeat);
        if (ok && mounted) setState(() => repeat = choice);
      });
    }
    final p = c.parentId == null ? null : all.where((x) => x.id == c.parentId).firstOrNull;
    setState(() {
      _applyCategoryAccount(c, all);
      chosen = c;
      parent = p ?? (c.parentId == null ? c : null);
      step = _Step.amount;
      query = '';
      searchCtrl.clear();
    });
  }

  void _open(Category c, List<Category> all) {
    final subs = all.where((x) => x.parentId == c.id).toList();
    if (subs.isEmpty) return _choose(c, all);
    HapticFeedback.selectionClick();
    setState(() {
      parent = c;
      step = _Step.sub;
    });
  }

  void _back() {
    setState(() {
      if (kind == EntryKind.debt) {
        step = step == _Step.amount ? _Step.sub : _Step.cats;
      } else if (step == _Step.amount && kind != EntryKind.transfer && chosen?.parentId != null) {
        step = _Step.sub;
      } else {
        step = _Step.cats;
      }
    });
  }

  Future<void> _save(List<AccountBalance> accounts, Jar jar) async {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final cents = expr.cents;
    if (saving || accounts.isEmpty) return;
    final repo = ref.read(repositoryProvider);
    final from = _accountIn(accounts)!.account;
    // En unidades (cripto, fondos): lo que cuenta son las unidades, que pueden ser menos de un céntimo (0,000002 BTC).
    final unitsSave = inUnits && kind != EntryKind.transfer && from.assetId != null && chosen != null;
    if (unitsSave ? expr.value <= 0 : cents <= 0) return;
    final scale = Currencies.scaleOf(from.currency);
    final minor = scale == 2 ? cents : Money.fromDecimal(cents / 100, from.currency);
    setState(() => saving = true);
    String txnId;
    String? scheduleId;
    final to = kind == EntryKind.transfer ? _toAccount(accounts)?.account : null;
    if (kind == EntryKind.transfer && (to == null || to.id == from.id)) {
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(notice(s.sameAccount, kind: NoticeKind.warning));
      return;
    }
    final editId = widget.draft?.editTxnId;
    // Fecha futura sin repetir: queda planificado («Una sola vez»), pendiente de confirmar (por si cambia el importe) y
    // con el aviso a su hora (o, de todo el día, a la de los avisos).
    final plannedOnce = repeat == null && editId == null && _future && split == null && !inUnits;
    final r = widget.draft?.isEdit == true ? null : (plannedOnce ? RepeatChoice(freq: 'once', autoPost: false, time: planTime) : repeat);
    // Reparto: la primera categoría se queda con el resto del importe actual.
    List<(String, int)>? parts;
    if (split != null && kind != EntryKind.transfer) {
      final others = split!.skip(1).toList();
      final int rest = minor - others.fold<int>(0, (a, p) => a + p.$2);
      if (rest < 0) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(notice(s.splitTooMuch, kind: NoticeKind.warning));
        return;
      }
      parts = <(String, int)>[(split!.first.$1, rest), ...others].where((p) => p.$2 > 0).toList();
    }
    // Algo nuevo sin hora: se pregunta (la de ahora, elegir una o sin hora), salvo que se haya dicho que no. Ya comprobado
    // que se puede guardar. Un día futuro ya la preguntó al elegirlo (y «todo el día» vale); un programado lleva la suya;
    // durante una guía (hucha de prácticas) no se pregunta: cortaría los pasos.
    if (planTime == null && editId == null && r == null && !_future &&
        ref.read(quickEntryOptionsProvider).askTime && !ref.read(guideProvider).active) {
      if (!await _askTime() || !mounted) {
        if (mounted) setState(() => saving = false);
        return;
      }
    }
    if (unitsSave && r == null) {
      // En unidades (0,0001 BTC): se apunta (o se cambia) por su valor al precio de ese día y con esas unidades exactas.
      final inv = ref.read(investmentsProvider);
      final done = editId == null
          ? await inv.recordUnits(account: from, kind: _kindKey, categoryId: chosen!.id, units: expr.value, date: dateKey(date), time: planTime, note: note)
          : await inv.updateUnits(editId, account: from, kind: _kindKey, categoryId: chosen!.id, units: expr.value, date: dateKey(date), time: Value(planTime), note: note);
      if (!mounted) return;
      if (done == null) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(notice(s.noPriceForUnits, kind: NoticeKind.error));
        return;
      }
      await _applyDetails(jar.id, done.$1);
      await repo.setPref('lastAccount:${jar.id}', from.id);
      await _dropSavedDraft();
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      Navigator.of(context).pop((
        label: '${editId != null ? s.changesSaved : s.saved} · ${Money.format(done.$2, from.currency, locale: locale)}',
        edited: editId != null,
        undo: () => repo.deleteTxn(done.$1),
      ));
      return;
    }
    if (editId != null) {
      // Edición: mismo movimiento, con los datos nuevos.
      await repo.updateTxn(editId,
          kind: kind == EntryKind.transfer ? 'transfer' : _kindKey,
          accountId: from.id,
          toAccountId: to?.id,
          categoryId: kind == EntryKind.transfer ? null : chosen!.id,
          amountMinor: minor,
          currency: from.currency,
          toCurrency: to?.currency,
          date: dateKey(date),
          time: Value(planTime),
          note: note,
          split: kind == EntryKind.transfer ? null : parts);
      txnId = editId;
    } else if (r != null) {
      // Programado: la primera vez es la fecha elegida; el resto las genera el motor.
      scheduleId = await repo.createSchedule(
        jarId: jar.id,
        kind: kind == EntryKind.transfer ? 'transfer' : _kindKey,
        accountId: from.id,
        toAccountId: to?.id,
        categoryId: kind == EntryKind.transfer ? null : chosen!.id,
        amountMinor: minor,
        note: note,
        freq: r.freq,
        interval: r.interval,
        startDate: dateKey(date),
        endDate: r.end == null ? null : dateKey(r.end!),
        autoPost: r.autoPost,
        time: r.time,
      );
      txnId = deterministicId('schedule:$scheduleId', dateKey(date));
    } else if (kind == EntryKind.transfer) {
      txnId = await repo.addTransfer(jarId: jar.id, fromAccountId: from.id, toAccountId: to!.id, amountMinor: minor,
          currency: from.currency, toCurrency: to.currency, date: dateKey(date), time: planTime, note: note);
    } else {
      txnId = await repo.addIncomeExpense(jarId: jar.id, kind: _kindKey, accountId: from.id, currency: from.currency,
          split: parts ?? [(chosen!.id, minor)], date: dateKey(date), time: planTime, note: note);
    }
    // Detalles (no en los programados: se aplican a movimientos ya apuntados).
    if (scheduleId == null) await _applyDetails(jar.id, txnId);
    await repo.setPref('lastAccount:${jar.id}', from.id);
    await _dropSavedDraft();
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    final label = '${editId != null ? s.changesSaved : r == null ? s.saved : '${s.scheduled} · ${s.freqLabel(r.freq, r.interval).toLowerCase()}'} · '
        '${Money.format(minor, from.currency, locale: locale)}';
    Navigator.of(context).pop((
      label: label,
      edited: editId != null,
      undo: () async {
        if (scheduleId != null) await repo.deleteSchedule(scheduleId);
        await repo.deleteTxn(txnId);
      },
    ));
  }

  /// «No tiene hora»: la de ahora (si es de hoy), elegir una, sin hora o sin hora y no volver a preguntar. False si se
  /// cierra sin elegir (no se guarda).
  Future<bool> _askTime() async {
    final s = context.s;
    final now = DateTime.now();
    final isToday = dateKey(date) == dateKey(now);
    final nowText = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final r = await showOptionsSheet<String>(context, title: s.noTimeQ, options: [
      if (isToday) (label: s.timeNow, sub: nowText, trailing: null, value: 'now', selected: false),
      (label: s.atTime, sub: null, trailing: null, value: 'pick', selected: false),
      (label: s.noTime, sub: null, trailing: null, value: 'none', selected: false),
      (label: s.noTimeNever, sub: s.noTimeNeverSub, trailing: null, value: 'never', selected: false),
    ], icons: const {'now': Icons.access_time_filled_rounded, 'pick': Icons.schedule_rounded, 'none': Icons.schedule_outlined, 'never': Icons.notifications_off_outlined});
    if (r == null || !mounted) return false;
    switch (r) {
      case 'now':
        setState(() => planTime = nowText);
      case 'pick':
        final t = await pickTime(context, null);
        if (t == null || !mounted) return false;
        setState(() => planTime = t);
      case 'never':
        await ref.read(quickEntryOptionsProvider.notifier).setAskTime(false);
    }
    return true;
  }

  /// Apuntado lo que venía del borrador: el borrador ya no hace falta.
  Future<void> _dropSavedDraft() async {
    if (widget.fromSavedDraft) await ref.read(quickDraftProvider.notifier).clear().catchError((Object _) {});
  }

  /// Cuentas para una deuda: las normales en la moneda principal de la hucha.
  List<AccountBalance> _debtAccounts(List<AccountBalance> accounts, Jar jar) =>
      accounts.where((b) => !Debts.isDebt(b.account) && b.account.currency == jar.baseCurrency).toList();

  /// El dinero sale de tu cuenta (prestar, devolver) o llega a ella (te prestan, te devuelven).
  bool get _debtOut => debtAction == DebtAction.lend || debtAction == DebtAction.iRepay;

  Future<void> _saveDebt(List<AccountBalance> accounts, Jar jar) async {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final pool = _debtAccounts(accounts, jar);
    final from = _accountIn(pool);
    final action = debtAction;
    if (saving || expr.cents <= 0 || from == null || action == null) return;
    final cur = jar.baseCurrency;
    final minor = Currencies.scaleOf(cur) == 2 ? expr.cents : Money.fromDecimal(expr.cents / 100, cur);
    setState(() => saving = true);
    final debts = ref.read(debtsProvider);
    final repo = ref.read(repositoryProvider);
    final day = dateKey(date);
    final due = dueDate == null ? null : dateKey(dueDate!);
    String txnId;
    String? createdDebt;
    if (action == DebtAction.theyRepay || action == DebtAction.iRepay) {
      txnId = await debts.repay(debt: debtTarget!, accountId: from.account.id, amountMinor: minor, date: day, note: note.trim());
    } else {
      final receivable = action == DebtAction.lend;
      var target = debtTarget;
      if (target == null) {
        final contactId = person?.id ?? await debts.contactNamed(jar.id, newPerson!);
        target = await debts.newDebtAccount(jar.id, contactId, receivable: receivable, locale: locale, concept: note, dueDate: due);
        createdDebt = target.id;
      } else if (due != null) {
        await debts.setDueDate(target.id, due);
      }
      final args = (contact: target.counterpartyId ?? '', debt: target.id);
      txnId = receivable
          ? await debts.lend(jarId: jar.id, contactId: args.contact, accountId: from.account.id, amountMinor: minor, date: day,
              locale: locale, note: note.trim(), intoDebtId: args.debt)
          : await debts.borrow(jarId: jar.id, contactId: args.contact, accountId: from.account.id, amountMinor: minor, date: day,
              locale: locale, note: note.trim(), intoDebtId: args.debt);
    }
    await repo.setPref('lastAccount:${jar.id}', from.account.id);
    await _dropSavedDraft();
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    Navigator.of(context).pop((
      label: '${s.saved} · ${Money.format(minor, cur, locale: locale)}',
      edited: false,
      // Una deuda recién creada se quita entera (con su movimiento); si no, solo el movimiento.
      undo: () => createdDebt != null ? repo.deleteAccount(createdDebt) : repo.deleteTxn(txnId),
    ));
  }

  Future<void> _applyDetails(String jarId, String txnId) async {
    final repo = ref.read(repositoryProvider);
    final isEdit = widget.draft?.isEdit == true;
    if (details.payee.isNotEmpty || isEdit) await repo.setPayee(txnId, await repo.payeeNamed(jarId, details.payee));
    if (details.tagIds.isNotEmpty || isEdit) await repo.setTags(jarId, txnId, details.tagIds);
    if (details.newFiles.isNotEmpty) {
      final base = await attachmentsBase();
      for (final f in details.newFiles) {
        await repo.addAttachment(jarId, txnId, f, base);
      }
    }
  }

  AccountBalance? _toAccount(List<AccountBalance> accounts) {
    if (toAccountId != null) return accounts.where((a) => a.account.id == toAccountId).firstOrNull;
    return accounts.where((a) => a.account.id != _accountIn(accounts)?.account.id).firstOrNull;
  }

  /// La cuenta del movimiento dentro de [pool]: la elegida (o la de la categoría), si no la predeterminada de la hucha.
  AccountBalance? _accountIn(List<AccountBalance> pool) {
    final def = ref.read(defaultAccountIdProvider);
    return pool.where((b) => b.account.id == accountId).firstOrNull ??
        pool.where((b) => b.account.id == def).firstOrNull ??
        pool.firstOrNull;
  }

  @override
  void dispose() {
    searchCtrl.dispose();
    noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final jar = ref.watch(currentJarProvider);
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    final accounts = ref.watch(accountsProvider).value ?? const <AccountBalance>[];
    if (jar == null) return const Scaffold(body: SizedBox.shrink());

    final swipe = ref.watch(quickEntryOptionsProvider.select((o) => o.swipe));
    final content = switch ((kind, step)) {
      (EntryKind.debt, _Step.cats) => _personStep(s, jar),
      (EntryKind.debt, _Step.sub) => _debtActionStep(s, jar),
      (_, _Step.cats) => _catsStep(s, jar, cats),
      (_, _Step.sub) => _subStep(s, jar, cats),
      (_, _Step.amount) => _amountStep(s, jar, accounts),
    };
    // Atrás: en el primer paso sale (y guarda el borrador si hay algo escrito); en los demás, vuelve al anterior.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _atRoot ? _leave() : _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Transform.translate(
            offset: Offset(0, _drag),
            child: Opacity(
              opacity: (1 - _drag / 500).clamp(0.3, 1.0),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // Asa y cabecera: arrastrando hacia abajo se minimiza.
                  _dragDown(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Center(
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 8),
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(color: T.outline, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    _header(s, jar),
                    const SizedBox(height: 12),
                  ])),
                  Expanded(
                    // A los lados: cambiar de tipo (las listas de dentro siguen desplazándose en su sentido).
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragStart: swipe ? (_) => _swipeDx = 0 : null,
                      onHorizontalDragUpdate: swipe ? (d) => _swipeDx += d.delta.dx : null,
                      onHorizontalDragEnd: swipe ? (d) => _swipeKind(_swipeDx, d.primaryVelocity ?? 0) : null,
                      child: KeyedSubtree(key: ValueKey(kind), child: content),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Gasto · Ingreso · Transf. · Deuda (sin botón de cerrar: se sale con atrás o deslizando hacia abajo).
  Widget _header(S s, Jar jar) {
    final a = context.accent;
    Widget label(String t) => FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1));
    return Row(children: [
      if (!_atRoot) ...[
        RoundIconButton(Icons.arrow_back_rounded, tooltip: s.back, onPressed: _back),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: GuideTarget('qe.kind', child: SegmentedButton<EntryKind>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: a.container,
            selectedForegroundColor: a.light,
            foregroundColor: T.textDim,
            side: BorderSide(color: T.outline),
            textStyle: T.tx(14, FontWeight.w700),
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          segments: [
            ButtonSegment(value: EntryKind.expense, label: label(s.expense)),
            ButtonSegment(value: EntryKind.income, label: label(s.incomeOne)),
            ButtonSegment(value: EntryKind.transfer, label: label(s.transferShort)),
            if (!_isEdit) ButtonSegment(value: EntryKind.debt, label: label(s.debtShort)),
          ],
          selected: {kind},
          onSelectionChanged: (v) => _setKind(v.first),
        )),
      ),
    ]);
  }

  // ───────────── Deuda, paso 1: persona o entidad ─────────────

  void _pickPerson({Contact? c, String? name}) {
    HapticFeedback.selectionClick();
    setState(() {
      _dirty = true;
      person = c;
      newPerson = c == null ? name?.trim() : null;
      debtAction = null;
      debtTarget = null;
      step = _Step.sub;
      query = '';
      searchCtrl.clear();
    });
  }

  Widget _avatar(String name, Color color, [double r = 20]) => CircleAvatar(
        radius: r,
        backgroundColor: color.withValues(alpha: 0.16),
        child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: T.tx(r * 0.8, FontWeight.w800, color)),
      );

  /// «Te debe 10 €», «Le debes 5 €» o «Estáis en paz».
  (String, Color) _netText(S s, PersonDebt? d, String cur, String locale) {
    if (d == null || d.net == 0) return (s.settledUp, T.textDim);
    return d.net > 0
        ? (s.owesMe(Money.format(d.net, cur, locale: locale)), T.income)
        : (s.iOwe(Money.format(-d.net, cur, locale: locale)), T.expense);
  }

  Widget _personStep(S s, Jar jar) {
    final locale = Localizations.localeOf(context).languageCode;
    final contacts = ref.watch(contactsProvider).value ?? const <Contact>[];
    final debts = {for (final d in ref.watch(personDebtsProvider)) d.contact.id: d};
    final q = foldText(query.trim().toLowerCase());
    // Primero quien tiene algo pendiente (en el orden de Deudas), luego el resto por nombre.
    final order = [for (final d in ref.watch(personDebtsProvider)) d.contact.id];
    final list = contacts.where((c) => q.isEmpty || foldText(c.name.toLowerCase()).contains(q)).toList()
      ..sort((a, b) {
        final ia = debts[a.id]?.settled == false ? order.indexOf(a.id) : 1 << 20;
        final ib = debts[b.id]?.settled == false ? order.indexOf(b.id) : 1 << 20;
        return ia != ib ? ia.compareTo(ib) : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final exact = contacts.any((c) => foldText(c.name.toLowerCase()) == q);
    return Column(children: [
      TextField(
        key: const ValueKey('person-search'),
        controller: searchCtrl,
        onChanged: (v) => setState(() => query = v),
        onSubmitted: (v) {
          if (v.trim().isEmpty) return;
          final match = contacts.where((c) => foldText(c.name.toLowerCase()) == foldText(v.trim().toLowerCase())).firstOrNull;
          _pickPerson(c: match, name: v);
        },
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.words,
        style: T.tx(15, FontWeight.w500, T.text),
        decoration: InputDecoration(
          hintText: s.searchOrNewPerson,
          prefixIcon: Icon(Icons.person_search_rounded, color: T.textDim),
          fillColor: T.surf1,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
      const SizedBox(height: 12),
      Expanded(
        child: Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          radius: 24,
          child: ListView(children: [
            if (q.isNotEmpty && !exact)
              ListTile(
                minTileHeight: 56,
                leading: _avatar(query.trim(), context.accent.color),
                title: Text(s.newPersonNamed(query.trim()), style: T.tx(15, FontWeight.w700, context.accent.color)),
                onTap: () => _pickPerson(name: query),
              ),
            if (q.isEmpty)
              ListTile(
                minTileHeight: 56,
                leading: CircleAvatar(radius: 20, backgroundColor: T.surf2, child: Icon(Icons.person_add_alt_1_rounded, color: context.accent.color)),
                title: Text(s.newPerson, style: T.tx(15, FontWeight.w700, T.text)),
                onTap: () async {
                  final name = await askText(context, title: s.personName);
                  if (name != null && name.trim().isNotEmpty && mounted) {
                    final match = contacts.where((c) => c.name.toLowerCase() == name.trim().toLowerCase()).firstOrNull;
                    _pickPerson(c: match, name: name);
                  }
                },
              ),
            for (final c in list)
              Builder(builder: (_) {
                final (sub, color) = _netText(s, debts[c.id], jar.baseCurrency, locale);
                return ListTile(
                  minTileHeight: 56,
                  leading: _avatar(c.name, color),
                  title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(15, FontWeight.w700, T.text)),
                  subtitle: Text(sub, style: T.tx(12, FontWeight.w600, color)),
                  onTap: () => _pickPerson(c: c),
                );
              }),
            if (contacts.isEmpty && q.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(s.noPeopleYet, textAlign: TextAlign.center, style: T.tx(14, FontWeight.w500, T.textDim)),
              ),
          ]),
        ),
      ),
    ]);
  }

  // ───────────── Deuda, paso 2: qué pasa ─────────────

  Future<void> _pickAction(DebtAction a, List<AccountBalance> mine, List<AccountBalance> theirs) async {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final repay = a == DebtAction.theyRepay || a == DebtAction.iRepay;
    final pool = a == DebtAction.lend || a == DebtAction.theyRepay ? mine : theirs;
    if (repay && pool.isEmpty) return;
    Account? target;
    // Varias deudas abiertas: ¿cuál? (al prestar, también «una deuda nueva»).
    if (pool.length == 1 && repay) {
      target = pool.first.account;
    } else if (pool.isNotEmpty) {
      final r = await showOptionsSheet<String>(
        context,
        title: s.whichDebt,
        options: [
          if (!repay) (label: s.newDebtOpt, sub: s.newDebtOptSub, trailing: null, value: '', selected: false),
          for (final b in pool)
            (
              label: b.account.name,
              sub: [
                s.pendingAmount(Money.format(b.balanceMinor.abs(), b.account.currency, locale: locale)),
                if (b.account.dueDate != null) s.dueOn(s.shortDate(DateTime.parse(b.account.dueDate!))),
              ].join(' · '),
              trailing: null,
              value: b.account.id,
              selected: false,
            ),
        ],
        icons: {'': Icons.add_rounded, for (final b in pool) b.account.id: Icons.handshake_rounded},
      );
      if (r == null || !mounted) return;
      target = r.isEmpty ? null : pool.firstWhere((b) => b.account.id == r).account;
    }
    // Devolver o añadir a una deuda: por defecto, la cuenta de la que salió (o a la que llegó).
    final origin = target == null ? null : await ref.read(debtsProvider).originAccount(target);
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() {
      _dirty = true;
      debtAction = a;
      debtTarget = target;
      if (!_accountPicked) accountId = origin; // sin deuda previa: la predeterminada
      if (repay || target != null) dueDate = null;
      step = _Step.amount;
    });
  }

  Widget _debtActionStep(S s, Jar jar) {
    final locale = Localizations.localeOf(context).languageCode;
    final name = person?.name ?? newPerson ?? '';
    final d = person == null ? null : ref.watch(personDebtsProvider).where((x) => x.contact.id == person!.id).firstOrNull;
    // Por el signo del saldo: un préstamo que me devolvieron de más cuenta como lo que debo yo.
    final mine = d?.open.where((b) => b.balanceMinor > 0).toList() ?? const <AccountBalance>[];
    final theirs = d?.open.where((b) => b.balanceMinor < 0).toList() ?? const <AccountBalance>[];
    final (net, netColor) = _netText(s, d, jar.baseCurrency, locale);
    Widget option(DebtAction a, IconData icon, String title, String sub, Color color, {bool enabled = true}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Opacity(
            opacity: enabled ? 1 : 0.45,
            child: Material(
              color: T.surf1,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: enabled ? () => _pickAction(a, mine, theirs) : null,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16)),
                      child: Icon(icon, color: color),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: T.tx(16, FontWeight.w800, T.text)),
                        const SizedBox(height: 2),
                        Text(sub, style: T.tx(12.5, FontWeight.w500, T.textDim)),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: T.textDim),
                  ]),
                ),
              ),
            ),
          ),
        );
    return ListView(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
        child: Row(children: [
          _avatar(name, netColor, 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tx(22, FontWeight.w800, T.text)),
              Text(person == null ? s.newPerson : net, style: T.tx(13, FontWeight.w600, person == null ? T.textDim : netColor)),
            ]),
          ),
        ]),
      ),
      option(DebtAction.lend, Icons.north_east_rounded, s.lendTo, s.lendToSub, T.expense),
      option(DebtAction.borrow, Icons.south_west_rounded, s.borrowFrom, s.borrowFromSub, T.income),
      option(DebtAction.theyRepay, Icons.south_west_rounded, s.theyRepay, mine.isEmpty ? s.nothingOwedToMe : s.theyRepaySub, T.income,
          enabled: mine.isNotEmpty),
      option(DebtAction.iRepay, Icons.north_east_rounded, s.iRepay, theirs.isEmpty ? s.nothingIOwe : s.iRepaySub, T.expense,
          enabled: theirs.isNotEmpty),
    ]);
  }

  // ───────────── Paso 1: categorías ─────────────

  Widget _catsStep(S s, Jar jar, List<Category> all) {
    final list = all.where((c) => c.kind == _kindKey).toList();
    final tops = list.where((c) => c.parentId == null).toList();
    final byId = {for (final c in list) c.id: c};
    final q = query.trim().toLowerCase();

    final search = TextField(
      key: const ValueKey('cat-search'),
      controller: searchCtrl,
      onChanged: (v) => setState(() => query = v),
      textInputAction: TextInputAction.search,
      style: T.tx(15, FontWeight.w500, T.text),
      decoration: InputDecoration(
        hintText: s.searchIn(jar.name),
        prefixIcon: Icon(Icons.search_rounded, color: T.textDim),
        fillColor: T.surf1,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
      ),
    );

    // El buscador se queda siempre en el mismo sitio del árbol: si cambiara de sitio al escribir,
    // Flutter lo recrearía y se perdería el foco (se cerraba el teclado a la primera letra).
    return Column(children: [
      search,
      Expanded(child: q.isNotEmpty ? _searchResults(s, jar, list, byId) : _catGrid(s, jar, list, tops, byId)),
    ]);
  }

  Widget _searchResults(S s, Jar jar, List<Category> list, Map<String, Category> byId) {
    final q = query.trim().toLowerCase();
    final results = list.where((c) => c.name.toLowerCase().contains(q)).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        radius: 24,
        child: ListView(children: [
          for (final c in results)
            ListTile(
              minTileHeight: 52,
              leading: TonalIcon(c.icon, T.categoryColor(c.color), size: 32, radius: 12),
              title: Text.rich(TextSpan(children: [
                if (c.parentId != null && byId[c.parentId] != null)
                  TextSpan(text: '${byId[c.parentId]!.name} › ', style: T.tx(15, FontWeight.w500, T.textDim)),
                TextSpan(text: c.name, style: T.tx(15, FontWeight.w700, T.text)),
              ])),
              onTap: () => _choose(c, list),
            ),
          ListTile(
            minTileHeight: 52,
            title: Text(s.create(query.trim()), style: T.tx(15, FontWeight.w700, context.accent.color)),
            onTap: () async {
              final repo = ref.read(repositoryProvider);
              final id = await repo.createCategory(jarId: jar.id, kind: _kindKey, name: query.trim());
              final fresh = await repo.watchCategories(jar.id).first;
              if (!mounted) return;
              _choose(fresh.firstWhere((c) => c.id == id), fresh);
            },
          ),
        ]),
      ),
    );
  }

  Widget _catGrid(S s, Jar jar, List<Category> list, List<Category> tops, Map<String, Category> byId) {
    final favIds = recent.isNotEmpty ? recent : tops.take(4).map((c) => c.id).toList();
    final favs = [for (final id in favIds) if (byId[id] != null) byId[id]!];

    return CustomScrollView(slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Text(s.favorites, style: T.tx(13, FontWeight.w700, T.textDim)),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: favs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final c = favs[i];
              return ActionChip(
                onPressed: () => _choose(c, list),
                avatar: Icon(iconForCat(c), size: 16, color: T.categoryColor(c.color), fill: 1),
                label: Text(c.name),
                labelStyle: T.tx(13, FontWeight.w600, T.text),
                backgroundColor: T.surf2,
                side: BorderSide.none,
                shape: const StadiumBorder(),
              );
            },
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(s.all, style: T.tx(13, FontWeight.w700, T.textDim)),
        ),
      ),
      SliverGrid(
        gridDelegate: _catGridDelegate(context),
        delegate: SliverChildListDelegate([
          for (final (i, c) in tops.indexed)
            _wrapTarget(i == 0 ? 'qe.cat0' : null, _CatCell(
              name: c.name,
              icon: TonalIcon(c.icon, T.categoryColor(c.color), size: 56, radius: 20),
              onTap: () => _open(c, list),
              onLongPress: () => showCategorySheet(context, ref, c.id),
            )),
          _CatCell(
            name: s.newCategory,
            icon: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: T.outline, width: 1.5)),
              child: Icon(Icons.add_rounded, color: T.textDim),
            ),
            onTap: () async {
              final name = await askText(context, title: s.categoryName);
              if (name == null || name.isEmpty) return;
              await ref.read(repositoryProvider).createCategory(jarId: jar.id, kind: _kindKey, name: name);
            },
          ),
        ]),
      ),
    ]);
  }

  IconData iconForCat(Category c) => iconFor(c.icon);

  Widget _wrapTarget(String? id, Widget child) => id == null ? child : GuideTarget(id, child: child);

  // ───────────── Paso 2: subcategorías ─────────────

  Widget _subStep(S s, Jar jar, List<Category> all) {
    final p = parent!;
    final subs = all.where((c) => c.parentId == p.id).toList();
    final a = context.accent;
    final color = T.categoryColor(p.color);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.all(4),
        child: Row(children: [
          TonalIcon(p.icon, color, size: 52, radius: 18),
          const SizedBox(width: 14),
          Expanded(child: Text(p.name, style: T.tx(24, FontWeight.w800, T.text))),
        ]),
      ),
      const SizedBox(height: 12),
      Expanded(
        child: GridView(
          gridDelegate: _catGridDelegate(context),
          children: [
            // «Todo <categoría>»: apuntar en el padre, sin subcategoría.
            _CatCell(
              name: s.allOf(p.name),
              icon: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
                ),
                child: Icon(iconFor(p.icon), color: color, size: 28, fill: 1),
              ),
              onTap: () => _choose(p, all),
            ),
            for (final (i, c) in subs.indexed)
              _wrapTarget(i == 0 ? 'qe.sub0' : null, _CatCell(
                name: c.name,
                icon: TonalIcon(c.icon, T.categoryColor(c.color), size: 56, radius: 20),
                onTap: () => _choose(c, all),
                onLongPress: () => showCategorySheet(context, ref, c.id),
              )),
            _CatCell(
              name: s.newCategory,
              icon: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: T.outline, width: 1.5)),
                child: Icon(Icons.add_rounded, color: a.color),
              ),
              onTap: () async {
                final name = await askText(context, title: s.categoryName);
                if (name == null || name.isEmpty) return;
                await ref.read(repositoryProvider).createCategory(
                    jarId: jar.id, kind: _kindKey, name: name, parentId: p.id, icon: p.icon, color: p.color);
              },
            ),
          ],
        ),
      ),
    ]);
  }

  // ───────────── Paso 3: importe ─────────────

  Widget _amountStep(S s, Jar jar, List<AccountBalance> accounts) {
    final locale = Localizations.localeOf(context).languageCode;
    final a = context.accent;
    final debt = kind == EntryKind.debt;
    final pool = debt ? _debtAccounts(accounts, jar) : accounts;
    ref.watch(defaultAccountIdProvider);
    final from = _accountIn(pool);
    final to = _toAccount(accounts);
    final currency = debt ? jar.baseCurrency : from?.account.currency ?? jar.baseCurrency;
    final cents = expr.cents;
    final color = switch (kind) {
      EntryKind.expense => T.expense,
      EntryKind.income => T.income,
      EntryKind.debt => _debtOut ? T.expense : T.income,
      _ => a.color, // transferencia: el acento
    };
    final verb = widget.draft?.isEdit == true
        ? s.saveChanges
        : switch (kind) {
            EntryKind.expense => s.saveExpense,
            EntryKind.income => s.saveIncome,
            EntryKind.debt => switch (debtAction) {
                DebtAction.lend => s.lendTo,
                DebtAction.borrow => s.borrowFrom,
                DebtAction.theyRepay => s.theyRepay,
                _ => s.iRepay,
              },
            _ => s.doTransfer,
          };
    final unitsMode = inUnits && from?.account.assetId != null && kind != EntryKind.transfer && !debt;
    // Deuda nueva (no al devolver ni al añadir a una que ya existe): con concepto y fecha límite.
    final newDebt = debt && debtTarget == null && (debtAction == DebtAction.lend || debtAction == DebtAction.borrow);
    final target = debtTarget == null ? null : accounts.where((b) => b.account.id == debtTarget!.id).firstOrNull;
    final simple = ref.watch(settingsProvider.select((x) => x.simple));
    final shown = unitsMode
        ? (locale == 'en' ? expr.text.replaceAll(',', '.') : expr.text)
        : Money.format(cents, currency == 'EUR' || Currencies.scaleOf(currency) == 2 ? currency : 'EUR', locale: locale);

    String dateText() {
      final today = DateTime.now();
      final d0 = DateTime(today.year, today.month, today.day);
      final diff = d0.difference(DateTime(date.year, date.month, date.day)).inDays;
      if (diff < 0 && repeat == null) return '${s.shortDate(date)} · ${planTime ?? s.allDay}';
      final day = switch (diff) { 0 => s.today, 1 => s.yesterday, 2 => s.dayBefore, _ => s.shortDate(date) };
      return planTime == null || repeat != null ? day : '$day · $planTime';
    }

    /// Hora de un día futuro: una concreta o todo el día.
    Future<void> pickPlanTime() async {
      final r = await showOptionsSheet<bool>(context, title: _future ? s.planTimeQ : s.timeQ, options: [
        _future
            ? (label: s.allDay, sub: s.allDaySub, trailing: null, value: false, selected: planTime == null)
            : (label: s.noTime, sub: null, trailing: null, value: false, selected: planTime == null),
        (label: s.atTime, sub: planTime, trailing: null, value: true, selected: planTime != null),
      ], icons: {false: _future ? Icons.wb_sunny_outlined : Icons.schedule_outlined, true: Icons.schedule_rounded});
      if (r == null || !mounted) return;
      if (!r) return setState(() => planTime = null);
      final t = await pickTime(context, planTime);
      if (t != null) setState(() => planTime = t);
    }

    Future<void> pickAccount({required bool isTo}) async {
      final cur = isTo ? to?.account.id : from?.account.id;
      // Las deudas se apuntan desde Deudas (salvo que ya fuera esa la cuenta del movimiento).
      final id = await showAccountPicker(context, ref,
          title: isTo ? s.toAccount : (debt ? (_debtOut ? s.leavesFrom : s.arrivesTo) : s.account),
          selected: cur,
          include: debt ? (x) => !Debts.isDebt(x) && x.currency == jar.baseCurrency : (x) => !Debts.isDebt(x) || x.id == cur);
      if (id != null) {
        setState(() {
          _dirty = true;
          if (isTo) {
            toAccountId = id;
          } else {
            accountId = id;
            _accountPicked = true;
          }
        });
      }
    }

    Future<void> pickDate() async {
      final today = DateTime.now();
      final opts = [0, 1, 2].map((d) => DateTime(today.year, today.month, today.day - d)).toList();
      final r = await showOptionsSheet<int>(context, title: s.date, options: [
        (label: s.today, sub: s.shortDate(opts[0]), trailing: null, value: 0, selected: dateKey(date) == dateKey(opts[0])),
        (label: s.yesterday, sub: s.shortDate(opts[1]), trailing: null, value: 1, selected: dateKey(date) == dateKey(opts[1])),
        (label: s.dayBefore, sub: s.shortDate(opts[2]), trailing: null, value: 2, selected: dateKey(date) == dateKey(opts[2])),
        (label: s.pickDate, sub: null, trailing: null, value: 3, selected: false),
        // La hora (opcional; en un día futuro, o todo el día).
        if (repeat == null)
          (label: _future ? s.planTimeQ : s.timeQ, sub: planTime ?? (_future ? s.allDay : s.noTime), trailing: null, value: 4, selected: false),
      ]);
      if (r == null) return;
      _dirty = true;
      if (r == 4) return pickPlanTime();
      if (r < 3) {
        return setState(() => date = opts[r]);
      }
      if (!mounted) return;
      final picked = await showDatePicker(
          context: context, initialDate: date, firstDate: DateTime(2000), lastDate: DateTime(today.year + 5));
      if (picked == null) return;
      setState(() => date = picked);
      // Un día futuro se planifica: ¿a qué hora?
      if (_future && repeat == null && widget.draft?.editTxnId == null) await pickPlanTime();
    }

    Future<void> pickDue() async {
      final now = DateTime.now();
      if (dueDate != null) {
        final r = await showOptionsSheet<bool>(context, title: s.dueDateOpt, options: [
          (label: s.pickDueDate, sub: s.shortDate(dueDate!), trailing: null, value: true, selected: false),
          (label: s.noDueDate, sub: null, trailing: null, value: false, selected: false),
        ], icons: {true: Icons.event_rounded, false: Icons.event_busy_rounded});
        if (r == null) return;
        if (!r) return setState(() => dueDate = null);
      }
      if (!mounted) return;
      final picked = await showDatePicker(
          context: context, initialDate: dueDate ?? now.add(const Duration(days: 30)), firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 10));
      if (picked != null) {
        setState(() {
          _dirty = true;
          dueDate = picked;
        });
      }
    }

    final keys = ['7', '8', '9', '÷', '4', '5', '6', '×', '1', '2', '3', '−', ',', '0', '⌫', '+'];

    final debtWho = person?.name ?? newPerson ?? '';
    final topWidgets = <Widget>[
      if (debt)
        Center(
          child: Material(
            color: T.surf1,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: _back,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _avatar(debtWho, color, 16),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text.rich(
                      // Primero la acción: con un nombre largo, lo que se corta es el nombre.
                      TextSpan(children: [
                        TextSpan(text: verb, style: T.tx(14, FontWeight.w700, T.text)),
                        if (debtTarget != null) TextSpan(text: ' · ${debtTarget!.name}', style: T.tx(14, FontWeight.w700, T.text)),
                        TextSpan(text: ' · $debtWho', style: T.tx(14, FontWeight.w500, T.textDim)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ]),
              ),
            ),
          ),
        )
      else if (kind == EntryKind.transfer)
        Row(children: [
          Expanded(child: _AccountBox(label: s.from, name: from?.account.name ?? '—', onTap: () => pickAccount(isTo: false))),
          Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.arrow_forward_rounded, color: T.textDim)),
          Expanded(child: _AccountBox(label: s.to, name: to?.account.name ?? '—', onTap: () => pickAccount(isTo: true))),
        ])
      else if (chosen != null)
        Center(
          child: Material(
            color: T.surf1,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: _back,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  TonalIcon(chosen!.icon, T.categoryColor(chosen!.color), size: 32, radius: 999),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text.rich(
                      TextSpan(children: [
                        if (chosen!.parentId != null && parent != null)
                          TextSpan(text: '${parent!.name} › ', style: T.tx(14, FontWeight.w500, T.textDim)),
                        TextSpan(text: chosen!.name, style: T.tx(14, FontWeight.w700, T.text)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      const SizedBox(height: 8),
      _dragDown(Semantics(
        liveRegion: true,
        child: Column(children: [
          FittedBox(child: Text(shown, style: T.tx(56, FontWeight.w800, color).copyWith(letterSpacing: -1.5))),
          SizedBox(
            height: 20,
            child: Text(
              expr.hasOperator
                  ? expr.text
                  : target != null
                      ? s.pendingAmount(Money.format(target.balanceMinor.abs(), currency, locale: locale))
                      : jar.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.tx(14, FontWeight.w500, T.textDim),
            ),
          ),
        ]),
      )),
      const SizedBox(height: 12),
      // La cuenta, destacada (se elige sola con la cuenta por defecto de la categoría) y, en cripto, € o unidades.
      if (kind != EntryKind.transfer && from != null)
        Row(children: [
          Expanded(
            child: GuideTarget('qe.account',
                child: _AccountField(
                    account: from.account,
                    label: debt ? (_debtOut ? s.leavesFrom : s.arrivesTo) : s.account,
                    onTap: () => pickAccount(isTo: false))),
          ),
          if (!simple && !debt && (from.account.assetId != null || from.account.group == 'crypto') && repeat == null)
            FutureBuilder<Asset?>(
              future: _assetOf(from.account),
              builder: (ctx, snap) {
                final asset = snap.data;
                // Cripto sin configurar: el botón sale igual y, al tocarlo, se configura en un momento.
                if (asset == null && from.account.group == 'crypto' && snap.connectionState == ConnectionState.done) {
                  final guess = guessCryptoQuery(from.account.name).toUpperCase();
                  return Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: GuideTarget('qe.units', child: _UnitsToggle(
                      money: Currencies.symbolOf(currency),
                      unit: guess.isEmpty || guess.length > 5 ? s.unitsShort : guess,
                      units: false,
                      onChanged: (v) async {
                        if (!v) return;
                        final created = await setupCryptoQuick(context, ref, from.account, from.balanceMinor);
                        if (created == null || !mounted) return;
                        _assets[from.account.id] = Future.value(created);
                        _setUnits(true, created);
                      },
                    )),
                  );
                }
                if (asset == null) return const SizedBox.shrink();
                final unit = Investments.unitLabel(asset) ?? s.unitsShort;
                return Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: GuideTarget('qe.units', child: _UnitsToggle(
                    money: Currencies.symbolOf(currency),
                    unit: unit,
                    units: inUnits,
                    onChanged: (v) => _setUnits(v, asset),
                  )),
                );
              },
            ),
        ]),
      const SizedBox(height: 8),
      // El resto, siempre en el mismo orden y del mismo tamaño.
      Row(children: [
        for (final o in [
          ('qe.date', Icons.calendar_today_rounded, dateText(), pickDate, false),
          ('qe.note', newDebt ? Icons.label_rounded : Icons.notes_rounded, note.isEmpty ? (newDebt ? s.conceptShort : s.note) : note,
              () => setState(() {
                    showNote = !showNote;
                    // Al abrirla, el cursor al final de lo escrito.
                    if (showNote) noteCtrl.selection = TextSelection.collapsed(offset: noteCtrl.text.length);
                  }), showNote || note.isNotEmpty),
          if (newDebt)
            ('qe.due', Icons.event_rounded, dueDate == null ? s.dueShort : s.shortDate(dueDate!), pickDue, dueDate != null),
          if (!simple && !debt && widget.draft?.isEdit != true && split == null)
            ('qe.repeat', Icons.event_repeat_rounded, repeat == null ? s.repeat : '${s.freqLabel(repeat!.freq, repeat!.interval)}${repeat!.time == null ? '' : ' · ${repeat!.time}'}',
                () async {
              final (ok, c) = await showRepeatSheet(context, repeat);
              if (ok) {
                setState(() {
                  _dirty = true;
                  repeat = c;
                });
              }
            }, repeat != null),
          if (!simple && kind != EntryKind.transfer && !debt && chosen != null && repeat == null && !unitsMode)
            ('qe.split', Icons.call_split_rounded, split == null ? s.split : s.splitN(split!.length), () async {
              final r = await showSplitSheet(context, ref,
                  kind: _kindKey, firstCategoryId: chosen!.id, totalCents: cents, currency: currency, current: split);
              if (r != null) {
                setState(() {
                  _dirty = true;
                  split = r.length > 1 ? r : null;
                });
              }
            }, split != null),
          if (!simple && !debt && repeat == null)
            ('qe.details', Icons.more_horiz_rounded, details.count == 0 ? s.details : s.detailsN(details.count), () async {
              final r = await showDetailsSheet(context, ref, details);
              if (r != null) {
                setState(() {
                  _dirty = true;
                  details = r;
                });
              }
            }, details.count > 0),
        ])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GuideTarget(o.$1, child: _OptionButton(icon: o.$2, label: o.$3, onTap: o.$4, active: o.$5)),
            ),
          ),
      ]),
      if (showNote) ...[
        const SizedBox(height: 10),
        TextField(
          autofocus: true,
          controller: noteCtrl,
          onChanged: (v) {
            note = v;
            _dirty = true;
          },
          onSubmitted: (_) => setState(() => showNote = false),
          textCapitalization: TextCapitalization.sentences,
          style: T.tx(15, FontWeight.w500, T.text),
          decoration: InputDecoration(hintText: newDebt ? s.debtConceptHint : s.note, isDense: true),
        ),
      ],
    ];
    final keypad = Expanded(
        child: GuideTarget('qe.keypad', child: LayoutBuilder(builder: (context, c) {
          final h = (c.maxHeight - 3 * 8) / 4;
          return GridView.count(
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 4,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: ((c.maxWidth - 3 * 8) / 4) / h.clamp(44, 200),
            children: [
              for (final k in keys)
                _Key(
                  label: k,
                  isOp: '+−×÷'.contains(k),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    setState(() {
                      _dirty = true;
                      expr = expr.press(k);
                    });
                  },
                  onLongPress: k == '⌫'
                      ? () => setState(() {
                            _dirty = true;
                            expr = const AmountExpression();
                          })
                      : null,
                ),
            ],
          );
        })),
      );
    final VoidCallback? onSave = (unitsMode ? expr.value > 0 : cents > 0) && !saving && (!debt || from != null)
        ? () => debt ? _saveDebt(accounts, jar) : _save(accounts, jar)
        : null;
    final saveButton = GuideTarget('qe.save', child: SizedBox(
        height: 56,
        child: FilledButton(
          onPressed: onSave,
          style: FilledButton.styleFrom(
            backgroundColor: a.color,
            foregroundColor: a.ink,
            disabledBackgroundColor: T.surf2,
            disabledForegroundColor: T.textDim,
            textStyle: T.tx(17, FontWeight.w800),
          ),
          child: Text(unitsMode ? (expr.value > 0 ? '$verb · $shown' : verb) : (cents > 0 ? '$verb · ${Money.format(cents, currency, locale: locale)}' : verb)),
        ),
      ));
    // Con teclado (ordenador, tablet con teclado): cifras, coma o punto, operaciones, borrar e Intro para guardar.
    // Si se está escribiendo en un campo de texto (la nota…), las teclas son de ese campo: en Android la tecla de borrar
    // del teclado del móvil también llega aquí, y borraba el importe en vez de la nota.
    KeyEventResult onKey(FocusNode node, KeyEvent e) {
      if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
      if (_typingInTextField(node)) return KeyEventResult.ignored;
      final k = switch (e.logicalKey) {
        LogicalKeyboardKey.backspace => '⌫',
        LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => '=',
        _ => switch (e.character) {
            final c? when RegExp(r'^[0-9]$').hasMatch(c) => c,
            ',' || '.' => ',',
            '+' => '+',
            '-' => '−',
            '*' || 'x' => '×',
            '/' => '÷',
            _ => null,
          },
      };
      if (k == null) return KeyEventResult.ignored;
      if (k == '=') {
        if (e is KeyDownEvent) onSave?.call();
        return KeyEventResult.handled;
      }
      setState(() {
        _dirty = true;
        expr = expr.press(k);
      });
      return KeyEventResult.handled;
    }

    // Móvil en horizontal: los datos a la izquierda y el teclado a la derecha (si no, no cabe en altura).
    final size = MediaQuery.sizeOf(context);
    return Focus(autofocus: true, onKeyEvent: onKey, child: _amountLayout(size, topWidgets, keypad, saveButton));
  }

  Widget _amountLayout(Size size, List<Widget> topWidgets, Widget keypad, Widget saveButton) {
    if (size.width > size.height && size.height < 520) {
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: topWidgets))),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [keypad, const SizedBox(height: 8), saveButton])),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ...topWidgets,
      const SizedBox(height: 12),
      keypad,
      const SizedBox(height: 12),
      saveButton,
    ]);
  }
}

/// Cuadrícula de categorías (4 columnas): icono 56 + hasta 2 líneas de texto, respetando el tamaño de letra del sistema.
SliverGridDelegate _catGridDelegate(BuildContext context) => SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 4,
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      mainAxisExtent: 6 + 56 + 8 + 2 * MediaQuery.textScalerOf(context).scale(12) * 1.4 + 10,
    );

/// Datos para abrir la entrada rápida ya rellena: al duplicar o editar un movimiento, o el borrador guardado.
/// Al duplicar, la fecha no se copia: siempre es hoy.
class EntryDraft {
  final EntryKind kind;
  final String? categoryId;
  final String? accountId;
  final String? toAccountId;
  final int amountCents;
  final String note;

  /// Si se edita un movimiento existente: su id (se guarda encima) y su fecha.
  final String? editTxnId;
  final DateTime? date;

  /// Hora `HH:MM` (null = sin hora).
  final String? time;

  /// Reparto entre categorías del original (categoría, céntimos) y de dónde copiar beneficiario y etiquetas.
  final List<(String, int)>? split;
  final String? sourceTxnId;

  /// Unidades del original (en la escala de su activo), si se apuntó por unidades.
  final int? unitsMinor;

  // ── Solo en el borrador guardado ──
  /// Lo escrito en el teclado tal cual («12+3», «0,0005» en unidades).
  final String? exprText;
  final bool inUnits;
  final String? jarId;
  final String payee;
  final List<String> tagIds;

  /// Deuda: la persona (o el nombre de una nueva), qué pasaba, la deuda elegida y la fecha límite.
  final String? contactId;
  final String? personName;
  final DebtAction? debtAction;
  final String? debtAccountId;
  final DateTime? dueDate;

  const EntryDraft(
      {required this.kind,
      this.categoryId,
      this.accountId,
      this.toAccountId,
      this.amountCents = 0,
      this.note = '',
      this.editTxnId,
      this.date,
      this.time,
      this.split,
      this.sourceTxnId,
      this.unitsMinor,
      this.exprText,
      this.inUnits = false,
      this.jarId,
      this.payee = '',
      this.tagIds = const [],
      this.contactId,
      this.personName,
      this.debtAction,
      this.debtAccountId,
      this.dueDate});

  bool get isEdit => editTxnId != null;

  /// Texto del teclado para un importe en céntimos: 1250 → «12,5», 1205 → «12,05», 1200 → «12».
  String get amountText {
    if (amountCents <= 0) return '0';
    final euros = amountCents ~/ 100;
    final cents = amountCents % 100;
    if (cents == 0) return '$euros';
    final dec = cents.toString().padLeft(2, '0');
    return '$euros,${dec.endsWith('0') ? dec[0] : dec}';
  }

  Map<String, Object?> toJson() => {
        'v': 1,
        'kind': kind.name,
        'cat': ?categoryId,
        'acc': ?accountId,
        'to': ?toAccountId,
        'cents': amountCents,
        'expr': ?exprText,
        if (inUnits) 'units': true,
        if (note.isNotEmpty) 'note': note,
        if (date != null) 'date': dateKey(date!),
        if (time != null) 'time': time,
        if (split != null) 'split': [for (final (c, v) in split!) [c, v]],
        'jar': ?jarId,
        if (payee.isNotEmpty) 'payee': payee,
        if (tagIds.isNotEmpty) 'tags': tagIds,
        'contact': ?contactId,
        'person': ?personName,
        if (debtAction != null) 'action': debtAction!.name,
        'debt': ?debtAccountId,
        if (dueDate != null) 'due': dateKey(dueDate!),
      };

  static EntryDraft? fromJson(Map<String, Object?> j) {
    final kind = EntryKind.values.where((k) => k.name == j['kind']).firstOrNull;
    if (kind == null) return null;
    DateTime? day(Object? v) => v is String ? DateTime.tryParse(v) : null;
    return EntryDraft(
      kind: kind,
      categoryId: j['cat'] as String?,
      accountId: j['acc'] as String?,
      toAccountId: j['to'] as String?,
      amountCents: (j['cents'] as num?)?.toInt() ?? 0,
      exprText: j['expr'] as String?,
      inUnits: j['units'] == true,
      note: j['note'] as String? ?? '',
      date: day(j['date']),
      time: j['time'] is String && RegExp(r'^\d{2}:\d{2}$').hasMatch(j['time'] as String) ? j['time'] as String : null,
      split: (j['split'] as List?)?.map((p) => ((p as List)[0] as String, (p[1] as num).toInt())).toList(),
      jarId: j['jar'] as String?,
      payee: j['payee'] as String? ?? '',
      tagIds: [for (final t in (j['tags'] as List?) ?? const []) t as String],
      contactId: j['contact'] as String?,
      personName: j['person'] as String?,
      debtAction: DebtAction.values.where((a) => a.name == j['action']).firstOrNull,
      debtAccountId: j['debt'] as String?,
      dueDate: day(j['due']),
    );
  }
}

/// El borrador de la entrada rápida (uno a la vez). Solo de este móvil: no viaja en las copias ni se sincroniza.
class QuickDraftNotifier extends Notifier<EntryDraft?> {
  static const key = 'qeDraft';
  bool _touched = false;

  @override
  EntryDraft? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    try {
      final raw = (await ref.read(repositoryProvider).readPrefs())[key];
      if (_touched || raw == null || raw.isEmpty) return;
      state = EntryDraft.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    } catch (_) {
      // Un borrador ilegible no debe estorbar.
    }
  }

  Future<void> save(EntryDraft d) {
    _touched = true;
    state = d;
    return ref.read(repositoryProvider).setPref(key, jsonEncode(d.toJson()));
  }

  Future<void> clear() async {
    _touched = true;
    if (state == null) return;
    state = null;
    await ref.read(repositoryProvider).setPref(key, '');
  }
}

final quickDraftProvider = NotifierProvider<QuickDraftNotifier, EntryDraft?>(QuickDraftNotifier.new);

/// Ajustes de la entrada rápida: guardar borrador al salir y deslizar para cambiar de tipo (los dos activos de inicio).
class QuickEntryOptionsNotifier extends Notifier<({bool drafts, bool swipe, bool askTime})> {
  bool _touched = false;

  @override
  ({bool drafts, bool swipe, bool askTime}) build() {
    _load();
    return (drafts: true, swipe: true, askTime: true);
  }

  Future<void> _load() async {
    try {
      final p = await ref.read(repositoryProvider).readPrefs();
      if (!_touched) state = (drafts: p['qeDrafts'] != '0', swipe: p['qeSwipe'] != '0', askTime: p['qeAskTime'] != '0');
    } catch (_) {}
  }

  Future<void> setDrafts(bool v) async {
    _touched = true;
    state = (drafts: v, swipe: state.swipe, askTime: state.askTime);
    try {
      await ref.read(repositoryProvider).setPref('qeDrafts', v ? '1' : '0');
      if (!v) await ref.read(quickDraftProvider.notifier).clear();
    } catch (e, st) {
      DebugLog.error('ajustes', e, st);
    }
  }

  /// Al guardar algo sin hora: preguntar si poner la de ahora, elegir una o dejarlo sin hora.
  Future<void> setAskTime(bool v) async {
    _touched = true;
    state = (drafts: state.drafts, swipe: state.swipe, askTime: v);
    try {
      await ref.read(repositoryProvider).setPref('qeAskTime', v ? '1' : '0');
    } catch (e, st) {
      DebugLog.error('ajustes', e, st);
    }
  }

  Future<void> setSwipe(bool v) async {
    _touched = true;
    state = (drafts: state.drafts, swipe: v, askTime: state.askTime);
    try {
      await ref.read(repositoryProvider).setPref('qeSwipe', v ? '1' : '0');
    } catch (e, st) {
      DebugLog.error('ajustes', e, st);
    }
  }
}

final quickEntryOptionsProvider =
    NotifierProvider<QuickEntryOptionsNotifier, ({bool drafts, bool swipe, bool askTime})>(QuickEntryOptionsNotifier.new);

/// «Gasto · Supermercado · 12,50 €» / «Deuda · Juan · 20,00 €»: para la barra del borrador.
String draftSummary(S s, EntryDraft d, List<Category> cats, String currency, String locale) {
  final kind = switch (d.kind) {
    EntryKind.expense => s.expense,
    EntryKind.income => s.incomeOne,
    EntryKind.transfer => s.transferShort,
    EntryKind.debt => s.debtShort,
  };
  final what = d.kind == EntryKind.debt ? d.personName : cats.where((c) => c.id == d.categoryId).firstOrNull?.name;
  final amount = d.inUnits
      ? (d.exprText != null && d.exprText != '0' ? d.exprText : null)
      : (d.amountCents > 0 ? Money.format(d.amountCents, currency, locale: locale) : null);
  return [kind, ?what, ?amount].join(' · ');
}

class _CatCell extends StatelessWidget {
  final String name;
  final Widget icon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _CatCell({required this.name, required this.icon, required this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(children: [
            icon,
            const SizedBox(height: 8),
            WordSafeText(name, style: T.tx(12, FontWeight.w600, T.text)),
          ]),
        ),
      );
}

class _AccountBox extends StatelessWidget {
  final String label;
  final String name;
  final VoidCallback onTap;
  const _AccountBox({required this.label, required this.name, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: T.surf1,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.centerLeft,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: T.tx(11, FontWeight.w500, T.textDim)),
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text)),
            ]),
          ),
        ),
      );
}

class _Key extends StatelessWidget {
  final String label;
  final bool isOp;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _Key({required this.label, required this.isOp, required this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final a = context.accent;
    final isDel = label == '⌫';
    return Material(
      color: isOp || isDel ? T.surf2 : T.surf1,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Center(
          child: isDel
              ? Icon(Icons.backspace_outlined, color: T.text, semanticLabel: context.s.delete)
              : Text(label, style: T.tx(24, FontWeight.w600, isOp ? a.light : T.text)),
        ),
      ),
    );
  }
}

/// Unidades en texto para el teclado: 2000 (escala 8) → «0,00002».
String unitsText(int minor, int scale) {
  var t = (minor / _pow10(scale)).toStringAsFixed(scale.clamp(0, 8));
  if (t.contains('.')) t = t.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  return t.replaceAll('.', ',');
}

num _pow10(int n) {
  var v = 1;
  for (var i = 0; i < n; i++) {
    v *= 10;
  }
  return v;
}

/// La cuenta del movimiento, destacada: icono y color como en Saldo.
class _AccountField extends StatelessWidget {
  final Account account;
  final String label;
  final VoidCallback onTap;
  const _AccountField({required this.account, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: T.surf1,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 7, 10, 7),
            child: Row(children: [
              TonalIcon(account.icon, accountColor(account), size: 36, radius: 12),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(label, style: T.tx(11, FontWeight.w600, T.textDim)),
                  Text(account.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(15, FontWeight.w800, T.text)),
                ]),
              ),
              Icon(Icons.expand_more_rounded, color: T.textDim),
            ]),
          ),
        ),
      );
}

/// Dinero o unidades de la cripto/fondo: dos opciones, la elegida resaltada con el color de cripto.
class _UnitsToggle extends StatelessWidget {
  final String money, unit;
  final bool units;
  final ValueChanged<bool> onChanged;
  const _UnitsToggle({required this.money, required this.unit, required this.units, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = T.categoryColor(2);
    Widget seg(String label, bool v) {
      final on = units == v;
      return Semantics(
        button: true,
        selected: on,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onChanged(v),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            constraints: const BoxConstraints(minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? c.withValues(alpha: 0.22) : Colors.transparent, borderRadius: BorderRadius.circular(12)),
            child: Text(label, style: T.tx(14, FontWeight.w800, on ? c : T.textDim)),
          ),
        ),
      );
    }

    return Container(
      height: 50,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: T.surf1, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.withValues(alpha: 0.45))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [seg(money, false), seg(unit, true)]),
    );
  }
}

/// Opción secundaria al apuntar (fecha, nota, repetir…): todas iguales, en fila.
class _OptionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  const _OptionButton({required this.icon, required this.label, required this.onTap, this.active = false});

  @override
  Widget build(BuildContext context) {
    final a = context.accent;
    return Material(
      color: active ? a.container : T.surf1,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 19, color: active ? a.light : T.textDim),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              // Una palabra corta (Repetir, Detalles) se reduce para verse entera; un texto largo (la nota) se corta.
              child: !label.contains(' ') && label.length <= 12
                  ? FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: T.tx(11.5, FontWeight.w700, active ? a.light : T.text)))
                  : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(11.5, FontWeight.w700, active ? a.light : T.text)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Si el foco está en un campo de texto por debajo de [node] (la nota, un buscador…): entonces las teclas son suyas.
bool _typingInTextField(FocusNode node) {
  final f = FocusManager.instance.primaryFocus;
  if (f == null || f == node) return false;
  final ctx = f.context;
  return ctx != null && (ctx.widget is EditableText || ctx.findAncestorStateOfType<EditableTextState>() != null);
}
