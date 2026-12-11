import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'account_page.dart' show parseSigned;
import 'theme.dart';

/// Configurar una cuenta remunerada (SPEC §11.2). Rige desde hoy; no genera intereses hacia atrás.
Future<void> showInterestSheet(BuildContext context, WidgetRef ref, Account account, InterestRule? current) async {
  final s = context.s;
  final rate = TextEditingController(text: current?.rate.replaceAll('.', ',') ?? '');
  final wh = TextEditingController(
    text: current?.withholdingPct.replaceAll('.', ',') ?? (account.group == 'crypto' ? '0' : '19'),
  );
  final cap = TextEditingController(
    text: current?.capMinor == null ? '' : (current!.capMinor! / 100).toStringAsFixed(2).replaceAll('.', ','),
  );
  var rateType = current?.rateType ?? (account.group == 'crypto' ? 'period' : 'apy');
  var frequency = current?.frequency ?? (account.group == 'crypto' ? 'weekly' : 'monthly');
  var payDay = current?.payDay ?? 1;
  var compound = current?.compound ?? true;
  var basis = current?.basis ?? (account.group == 'crypto' ? 'end' : 'average');
  var confirm = !(current?.autoConfirm ?? false);
  // Remuneración compartida: con qué otras cuentas se junta el saldo y en cuál se ingresa el interés.
  final repo = ref.read(repositoryProvider);
  final candidates = await repo.poolCandidates(account);
  final blocked = await repo.poolBlocked(account);
  final blockedNames = blocked.map((a) => '«${a.name}»').join(', ');
  final pooled = {...?current?.pooled}..retainWhere((id) => candidates.any((a) => a.id == id));
  var recipient = account.id;
  // Promoción: el cambio de tipo ya apuntado (fin de la promoción), si lo hay.
  final next = current == null ? null : await repo.nextInterestRule(current.accountId);
  var promo = next != null;
  DateTime? promoEnd = next == null ? null : parseDateKey(next.validFrom);
  final afterRate = TextEditingController(text: next?.rate.replaceAll('.', ',') ?? '');
  var promoError = false;
  if (!context.mounted) return;

  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        // Opciones como fichas que pasan a otra línea si no caben (con letra grande, nada se corta).
        Widget seg<V>(List<(V, String)> items, V value, void Function(V) on) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (k, l) in items)
              ChoiceChip(label: Text(l), selected: value == k, onSelected: (_) => setState(() => on(k))),
          ],
        );
        final dayOptions = frequency == 'weekly'
            ? [for (var i = 1; i <= 7; i++) (i, s.weekdayNames[i - 1])]
            : [for (var i = 1; i <= 31; i++) (i, '$i')];
        if (!dayOptions.any((e) => e.$1 == payDay)) payDay = 1;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
          // El contenido se desplaza; «Guardar» queda siempre a la vista, abajo.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('${s.remunerated} · ${account.name}', style: T.tx(18, FontWeight.w800, T.text)),
                      const SizedBox(height: 16),
                      TextField(
                        controller: rate,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: s.interestRate, suffixText: '%'),
                      ),
                      const SizedBox(height: 8),
                      seg([('apy', s.rateApy), ('period', s.ratePeriod)], rateType, (v) => rateType = v),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: promo,
                        onChanged: (v) => setState(() => promo = v),
                        title: Text(s.promoQ, style: T.tx(15, FontWeight.w600, T.text)),
                        subtitle: Text(s.promoSub, style: T.tx(12, FontWeight.w500, T.textDim)),
                      ),
                      if (promo) ...[
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.event_rounded),
                          title: Text(s.promoEnds, style: T.tx(14, FontWeight.w600, T.text)),
                          trailing: Text(promoEnd == null ? s.promoPickDate : '${s.shortDate(promoEnd!)} ${promoEnd!.year}',
                              style: T.tx(14, FontWeight.w700, promoEnd == null ? T.warning : context.accent.color)),
                          onTap: () async {
                            final now = DateTime.now();
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate: promoEnd ?? DateTime(now.year, now.month + 3, now.day),
                              firstDate: DateTime(now.year, now.month, now.day + 1),
                              lastDate: DateTime(now.year + 10),
                            );
                            if (d != null) setState(() => promoEnd = d);
                          },
                        ),
                        TextField(
                          controller: afterRate,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: s.promoAfterRate, hintText: '0', suffixText: '%'),
                        ),
                        const SizedBox(height: 4),
                        if (promoError) Text(s.promoIncomplete, style: T.tx(12, FontWeight.w600, T.expense)),
                        Text(s.promoUnknownHint, style: T.tx(12, FontWeight.w500, T.textDim)),
                      ],
                      const SizedBox(height: 16),
                      Text(s.payFrequency, style: T.tx(13, FontWeight.w600, T.textDim)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (k, l) in [
                            ('daily', s.daily),
                            ('weekly', s.weekly),
                            ('monthly', s.monthly),
                            ('quarterly', s.quarterly),
                            ('yearly', s.yearly),
                          ])
                            ChoiceChip(
                              label: Text(l),
                              selected: frequency == k,
                              onSelected: (_) => setState(() => frequency = k),
                            ),
                        ],
                      ),
                      if (frequency != 'daily') ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int>(
                          initialValue: payDay,
                          decoration: InputDecoration(labelText: s.payDay),
                          items: [for (final (k, l) in dayOptions) DropdownMenuItem(value: k, child: Text(l))],
                          onChanged: (v) => setState(() => payDay = v ?? 1),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Text(s.basis, style: T.tx(13, FontWeight.w600, T.textDim)),
                      const SizedBox(height: 6),
                      seg([('average', s.basisAverage), ('end', s.basisEnd)], basis, (v) => basis = v),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: compound,
                        onChanged: (v) => setState(() => compound = v),
                        title: Text(s.compound, style: T.tx(15, FontWeight.w600, T.text)),
                        subtitle: Text(s.compoundHint, style: T.tx(12, FontWeight.w500, T.textDim)),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: wh,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(labelText: s.withholding, suffixText: '%'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: cap,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: s.cap,
                                hintText: s.capHint,
                                suffixText: Currencies.symbolOf(account.currency),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(s.sharedRemuneration, style: T.tx(13, FontWeight.w600, T.textDim)),
                      const SizedBox(height: 2),
                      Text(
                        candidates.isEmpty
                            ? (blocked.isEmpty
                                  ? s.sharedRemunerationNone(account.currency)
                                  : s.sharedRemunerationBlocked(account.currency, blockedNames))
                            : '${s.sharedRemunerationSub}${blocked.isEmpty ? '' : ' ${s.sharedRemunerationSomeBlocked(blockedNames)}'}',
                        style: T.tx(12, FontWeight.w500, T.textDim),
                      ),
                      if (candidates.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final a in candidates)
                              FilterChip(
                                label: Text(a.name),
                                selected: pooled.contains(a.id),
                                onSelected: (v) => setState(() {
                                  v ? pooled.add(a.id) : pooled.remove(a.id);
                                  if (!pooled.contains(recipient)) recipient = account.id;
                                }),
                              ),
                          ],
                        ),
                        if (pooled.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: recipient,
                            isExpanded: true,
                            decoration: InputDecoration(labelText: s.interestGoesTo),
                            items: [
                              for (final a in [account, ...candidates.where((c) => pooled.contains(c.id))])
                                DropdownMenuItem(
                                  value: a.id,
                                  child: Text(a.name, overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            onChanged: (v) => setState(() => recipient = v ?? account.id),
                          ),
                        ],
                      ],
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: confirm,
                        onChanged: (v) => setState(() => confirm = v),
                        title: Text(s.confirmYields, style: T.tx(15, FontWeight.w600, T.text)),
                        subtitle: Text(s.confirmYieldsHint, style: T.tx(12, FontWeight.w500, T.textDim)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  if (double.tryParse(rate.text.replaceAll(',', '.')) == null) return;
                  // Una promoción necesita cuándo acaba y un tipo de después que se entienda (vacío = 0 %).
                  final after = afterRate.text.replaceAll(',', '.').trim();
                  if (promo && (promoEnd == null || (after.isNotEmpty && double.tryParse(after) == null))) {
                    setState(() => promoError = true);
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                child: Text(s.save, style: T.tx(15, FontWeight.w800)),
              ),
            ],
          ),
        );
      },
    ),
  );
  if (ok != true) return;
  // La regla vive en la cuenta que recibe el interés; las demás del grupo van en su lista.
  final group = {account.id, ...pooled};
  if (recipient != account.id) await repo.removeInterestRule(account.id);
  await repo.setInterestRule(
    jarId: account.jarId,
    accountId: recipient,
    pooled: [
      for (final id in group)
        if (id != recipient) id,
    ],
    rate: rate.text.replaceAll(',', '.').trim(),
    rateType: rateType,
    frequency: frequency,
    payDay: payDay,
    compound: compound,
    basis: basis,
    withholdingPct: (wh.text.trim().isEmpty ? '0' : wh.text).replaceAll(',', '.').trim(),
    capMinor: parseSigned(cap.text),
    autoConfirm: !confirm,
    promoEnd: promo && promoEnd != null ? dateKey(promoEnd!) : null,
    afterRate: promo && promoEnd != null
        ? (afterRate.text.trim().isEmpty ? '0' : afterRate.text.replaceAll(',', '.').trim())
        : null,
  );
}

/// Texto corto de la remuneración para la ficha de cuenta.
String interestSummary(S s, InterestRule r, {InterestRule? next}) {
  final rate = '${r.rate.replaceAll('.', ',')} %${r.rateType == 'apy' ? ' TAE' : ''}';
  final freq = switch (r.frequency) {
    'daily' => s.daily,
    'weekly' => '${s.weekly} (${s.weekdayNames[(r.payDay - 1).clamp(0, 6)].toLowerCase()})',
    'quarterly' => s.quarterly,
    'yearly' => s.yearly,
    _ => '${s.monthly} (${r.payDay})',
  };
  final shared = r.pooled.isEmpty ? '' : ' · ${s.remunerationShared(r.pooled.length)}';
  final promo = next == null ? '' : ' · ${s.promoUntil(s.shortDate(parseDateKey(next.validFrom)), next.rate.replaceAll('.', ','))}';
  return s.remunerationSummary(rate, freq.toLowerCase()) + promo + shared;
}
