import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/ids.dart';
import 'backup.dart' show isPortableSetting;
import 'db.dart';
import 'repository.dart';

/// QIF (Quicken) de una lista de movimientos: una sola cuenta «Bank»; las transferencias, con la otra cuenta entre
/// corchetes y las categorías como «Padre:Hija».
String toQif(List<TxnView> views) {
  final b = StringBuffer('!Type:Bank\n');
  for (final v in views) {
    final d = parseDateKey(v.txn.date);
    b.writeln('D${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}/${d.year}');
    b.writeln('T${(v.displayMinor / 100).toStringAsFixed(2)}');
    if (v.txn.note.isNotEmpty) b.writeln('P${v.txn.note}');
    if (v.txn.kind == 'transfer') {
      b.writeln('L[${v.toAccount?.name ?? ''}]');
    } else if (v.category != null) {
      b.writeln('L${v.parentCategory != null ? '${v.parentCategory!.name}:' : ''}${v.category!.name}');
    }
    if (v.account != null) b.writeln('M${v.account!.name}');
    b.writeln('^');
  }
  return b.toString();
}

/// PDF con una tabla de movimientos (fecha, concepto, cuenta, importe) y el total. [font]: la de la app (acentos y €).
Future<Uint8List> toPdf({
  required String title,
  required String subtitle,
  required List<TxnView> views,
  required String Function(TxnView) concept,
  required String Function(int minor, String currency) money,
  required List<String> headers, // fecha, concepto, cuenta, importe
  required String totalLabel,
  pw.Font? font,
  pw.Font? bold,
}) async {
  final doc = pw.Document(theme: font == null ? null : pw.ThemeData.withFont(base: font, bold: bold ?? font));
  final total = views.where((v) => v.txn.kind != 'transfer').fold(0, (a, v) => a + v.displayMinor);
  final cur = views.isEmpty ? 'EUR' : views.first.currency;
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    header: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(title, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
      pw.Text(subtitle, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
      pw.SizedBox(height: 10),
    ]),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('TupuCash · ${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
    ),
    build: (ctx) => [
      pw.TableHelper.fromTextArray(
        headers: headers,
        data: [
          for (final v in views)
            [v.txn.date, concept(v), v.account?.name ?? '', money(v.displayMinor, v.currency)],
        ],
        headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
        cellStyle: const pw.TextStyle(fontSize: 9),
        headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
        columnWidths: {0: const pw.FixedColumnWidth(62), 1: const pw.FlexColumnWidth(3), 2: const pw.FlexColumnWidth(1.4), 3: const pw.FixedColumnWidth(80)},
        cellAlignments: {3: pw.Alignment.centerRight},
      ),
      pw.SizedBox(height: 8),
      pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('$totalLabel: ${money(total, cur)}', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
      ),
    ],
  ));
  return doc.save();
}

/// Exportación completa para migrar (a un servidor u otra app): un .zip con `data.json` (todas las tablas, fila a fila,
/// con los nombres de columna de la base de datos), `settings.json` (los ajustes que viajan) y la carpeta
/// `attachments/` con las fotos.
Future<File> exportAll(AppDatabase db, Directory outDir, {Directory? attachmentsBase, DateTime? now}) async {
  final (name, zip) = await exportAllBytes(db, attachmentsBase: attachmentsBase, now: now);
  final out = File('${outDir.path}/$name');
  await out.writeAsBytes(zip, flush: true);
  return out;
}

/// Lo mismo que [exportAll], como (nombre del fichero, bytes del zip). Sin [attachmentsBase] (navegador), sin fotos.
Future<(String, Uint8List)> exportAllBytes(AppDatabase db, {Directory? attachmentsBase, DateTime? now}) async {
  final tables = <String, List<Map<String, Object?>>>{};
  for (final t in db.allTables) {
    if (t.actualTableName == 'prefs') continue; // los ajustes van aparte, solo los que viajan (settings.json)
    final rows = await db.customSelect('SELECT * FROM "${t.actualTableName}"').get();
    tables[t.actualTableName] = [for (final r in rows) r.data];
  }
  final data = jsonEncode({
    'format': 'tupucash-export',
    'version': 1,
    'schema': db.schemaVersion,
    'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'tables': tables,
  });
  final prefs = {
    for (final r in await db.customSelect('SELECT key, value FROM prefs').get())
      if (isPortableSetting(r.read<String>('key'))) r.read<String>('key'): r.read<String>('value'),
  };
  final archive = Archive()
    ..addFile(ArchiveFile.string('data.json', data))
    ..addFile(ArchiveFile.string('settings.json', const JsonEncoder.withIndent('  ').convert(prefs)));
  final dir = attachmentsBase == null ? null : Directory('${attachmentsBase.path}/attachments');
  if (dir != null && await dir.exists()) {
    await for (final f in dir.list()) {
      if (f is File) {
        final bytes = await f.readAsBytes();
        archive.addFile(ArchiveFile('attachments/${f.uri.pathSegments.last}', bytes.length, bytes));
      }
    }
  }
  final zip = ZipEncoder().encode(archive);
  return ('TupuCash-export-${dateKey(now ?? DateTime.now())}.zip', Uint8List.fromList(zip));
}
