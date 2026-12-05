import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/providers/app_providers.dart';
import '../../shared/ui/category_visuals.dart';
import '../catalog/catalog_screen.dart';
import '../counter/pos_screen.dart';
import '../orders/sales_screen.dart';
import '../pipeline/pipeline_screen.dart';
import '../settings/ui/settings_home.dart';
import '../shifts/shifts_screen.dart';

/// The till's home. Every destination is a real workspace; the navigation
/// adapts to the width of the device rather than to a device name.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  static const _destinations = <_Destination>[
    _Destination('Sell', Icons.point_of_sale_outlined, Icons.point_of_sale),
    _Destination('Pipeline', Icons.view_kanban_outlined, Icons.view_kanban),
    _Destination('Catalog', Icons.inventory_2_outlined, Icons.inventory_2),
    _Destination('Sales', Icons.receipt_long_outlined, Icons.receipt_long),
    _Destination('Shifts', Icons.account_balance_wallet_outlined,
        Icons.account_balance_wallet),
    _Destination('Settings', Icons.settings_outlined, Icons.settings),
  ];

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    if (tenant == null) return const SizedBox.shrink();

    final pages = <Widget>[
      const CounterScreen(),
      const PipelineScreen(),
      const CatalogScreen(),
      const SalesScreen(),
      const ShiftsScreen(),
      SettingsHome(tenant: tenant),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1080;
        final body = IndexedStack(index: _index, children: pages);
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (value) =>
                      setState(() => _index = value),
                  labelType: NavigationRailLabelType.all,
                  backgroundColor: AppColors.surface,
                  indicatorColor: AppColors.slateTint,
                  selectedIconTheme: const IconThemeData(
                    color: AppColors.ink,
                    size: 22,
                  ),
                  unselectedIconTheme: const IconThemeData(
                    color: AppColors.muted,
                    size: 21,
                  ),
                  selectedLabelTextStyle: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                  unselectedLabelTextStyle: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                  leading: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: BrandMark(size: 30),
                  ),
                  destinations: [
                    for (final destination in _destinations)
                      NavigationRailDestination(
                        icon: Icon(destination.icon),
                        selectedIcon: Icon(destination.selectedIcon),
                        label: Text(destination.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1, color: AppColors.border),
                Expanded(child: body),
              ],
            ),
          );
        }
        return Scaffold(
          body: body,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (value) => setState(() => _index = value),
            backgroundColor: AppColors.surface,
            indicatorColor: AppColors.slateTint,
            height: 64,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              for (final destination in _destinations)
                NavigationDestination(
                  icon: Icon(destination.icon, size: 22),
                  selectedIcon: Icon(destination.selectedIcon, size: 22),
                  label: destination.label,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
