import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../analysis/checkups.dart';
import 'db.dart';
import 'meds.dart';

/// Codzienne przypomnienia o dawkach leków (o godzinach z listy leków).
class MedNotify {
  static final _p = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static const _base = 5000;
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails('leki', 'Leki', channelDescription: 'Przypomnienia o dawkach leków', importance: Importance.high),
    iOS: DarwinNotificationDetails(),
  );

  static Future<void> init() async {
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      var name = 'Europe/Warsaw';
      try {
        name = await FlutterTimezone.getLocalTimezone();
      } catch (_) {}
      try {
        tz.setLocalLocation(tz.getLocation(name));
      } catch (_) {
        tz.setLocalLocation(tz.getLocation('Europe/Warsaw'));
      }
      await _p.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ));
      _ready = true;
    } catch (e) {
      debugPrint('Powiadomienia: $e');
    }
  }

  static Future<bool> requestPermission() async {
    await init();
    final a = _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (a != null) return await a.requestNotificationsPermission() ?? false;
    final i = _p.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (i != null) return await i.requestPermissions(alert: true, sound: true) ?? false;
    return false;
  }

  /// Przelicza przypomnienia od nowa: jedno powiadomienie dziennie na godzinę dawki (leki z tej godziny razem).
  static Future<void> reschedule() async {
    await init();
    if (!_ready) return;
    try {
      for (var i = 0; i < 64; i++) {
        await _p.cancel(_base + i);
      }
      final profiles = {for (final p in await AppDb.I.getProfiles()) p.id: p.name};
      final byTime = <String, List<String>>{};
      for (final m in await AppDb.I.allActiveMeds()) {
        if (!m.remind) continue;
        for (final t in m.times) {
          final who = profiles.length > 1 ? ' (${profiles[m.profileId] ?? ''})' : '';
          (byTime[t] ??= []).add('${m.name}${m.dose.isEmpty ? '' : ' ${m.dose}'}$who');
        }
      }
      var id = _base;
      final now = tz.TZDateTime.now(tz.local);
      for (final e in (byTime.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).take(60)) {
        final hm = e.key.split(':');
        var when = tz.TZDateTime(tz.local, now.year, now.month, now.day, int.parse(hm[0]), int.parse(hm[1]));
        if (when.isBefore(now)) when = when.add(const Duration(days: 1));
        await _p.zonedSchedule(id++, 'Leki – ${e.key}', e.value.join(', '), when, _details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, matchDateTimeComponents: DateTimeComponents.time);
      }
    } catch (e) {
      debugPrint('Przypomnienia o lekach: $e');
    }
  }

  static const _checkBase = 6000;
  static const _checkDetails = NotificationDetails(
    android: AndroidNotificationDetails('badania', 'Badania okresowe',
        channelDescription: 'Przypomnienia o badaniach okresowych i zaleconych kontrolach'),
    iOS: DarwinNotificationDetails(),
  );

  /// Przypomnienia o badaniach okresowych (zaległe – jutro o 10:00, pozostałe – w dniu terminu) i zaleconych
  /// kontrolach z opisów lekarza (3 dni wcześniej).
  static Future<void> rescheduleCheckups() async {
    await init();
    if (!_ready) return;
    try {
      for (var i = 0; i < 80; i++) {
        await _p.cancel(_checkBase + i);
      }
      final prefsAll = await SharedPreferences.getInstance();
      final profiles = await AppDb.I.getProfiles();
      final now = DateTime.now();
      var id = _checkBase;
      tz.TZDateTime at(DateTime d) => tz.TZDateTime(tz.local, d.year, d.month, d.day, 10);
      final tomorrow = at(now.add(const Duration(days: 1)));
      for (final p in profiles) {
        final who = profiles.length > 1 ? ' – ${p.name}' : '';
        final raw = prefsAll.getString('checkups_${p.id}');
        final prefs = raw == null ? CheckupPrefs.defaults() : CheckupPrefs.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        final res = [for (final r in await AppDb.I.getResults(p.id!)) (r.key, r.date)];
        for (final c in checkupStatus(res, prefs, now)) {
          if (id >= _checkBase + 70 || c.next == null) continue;
          final when = c.state == CheckupState.due ? tomorrow : at(c.next!);
          await _p.zonedSchedule(id++, 'Czas na badanie: ${c.def.name}$who',
              'Ostatnio ${c.last!.day.toString().padLeft(2, '0')}.${c.last!.month.toString().padLeft(2, '0')}.${c.last!.year}', when, _checkDetails,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle);
        }
        for (final d in await AppDb.I.getDocuments(p.id!)) {
          final fu = d.followUp;
          if (fu == null || id >= _checkBase + 80) continue;
          final when = at(fu.subtract(const Duration(days: 3)));
          if (when.isBefore(tz.TZDateTime.now(tz.local))) continue;
          await _p.zonedSchedule(id++, 'Zalecona kontrola$who', '${d.title} – termin ${fu.day}.${fu.month}.${fu.year}', when,
              _checkDetails,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle);
        }
      }
    } catch (e) {
      debugPrint('Przypomnienia o badaniach: $e');
    }
  }
}
