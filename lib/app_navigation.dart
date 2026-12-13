import 'package:flutter/material.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// Requests the root shell to switch to a destination (0 = favourite/garage).
final ValueNotifier<int> rootTabIndex = ValueNotifier<int>(0);

const String kOnboardingDone = 'onboarding_done';
const String kOnboardingStep = 'onboarding_step';
const String kCurrencyManual = 'currency_manual';
