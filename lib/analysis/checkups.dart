// Badania okresowe: kiedy ostatnio (z wyników w Teczce) i kiedy następne – czysty Dart, testowany w CI.

/// Rodzaj badania okresowego: parametry, po których rozpoznajemy, że zostało zrobione.
class CheckupDef {
  final String id;
  final String name;
  final Set<String> keys;
  final int months; // domyślny odstęp
  final bool onByDefault;
  const CheckupDef(this.id, this.name, this.keys, this.months, {this.onByDefault = true});
}

const checkupDefs = [
  CheckupDef('morf', 'Morfologia krwi', {'WBC', 'HGB', 'PLT', 'RBC'}, 12),
  CheckupDef('lipid', 'Lipidogram', {'CHOL', 'LDL', 'HDL', 'TG'}, 12),
  CheckupDef('glu', 'Glukoza na czczo', {'GLU', 'HBA1C', 'HBA1C_IFCC'}, 12),
  CheckupDef('crea', 'Kreatynina i eGFR', {'CREA', 'EGFR'}, 12),
  CheckupDef('liver', 'Próby wątrobowe (ALT, AST)', {'ALT', 'AST', 'GGT'}, 12),
  CheckupDef('tsh', 'TSH', {'TSH'}, 12),
  CheckupDef('ions', 'Elektrolity (sód, potas)', {'NA', 'K'}, 12, onByDefault: false),
  CheckupDef('vitd', 'Witamina D', {'VITD'}, 12, onByDefault: false),
  CheckupDef('ferr', 'Żelazo i ferrytyna', {'FE', 'FERR'}, 12, onByDefault: false),
  CheckupDef('psa', 'PSA', {'PSA', 'FPSA'}, 12, onByDefault: false),
  CheckupDef('fobt', 'Krew utajona w kale', {'FOBT'}, 24, onByDefault: false),
];

/// Ustawienia jednej osoby: włączone badania i własne odstępy (miesiące).
class CheckupPrefs {
  final Set<String> on;
  final Map<String, int> months;
  const CheckupPrefs(this.on, this.months);

  factory CheckupPrefs.defaults() => CheckupPrefs({for (final d in checkupDefs) if (d.onByDefault) d.id}, const {});

  factory CheckupPrefs.fromJson(Map<String, dynamic> j) => CheckupPrefs(
        {for (final x in (j['on'] as List? ?? const [])) '$x'},
        {for (final e in ((j['months'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()},
      );

  Map<String, dynamic> toJson() => {'on': on.toList()..sort(), 'months': months};

  int monthsOf(CheckupDef d) => months[d.id] ?? d.months;
}

enum CheckupState { never, ok, soon, due }

class CheckupStatus {
  final CheckupDef def;
  final DateTime? last;
  final DateTime? next;
  final CheckupState state;
  const CheckupStatus(this.def, this.last, this.next, this.state);
}

DateTime addMonths(DateTime d, int m) {
  final y = d.year + (d.month - 1 + m) ~/ 12;
  final mo = (d.month - 1 + m) % 12 + 1;
  final last = DateTime(y, mo + 1, 0).day;
  return DateTime(y, mo, d.day > last ? last : d.day);
}

/// Stan badań włączonych w [prefs] na podstawie dat wyników ([key, date]). „Wkrótce” = w ciągu 30 dni.
List<CheckupStatus> checkupStatus(Iterable<(String, DateTime)> results, CheckupPrefs prefs, DateTime now) {
  final out = <CheckupStatus>[];
  for (final d in checkupDefs) {
    if (!prefs.on.contains(d.id)) continue;
    DateTime? last;
    for (final (k, t) in results) {
      if (d.keys.contains(k) && (last == null || t.isAfter(last))) last = t;
    }
    if (last == null) {
      out.add(CheckupStatus(d, null, null, CheckupState.never));
      continue;
    }
    final next = addMonths(last, prefs.monthsOf(d));
    final state = !next.isAfter(now)
        ? CheckupState.due
        : next.difference(now).inDays <= 30
            ? CheckupState.soon
            : CheckupState.ok;
    out.add(CheckupStatus(d, last, next, state));
  }
  const order = {CheckupState.due: 0, CheckupState.soon: 1, CheckupState.never: 2, CheckupState.ok: 3};
  out.sort((a, b) {
    final c = order[a.state]!.compareTo(order[b.state]!);
    if (c != 0) return c;
    return (a.next ?? now).compareTo(b.next ?? now);
  });
  return out;
}
