import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/reminders.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';

/// Avisos del sistema (SPEC §8): programados, recibos, intereses por confirmar y deudas. Se programan de nuevo
/// cada vez que cambian los datos o los ajustes; desde el aviso se puede marcar pagado o dejarlo para mañana.
class Notifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Último error al iniciar o programar (se enseña en Más → Avisos para poder diagnosticarlo).
  static String? lastError;
  static bool get ready => _ready;

  static Future<void> init(Repository repo) async {
    if (kIsWeb) return; // en el navegador no hay avisos del sistema
    try {
      tzdata.initializeTimeZones();
      final local = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(local.identifier));
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_tupu')),
        onDidReceiveNotificationResponse: (r) => handleResponse(repo, r),
        onDidReceiveBackgroundNotificationResponse: notificationBackground,
      );
      _ready = true;
    } catch (e) {
      _ready = false; // sin plugin (tests) o sin zona horaria: la app funciona igual, sin avisos
      lastError = '$e';
      debugPrint('TupuCash avisos: no se pudo iniciar: $e');
    }
  }

  /// Android 13+: pide permiso para mostrar avisos (una sola vez; [force]: aunque ya se pidiera, desde el tutorial).
  static Future<void> askPermissionOnce(Repository repo, {bool force = false}) async {
    if (kIsWeb) return;
    if (!_ready) return;
    final prefs = await repo.readPrefs();
    if (prefs['notifAsked'] == '1' && !force) return;
    await repo.setPref('notifAsked', '1');
    try {
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    } catch (_) {}
  }

  /// Borra los avisos programados y programa los de los próximos días según los ajustes.
  static Future<int> reschedule(Repository repo, String lang) async {
    if (kIsWeb) return 0;
    if (!_ready) return 0;
    final s = S(lang);
    final rules = await repo.remindRules();
    final list = await planReminders(repo, rules);
    await _plugin.cancelAllPendingNotifications();
    var exact = false;
    try {
      exact = await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.canScheduleExactNotifications() ?? false;
    } catch (_) {}
    for (final r in list) {
      final days = DateTime(parseDateKey(r.dueDate).year, parseDateKey(r.dueDate).month, parseDateKey(r.dueDate).day)
          .difference(DateTime(r.when.year, r.when.month, r.when.day))
          .inDays;
      final when = days == 0 ? s.remindToday : (days == 1 ? s.remindTomorrow : s.remindInDays(days));
      final amount = Money.format(r.amountMinor, r.currency, locale: lang);
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          'reminders_${r.kind}',
          s.remindKindName(r.kind),
          channelDescription: s.remindKindSub(r.kind),
          icon: 'ic_stat_tupu',
          importance: Importance.high,
          priority: Priority.high,
          actions: r.txnId == null
              ? null
              : [
                  AndroidNotificationAction('paid', s.markPaidShort),
                  AndroidNotificationAction('snooze', s.snoozeTomorrow),
                ],
        ),
      );
      try {
        await _plugin.zonedSchedule(
          id: r.id,
          scheduledDate: tz.TZDateTime.from(r.when, tz.local),
          notificationDetails: details,
          // A su hora exacta si el móvil lo permite; si no, Android lo da dentro de la hora siguiente.
          androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
          title: '$when · ${r.title.isEmpty ? s.remindKindName(r.kind) : r.title}',
          body: '$amount · ${r.jarName}',
          payload: r.txnId == null ? null : 'txn:${r.txnId}',
        );
      } catch (e) {
        lastError = '$e';
        debugPrint('TupuCash avisos: no se pudo programar: $e');
      }
    }
    return list.length;
  }

  /// Botones del aviso: «Pagado» (se apunta hoy) o «Mañana» (se mueve un día).
  static Future<void> handleResponse(Repository repo, NotificationResponse r) async {
    final payload = r.payload;
    if (payload == null || !payload.startsWith('txn:')) return;
    final id = payload.substring(4);
    final today = DateTime.now();
    if (r.actionId == 'paid') {
      await repo.markPaid(id, date: dateKey(today));
    } else if (r.actionId == 'snooze') {
      await repo.reschedule(id, dateKey(addDays(today, 1)));
    }
  }
}

/// Botones pulsados con la app cerrada: se abre la base de datos en segundo plano, se aplica y se cierra.
@pragma('vm:entry-point')
Future<void> notificationBackground(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  final db = AppDatabase();
  try {
    await Notifications.handleResponse(Repository(db), r);
  } finally {
    await db.close();
  }
}
