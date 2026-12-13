import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_navigation.dart';
import 'app_state.dart';
import 'features/fillups/fillup_form_screen.dart';
import 'features/fillups/receipt_scanner_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/vehicle/vehicle_form_screen.dart';
import 'l10n/strings.dart';
import 'root_shell.dart';
import 'services/backup_service.dart';
import 'services/lifecycle_service.dart';
import 'services/location_service.dart';
import 'services/notifications.dart';
import 'services/receipt_scanner.dart';
import 'services/shortcut_service.dart';
import 'theme.dart';
import 'widgets/glass.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppState.instance.init();
  unawaited(NotificationService.instance.init());
  unawaited(BackupService.dailyBackup());

  final prefs = await SharedPreferences.getInstance();
  final hasVehicles = (await AppState.instance.repo.vehicles()).isNotEmpty;
  final done = prefs.getBool(kOnboardingDone) ?? false;
  // Existing installs never see the wizard even if the flag is missing.
  if (!done && hasVehicles) await prefs.setBool(kOnboardingDone, true);

  runApp(FuelixApp(showOnboarding: !done && !hasVehicles));

  WidgetsBinding.instance.addPostFrameCallback((_) {
    ShortcutService.init(startWidgetFillUp);
  });
  LifecycleService.instance.init(() {
    // After 15+ minutes in the background start again on the home screen.
    rootTabIndex.value = 0;
    rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
  });
}

/// True while the widget scan flow is on screen. Prevents a second scanner
/// (and a second camera controller) when the widget is tapped twice.
bool _scanFlowActive = false;

/// Home screen widget flow: scan the receipt QR, resolve the current station by
/// GPS and open a prefilled fill-up form.
Future<void> startWidgetFillUp() async {
  final navigator = rootNavigatorKey.currentState;
  if (navigator == null || _scanFlowActive) return;
  _scanFlowActive = true;
  try {
    final repo = AppState.instance.repo;
    final vehicles = await repo.vehicles();
    if (vehicles.isEmpty) {
      await navigator.push(
        MaterialPageRoute<void>(builder: (_) => const VehicleFormScreen()),
      );
      return;
    }

    final favorite = await repo.favoriteVehicle();
    final vehicle = favorite ?? vehicles.first;
    final receipt = await navigator.push<ReceiptData>(
      MaterialPageRoute<ReceiptData>(
        builder: (_) => const ReceiptScannerScreen(),
      ),
    );
    if (receipt == null) return;

    final receiptStation = receipt.stationName;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => FillUpFormScreen(
          vehicleId: vehicle.id,
          draft: receipt,
          initialStation:
              (receiptStation != null && receiptStation.isNotEmpty)
                  ? receiptStation
                  : null,
          locationFuture: LocationService.instance.locate(
            vehicleId: vehicle.id,
          ),
        ),
      ),
    );
  } catch (_) {
    // A failed shortcut must never crash the running app.
  } finally {
    _scanFlowActive = false;
  }
}

class FuelixApp extends StatelessWidget {
  const FuelixApp({super.key, this.showOnboarding = false});

  final bool showOnboarding;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppState.instance,
      builder: (context, _) {
        final state = AppState.instance;
        return MaterialApp(
          title: 'Fuelix',
          navigatorKey: rootNavigatorKey,
          debugShowCheckedModeBanner: false,
          locale: state.locale,
          supportedLocales: Strings.supportedLocales,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: state.themeMode,
          builder: (context, child) => AppBackground(
            child: child ?? const SizedBox.shrink(),
          ),
          home: showOnboarding ? const OnboardingScreen() : const RootShell(),
        );
      },
    );
  }
}
