import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The top-level sections of the app, around the router's current tab.
///
/// A bottom [NavigationBar] on phones, a [NavigationRail] from 600 px (Material
/// 3 "medium" window class: tablets, the workshop screen). The router keeps a
/// separate page stack per tab, so search text, scroll position and opened
/// pages survive switching away and back.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const railBreakpoint = 600.0;

  /// In the same order as the router's branches.
  static const _sections = <_Section>[
    _Section('Inventory', Icons.inventory_2_outlined, Icons.inventory_2),
    _Section('Scan', Icons.qr_code_scanner_outlined, Icons.qr_code_scanner),
    _Section('History', Icons.history_outlined, Icons.history),
    _Section('Shopping', Icons.shopping_cart_outlined, Icons.shopping_cart),
    _Section('Profile', Icons.person_outline, Icons.person),
  ];

  /// Tapping the tab you are already on goes back to its first page.
  void _select(int index) => navigationShell.goBranch(
    index,
    initialLocation: index == navigationShell.currentIndex,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < railBreakpoint) {
          return Scaffold(
            body: navigationShell,
            bottomNavigationBar: NavigationBar(
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: _select,
              destinations: [
                for (final s in _sections)
                  NavigationDestination(
                    icon: Icon(s.icon),
                    selectedIcon: Icon(s.selectedIcon),
                    label: s.label,
                  ),
              ],
            ),
          );
        }
        return Scaffold(
          body: Row(
            children: [
              SafeArea(
                child: NavigationRail(
                  selectedIndex: navigationShell.currentIndex,
                  onDestinationSelected: _select,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final s in _sections)
                      NavigationRailDestination(
                        icon: Icon(s.icon),
                        selectedIcon: Icon(s.selectedIcon),
                        label: Text(s.label),
                      ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: navigationShell),
            ],
          ),
        );
      },
    );
  }
}

class _Section {
  const _Section(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
