import 'dart:math' as math;

/// One reminder the onboarding wizard wants to create.
class ReminderPlan {
  const ReminderPlan({
    required this.title,
    required this.categoryKey,
    this.dueDate,
    this.dueOdometer,
    this.repeatMonths,
    this.repeatKm,
    this.advanceDays = 14,
  });

  final String title;
  final String categoryKey;
  final DateTime? dueDate;
  final double? dueOdometer;
  final int? repeatMonths;
  final double? repeatKm;
  final int advanceDays;
}

DateTime addMonths(DateTime date, int months) {
  final target = date.month + months;
  final year = date.year + (target - 1) ~/ 12;
  final month = (target - 1) % 12 + 1;
  final lastDay = DateTime(year, month + 1, 0).day;
  return DateTime(
    year,
    month,
    math.min(date.day, lastDay),
    date.hour,
    date.minute,
  );
}

/// The next occurrence of a fixed day, never in the past.
DateTime nextYearly(int month, int day, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  var candidate = DateTime(now.year, month, day);
  if (candidate.isBefore(today)) candidate = DateTime(now.year + 1, month, day);
  return candidate;
}

ReminderPlan inspectionPlan(String title, DateTime lastInspection) {
  return ReminderPlan(
    title: title,
    categoryKey: 'inspection',
    dueDate: addMonths(lastInspection, 24),
    repeatMonths: 24,
    advanceDays: 30,
  );
}

ReminderPlan oilPlan(String title, DateTime lastChange) {
  return ReminderPlan(
    title: title,
    categoryKey: 'maintenance',
    dueDate: addMonths(lastChange, 12),
    repeatMonths: 12,
    repeatKm: 15000,
    advanceDays: 14,
  );
}

ReminderPlan insurancePlan(String title, DateTime now) {
  return ReminderPlan(
    title: title,
    categoryKey: 'insurance',
    dueDate: nextYearly(1, 1, now),
    repeatMonths: 12,
    advanceDays: 30,
  );
}

List<ReminderPlan> tirePlans({
  required String summerTitle,
  required String winterTitle,
  required DateTime now,
}) {
  return [
    ReminderPlan(
      title: summerTitle,
      categoryKey: 'tires',
      dueDate: nextYearly(4, 1, now),
      repeatMonths: 12,
      advanceDays: 14,
    ),
    ReminderPlan(
      title: winterTitle,
      categoryKey: 'tires',
      dueDate: nextYearly(10, 1, now),
      repeatMonths: 12,
      advanceDays: 14,
    ),
  ];
}
