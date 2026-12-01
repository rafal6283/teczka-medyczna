import 'package:flutter_test/flutter_test.dart';
import 'package:teczka_zdrowia/analysis/checkups.dart';

void main() {
  test('badania okresowe: zaległe, wkrótce, w porządku, brak wyniku', () {
    final now = DateTime(2026, 12, 1);
    final res = [
      ('HGB', DateTime(2025, 10, 5)), // morfologia > 12 mies. temu → zaległa
      ('LDL', DateTime(2025, 12, 20)), // lipidogram – termin za < 30 dni
      ('TSH', DateTime(2026, 6, 1)), // w porządku
    ];
    final st = checkupStatus(res, CheckupPrefs.defaults(), now);
    CheckupStatus of(String id) => st.firstWhere((c) => c.def.id == id);
    expect(of('morf').state, CheckupState.due);
    expect(of('lipid').state, CheckupState.soon);
    expect(of('tsh').state, CheckupState.ok);
    expect(of('glu').state, CheckupState.never);
    expect(st.first.def.id, 'morf');
    final six = CheckupPrefs({'tsh'}, {'tsh': 3});
    expect(checkupStatus(res, six, now).single.state, CheckupState.due);
    expect(addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
    expect(CheckupPrefs.fromJson(six.toJson()).monthsOf(checkupDefs.firstWhere((d) => d.id == 'tsh')), 3);
  });
}
