import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app_navigation.dart';
import '../../app_state.dart';
import '../../data/database.dart';
import '../../domain/reminder_plan.dart';
import '../../l10n/strings.dart';
import '../../root_shell.dart';
import '../../services/backup_service.dart';
import '../../services/backup_settings.dart';
import '../../services/fuelio_import.dart';
import '../../services/notifications.dart';
import '../../util/context_format.dart';
import '../../widgets/common.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.manual = false});

  final bool manual;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const int _stepCount = 5;
  final _repo = AppState.instance.repo;

  int _step = 0;

  String _language = 'sk';
  String _currency = 'EUR';
  bool _currencyManual = false;

  final _name = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _plate = TextEditingController();
  final _tank = TextEditingController();
  final _odometer = TextEditingController();
  String _fuelType = 'petrol95';
  int? _vehicleId;
  String? _vehicleName;
  String? _importSummary;
  bool _importMode = false;

  bool _stk = true;
  bool _oil = true;
  bool _insurance = true;
  bool _tires = true;
  bool _notifications = true;
  DateTime? _stkDate;
  DateTime? _oilDate;

  final _password = TextEditingController();
  final _passwordConfirm = TextEditingController();
  String? _passwordError;
  BackupTarget? _target;
  BackupRunResult? _firstBackup;

  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _language = AppState.instance.locale.languageCode;
    _currency = AppState.instance.currency;
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    _currencyManual = prefs.getBool(kCurrencyManual) ?? false;

    if (!widget.manual) {
      final stored = prefs.getInt(kOnboardingStep) ?? 0;
      if (stored > 0 && stored < 4) _step = stored;
    }

    final vehicles = await _repo.vehicles();
    if (vehicles.isNotEmpty) {
      _vehicleId = vehicles.first.id;
      _vehicleName = vehicles.first.name;
      await _repo.setFavoriteVehicle(vehicles.first.id);
    }

    _target = await BackupSettings.target();
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _make,
      _model,
      _plate,
      _tank,
      _odometer,
      _password,
      _passwordConfirm,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  // --------------------------------------------------------------- navigation

  Future<void> _goTo(int step) async {
    setState(() => _step = step);
    if (!widget.manual) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(kOnboardingStep, step);
    }
  }

  Future<void> _finish() async {
    if (!widget.manual) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kOnboardingDone, true);
      await prefs.remove(kOnboardingStep);
    }
    if (!mounted) return;
    if (widget.manual) {
      Navigator.of(context).pop(true);
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const RootShell()),
      );
    }
  }

  Future<void> _handleBack() async {
    if (_step > 0) {
      await _goTo(_step - 1);
      return;
    }
    final quit = await confirmDialog(
      context,
      title: context.t('onboarding.exitTitle'),
      message: context.t('onboarding.exitBody'),
      confirmLabel: context.t('onboarding.skip'),
    );
    if (quit) await _finish();
  }

  // ------------------------------------------------------------------ settings

  Future<void> _setLanguage(String code) async {
    await AppState.instance.setLocale(code);
    String? newCurrency;
    if (!_currencyManual) {
      newCurrency = code == 'cs' ? 'CZK' : 'EUR';
      await AppState.instance.setCurrency(newCurrency);
    }
    if (!mounted) return;
    setState(() {
      _language = code;
      if (newCurrency != null) _currency = newCurrency;
    });
  }

  Future<void> _setCurrency(String code) async {
    _currencyManual = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kCurrencyManual, true);
    await AppState.instance.setCurrency(code);
    if (mounted) setState(() => _currency = code);
  }

  // ------------------------------------------------------------------- vehicle

  Future<void> _continueVehicle() async {
    if (_importMode && _vehicleId == null) {
      showSnack(context, context.t('onboarding.importPick'));
      return;
    }
    if (_vehicleId == null) {
      final name = _name.text.trim();
      if (name.isEmpty) {
        showSnack(context, context.t('vehicle.nameRequired'));
        return;
      }
      final id = await _repo.insertVehicle(
        VehiclesCompanion.insert(
          name: name,
          make: Value(_make.text.trim()),
          model: Value(_model.text.trim()),
          plate: Value(_plate.text.trim().toUpperCase()),
          fuelType: Value(_fuelType),
          tankCapacity: Value(
            double.tryParse(_tank.text.replaceAll(',', '.')),
          ),
          initialOdometer: Value(
            double.tryParse(_odometer.text.replaceAll(',', '.')) ?? 0,
          ),
          currency: Value(AppState.instance.currency),
        ),
      );
      await _repo.setFavoriteVehicle(id);
      _vehicleId = id;
      _vehicleName = name;
    }
    await _goTo(2);
  }

  Future<void> _importFuelio() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'txt'],
    );
    if (picked.isEmpty) return;
    final bytes = await picked.first.readAsBytes();
    try {
      final preview = FuelioImporter.parse(
        utf8.decode(bytes, allowMalformed: true),
      );
      final result = await FuelioImporter.apply(preview);
      await _repo.setFavoriteVehicle(result.vehicleId);
      final vehicle = await _repo.vehicle(result.vehicleId);
      if (!mounted) return;
      setState(() {
        _vehicleId = result.vehicleId;
        _vehicleName = vehicle?.name;
        _importSummary = context.t('onboarding.imported', {'n': result.total});
      });
    } catch (_) {
      if (mounted) showSnack(context, context.t('import.error'));
    }
  }

  // ----------------------------------------------------------------- reminders

  Future<void> _continueReminders() async {
    if (_stk && _stkDate == null) {
      showSnack(context, context.t('onboarding.dateRequired'));
      return;
    }
    if (_oil && _oilDate == null) {
      showSnack(context, context.t('onboarding.dateRequired'));
      return;
    }

    final vehicleId = _vehicleId;
    if (vehicleId != null) {
      await _saveReminders(vehicleId);
      if (_notifications) {
        await NotificationService.instance.ensurePermission();
        final reminders = await _repo.reminders(vehicleId);
        await NotificationService.instance.rescheduleAll(reminders);
      }
    }
    await _goTo(3);
  }

  Future<void> _saveReminders(int vehicleId) async {
    final plans = _plans();
    final existing = await _repo.reminders(vehicleId);

    for (final plan in plans) {
      Reminder? match;
      for (final reminder in existing) {
        if (reminder.title == plan.title) {
          match = reminder;
          break;
        }
      }
      if (match != null) {
        await _repo.updateReminder(
          RemindersCompanion(
            id: Value(match.id),
            dueDate: Value(plan.dueDate),
            dueOdometer: Value(plan.dueOdometer),
            repeatMonths: Value(plan.repeatMonths),
            repeatKm: Value(plan.repeatKm),
            advanceDays: Value(plan.advanceDays),
            isActive: const Value(true),
          ),
        );
      } else {
        await _repo.insertReminder(
          RemindersCompanion.insert(
            vehicleId: vehicleId,
            title: plan.title,
            categoryKey: Value(plan.categoryKey),
            dueDate: Value(plan.dueDate),
            dueOdometer: Value(plan.dueOdometer),
            repeatMonths: Value(plan.repeatMonths),
            repeatKm: Value(plan.repeatKm),
            advanceDays: Value(plan.advanceDays),
          ),
        );
      }
    }
  }

  List<ReminderPlan> _plans() {
    final now = DateTime.now();
    final plans = <ReminderPlan>[];
    if (_stk && _stkDate != null) {
      plans.add(inspectionPlan(context.t('preset.inspection'), _stkDate!));
    }
    if (_oil && _oilDate != null) {
      plans.add(oilPlan(context.t('preset.oil'), _oilDate!));
    }
    if (_insurance) {
      plans.add(insurancePlan(context.t('preset.insurance'), now));
    }
    if (_tires) {
      plans.addAll(
        tirePlans(
          summerTitle: context.t('preset.tires.summer'),
          winterTitle: context.t('preset.tires.winter'),
          now: now,
        ),
      );
    }
    return plans;
  }

  // -------------------------------------------------------------------- backup

  Future<void> _continueBackup() async {
    final password = _password.text;
    if (password.length < 6) {
      setState(() => _passwordError = context.t('backup.passwordMin'));
      return;
    }
    if (password != _passwordConfirm.text) {
      setState(() => _passwordError = context.t('backup.passwordMismatch'));
      return;
    }

    setState(() {
      _busy = true;
      _passwordError = null;
    });
    await BackupSettings.setPassword(password);
    final result = await BackupService.runBackup(force: true);
    if (!mounted) return;
    setState(() {
      _firstBackup = result;
      _busy = false;
    });
    await _goTo(4);
  }

  Future<void> _pickTarget() async {
    final picked = await BackupTargetService.pick();
    if (picked == null) return;
    await BackupSettings.setTarget(picked);
    if (mounted) setState(() => _target = picked);
  }

  Future<void> _pinWidget() async {
    final pinned = await BackupTargetService.pinWidget();
    if (!mounted || pinned) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.t('onboarding.addWidget')),
        content: Text(dialogContext.t('onboarding.widgetManual')),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.t('common.ok')),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate(DateTime? current, ValueChanged<DateTime> onPicked) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() => onPicked(picked));
  }

  // ---------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _handleBack,
          ),
          title: Text(context.t('onboarding.title')),
          actions: [
            if (_step < 4)
              TextButton(
                onPressed: _busy ? null : _finish,
                child: Text(context.t('onboarding.skip')),
              ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: LinearProgressIndicator(
              value: (_step + 1) / _stepCount,
              minHeight: 3,
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: switch (_step) {
            0 => _welcomeStep(),
            1 => _vehicleStep(),
            2 => _reminderStep(),
            3 => _backupStep(),
            _ => _doneStep(),
          },
        ),
      ),
    );
  }

  List<Widget> _welcomeStep() {
    return [
      Text(
        context.t('onboarding.welcomeTitle'),
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        context.t('onboarding.welcomeBody'),
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 22),
      _label(context.t('onboarding.language')),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in Strings.languageNames.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: _language == entry.key,
              onSelected: (_) => _setLanguage(entry.key),
            ),
        ],
      ),
      const SizedBox(height: 18),
      _label(context.t('onboarding.currency')),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final code in const ['EUR', 'CZK', 'USD', 'PLN'])
            ChoiceChip(
              label: Text(code),
              selected: _currency == code,
              onSelected: (_) => _setCurrency(code),
            ),
        ],
      ),
      const SizedBox(height: 28),
      FilledButton(
        onPressed: () => _goTo(1),
        child: Text(context.t('onboarding.start')),
      ),
      const SizedBox(height: 6),
      TextButton(
        onPressed: _finish,
        child: Text(context.t('onboarding.skipAll')),
      ),
    ];
  }

  List<Widget> _vehicleStep() {
    return [
      _title(context.t('onboarding.vehicleTitle')),
      const SizedBox(height: 6),
      _muted(context.t('onboarding.vehicleBody')),
      const SizedBox(height: 16),
      _choice(
        icon: Icons.directions_car_outlined,
        title: context.t('onboarding.manual'),
        subtitle: context.t('onboarding.manualHint'),
        selected: !_importMode,
        onTap: () => setState(() => _importMode = false),
      ),
      const SizedBox(height: 8),
      _choice(
        icon: Icons.download_outlined,
        title: context.t('onboarding.import'),
        subtitle: context.t('onboarding.importHint'),
        selected: _importMode,
        onTap: () => setState(() => _importMode = true),
      ),
      const SizedBox(height: 16),
      if (_importMode) ...[
        OutlinedButton.icon(
          onPressed: _importFuelio,
          icon: const Icon(Icons.upload_file_outlined),
          label: Text(context.t('onboarding.importPick')),
        ),
        if (_importSummary != null) ...[
          const SizedBox(height: 10),
          Text(
            _importSummary!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ] else ...[
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: context.t('onboarding.vehicleName'),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _make,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: context.t('vehicle.make'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                controller: _model,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: context.t('vehicle.model'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _plate,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: context.t('vehicle.plate'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                controller: _odometer,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.t('onboarding.mileage'),
                  suffixText: 'km',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _fuelType,
                decoration: InputDecoration(
                  labelText: context.t('onboarding.fuel'),
                ),
                items: [
                  for (final type in const [
                    'petrol95',
                    'petrol98',
                    'diesel',
                    'lpg',
                    'cng',
                    'e85',
                    'electric',
                    'other',
                  ])
                    DropdownMenuItem(
                      value: type,
                      child: Text(context.t('fuel.$type')),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _fuelType = value);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                controller: _tank,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.t('onboarding.tank'),
                  suffixText: 'l',
                ),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _continueVehicle,
        child: Text(context.t('onboarding.continue')),
      ),
    ];
  }

  List<Widget> _reminderStep() {
    return [
      _title(context.t('onboarding.remindersTitle')),
      const SizedBox(height: 6),
      _muted(context.t('onboarding.remindersBody')),
      const SizedBox(height: 14),
      _switchRow(
        title: context.t('preset.inspection'),
        subtitle: context.t('onboarding.stkInterval'),
        value: _stk,
        onChanged: (value) => setState(() => _stk = value),
      ),
      if (_stk)
        _dateRow(
          label: context.t('onboarding.lastInspection'),
          date: _stkDate,
          onTap: () => _pickDate(_stkDate, (date) => _stkDate = date),
        ),
      _switchRow(
        title: context.t('preset.oil'),
        subtitle: context.t('onboarding.oilInterval'),
        value: _oil,
        onChanged: (value) => setState(() => _oil = value),
      ),
      if (_oil)
        _dateRow(
          label: context.t('onboarding.lastOil'),
          date: _oilDate,
          onTap: () => _pickDate(_oilDate, (date) => _oilDate = date),
        ),
      _switchRow(
        title: context.t('preset.insurance'),
        subtitle: context.t('onboarding.autoJanuary'),
        value: _insurance,
        onChanged: (value) => setState(() => _insurance = value),
      ),
      _switchRow(
        title: context.t('preset.tires'),
        subtitle: context.t('onboarding.autoTires'),
        value: _tires,
        onChanged: (value) => setState(() => _tires = value),
      ),
      _switchRow(
        title: context.t('onboarding.notifications'),
        subtitle: context.t('onboarding.notificationsHint'),
        value: _notifications,
        onChanged: (value) => setState(() => _notifications = value),
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _continueReminders,
        child: Text(context.t('onboarding.continue')),
      ),
    ];
  }

  List<Widget> _backupStep() {
    final targetName = _target?.name ?? BackupService.defaultTargetName;
    return [
      _title(context.t('onboarding.backupTitle')),
      const SizedBox(height: 6),
      _muted(context.t('onboarding.backupBody')),
      const SizedBox(height: 16),
      TextField(
        controller: _password,
        obscureText: true,
        decoration: InputDecoration(
          labelText: context.t('backup.password'),
          hintText: context.t('backup.passwordHint'),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _passwordConfirm,
        obscureText: true,
        decoration: InputDecoration(
          labelText: context.t('backup.passwordConfirm'),
        ),
      ),
      if (_passwordError != null) ...[
        const SizedBox(height: 8),
        Text(
          _passwordError!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
      const SizedBox(height: 16),
      SectionCard(
        onTap: _pickTarget,
        child: Row(
          children: [
            const Icon(Icons.folder_outlined),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.t('onboarding.backupLocation', {
                      'target': targetName,
                    }),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    context.t('onboarding.backupLocationHint'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
      const SizedBox(height: 10),
      _muted(
        context.t('onboarding.locationNote'),
        small: true,
      ),
      const SizedBox(height: 22),
      FilledButton(
        onPressed: _busy ? null : _continueBackup,
        child: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(context.t('onboarding.continue')),
      ),
      const SizedBox(height: 6),
      TextButton(
        onPressed: _busy ? null : () => _goTo(4),
        child: Text(context.t('onboarding.backupLater')),
      ),
    ];
  }

  List<Widget> _doneStep() {
    final targetName = _firstBackup?.target ??
        _target?.name ??
        BackupService.defaultTargetName;
    final plans = _plans();
    return [
      _title(context.t('onboarding.doneTitle')),
      const SizedBox(height: 6),
      _muted(context.t('onboarding.doneBody')),
      const SizedBox(height: 16),
      SectionCard(
        child: Column(
          children: [
            _summaryRow(
              context.t('onboarding.vehicle'),
              _vehicleName ?? '–',
            ),
            for (final plan in plans)
              _summaryRow(
                plan.title,
                plan.dueDate == null ? '–' : context.date(plan.dueDate!),
              ),
            _summaryRow(
              context.t('onboarding.backup'),
              _firstBackup != null
                  ? context.t('onboarding.backupNow', {'target': targetName})
                  : context.t('onboarding.backupSkipped'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _muted(
        context.t('onboarding.locationNote'),
        small: true,
      ),
      const SizedBox(height: 22),
      FilledButton.icon(
        onPressed: _pinWidget,
        icon: const Icon(Icons.widgets_outlined),
        label: Text(context.t('onboarding.addWidget')),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: _finish,
        child: Text(context.t('onboarding.openApp')),
      ),
    ];
  }

  // ------------------------------------------------------------------ widgets

  Widget _title(String text) => Text(
    text,
    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
    ),
  );

  Widget _muted(String text, {bool small = false}) {
    final style = small
        ? Theme.of(context).textTheme.bodySmall
        : Theme.of(context).textTheme.bodyMedium;
    return Text(
      text,
      style: style?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _label(String text) => Text(
    text.toUpperCase(),
    style: Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      letterSpacing: 0.8,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _choice({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 1.6 : 1,
          ),
          color: selected
              ? scheme.primaryContainer.withValues(alpha: 0.35)
              : scheme.surfaceContainerLow,
        ),
        child: Row(
          children: [
            Icon(icon, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle, color: scheme.primary),
          ],
        ),
      ),
    );
  }

  Widget _switchRow({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(subtitle),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _dateRow({
    required String label,
    required DateTime? date,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: date == null ? scheme.error : scheme.outlineVariant,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.event_outlined,
                size: 18,
                color: date == null ? scheme.error : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  date == null
                      ? '$label · ${context.t('onboarding.dateHint')}'
                      : '$label · ${context.date(date)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: date == null
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            value,
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
