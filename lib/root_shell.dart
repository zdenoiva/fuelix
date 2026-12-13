import 'dart:async';

import 'package:flutter/material.dart';

import 'app_navigation.dart';
import 'app_state.dart';
import 'data/database.dart';
import 'features/garage/garage_screen.dart';
import 'features/stats/stats_screen.dart';
import 'features/vehicle/vehicle_detail_screen.dart';
import 'l10n/strings.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  final _repo = AppState.instance.repo;
  StreamSubscription<Vehicle?>? _favoriteSubscription;
  Vehicle? _favorite;
  int _index = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    rootTabIndex.addListener(_onRootTabRequested);
    _favoriteSubscription = _repo.watchFavoriteVehicle().listen((vehicle) {
      if (!mounted) return;
      setState(() {
        final changed = vehicle?.id != _favorite?.id;
        _favorite = vehicle;
        if (changed || !_loaded) _index = 0;
        _loaded = true;
      });
    });
  }

  void _onRootTabRequested() {
    if (!mounted) return;
    setState(() => _index = rootTabIndex.value);
  }

  @override
  void dispose() {
    rootTabIndex.removeListener(_onRootTabRequested);
    _favoriteSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final favorite = _favorite;
    final destinations = <Widget>[
      if (favorite != null)
        NavigationDestination(
          icon: const Icon(Icons.star_border),
          selectedIcon: const Icon(Icons.star),
          label: favorite.name,
        ),
      NavigationDestination(
        icon: const Icon(Icons.directions_car_outlined),
        selectedIcon: const Icon(Icons.directions_car_filled),
        label: context.t('nav.garage'),
      ),
      NavigationDestination(
        icon: const Icon(Icons.insights_outlined),
        selectedIcon: const Icon(Icons.insights),
        label: context.t('nav.stats'),
      ),
    ];

    final index = _index.clamp(0, destinations.length - 1);
    final screens = <Widget>[
      if (favorite != null)
        VehicleDetailScreen(
          key: ValueKey('favorite-${favorite.id}'),
          vehicleId: favorite.id,
        ),
      const GarageScreen(),
      const StatsScreen(),
    ];

    return Scaffold(
      body: screens[index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: destinations,
      ),
    );
  }
}
