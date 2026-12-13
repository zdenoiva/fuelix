import 'package:flutter_test/flutter_test.dart';
import 'package:fuelix/domain/reminder_plan.dart';

void main() {
  test('STK is due 24 months after the last inspection', () {
    final plan = inspectionPlan('STK', DateTime(2024, 10, 12));
    expect(plan.dueDate, DateTime(2026, 10, 12));
    expect(plan.repeatMonths, 24);
    expect(plan.advanceDays, 30);
  });

  test('month maths clamps to the last day of short months', () {
    expect(addMonths(DateTime(2024, 1, 31), 1), DateTime(2024, 2, 29));
    expect(addMonths(DateTime(2023, 1, 31), 1), DateTime(2023, 2, 28));
    expect(addMonths(DateTime(2024, 11, 15), 3), DateTime(2025, 2, 15));
  });

  test('oil change is due after 12 months with a 15 000 km repeat', () {
    final plan = oilPlan('Olej', DateTime(2026, 7, 21));
    expect(plan.dueDate, DateTime(2027, 7, 21));
    expect(plan.repeatMonths, 12);
    expect(plan.repeatKm, 15000);
  });

  test('insurance is due on the next 1 January', () {
    expect(
      insurancePlan('Poistenie', DateTime(2026, 11, 14)).dueDate,
      DateTime(2027, 1, 1),
    );
    expect(
      insurancePlan('Poistenie', DateTime(2026, 1, 1)).dueDate,
      DateTime(2026, 1, 1),
    );
  });

  test('tires use the next April and October', () {
    final plans = tirePlans(
      summerTitle: 'Letné',
      winterTitle: 'Zimné',
      now: DateTime(2026, 11, 14),
    );
    expect(plans[0].dueDate, DateTime(2027, 4, 1));
    expect(plans[1].dueDate, DateTime(2027, 10, 1));
  });

  test('a past STK date still produces a due date in the past', () {
    final plan = inspectionPlan('STK', DateTime(2023, 1, 1));
    expect(plan.dueDate!.isBefore(DateTime(2026, 11, 14)), isTrue);
  });
}
