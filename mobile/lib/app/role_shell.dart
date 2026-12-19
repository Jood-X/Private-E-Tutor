import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../design_system/tokens/app_dimensions.dart';
import '../features/scheduling/controllers/scheduling_cubits.dart';
import '../l10n/generated/app_localizations.dart';

/// One bottom-navigation tab.
class ShellTab {
  const ShellTab({required this.label, required this.icon, required this.selectedIcon});

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// The signed-in frame for a role: one tab per branch, each keeping its own navigation stack. The Schedule tab
/// ([badgeTab]) carries a count of things waiting for the user.
class RoleShell extends StatefulWidget {
  const RoleShell({
    required this.shell,
    required this.tabs,
    this.createBadge,
    this.badgeTab,
    this.onResumed,
    super.key,
  });

  final StatefulNavigationShell shell;
  final List<ShellTab> tabs;
  final ScheduleBadgeCubit Function()? createBadge;
  final int? badgeTab;

  /// Called when the app returns to the foreground (e.g. to re-read the profile).
  final VoidCallback? onResumed;

  @override
  State<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends State<RoleShell> with WidgetsBindingObserver {
  ScheduleBadgeCubit? _badge;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _badge = widget.createBadge?.call();
    widget.shell.currentIndex == widget.badgeTab ? _badge?.opened() : _badge?.refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _badge?.refresh();
      widget.onResumed?.call();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _badge?.close();
    super.dispose();
  }

  void _select(int index) {
    final shell = widget.shell;
    // Tapping the current tab again returns to its first screen.
    shell.goBranch(index, initialLocation: index == shell.currentIndex);
    index == widget.badgeTab ? _badge?.opened() : _badge?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final badge = _badge;
    Widget bar(int count) => NavigationBar(
      selectedIndex: widget.shell.currentIndex,
      onDestinationSelected: _select,
      destinations: [
        for (final (index, tab) in widget.tabs.indexed)
          NavigationDestination(
            icon: _withBadge(Icon(tab.icon), index == widget.badgeTab ? count : 0, l10n),
            selectedIcon: _withBadge(Icon(tab.selectedIcon), index == widget.badgeTab ? count : 0, l10n),
            label: tab.label,
          ),
      ],
    );
    Widget rail(int count) => NavigationRail(
      selectedIndex: widget.shell.currentIndex,
      onDestinationSelected: _select,
      labelType: NavigationRailLabelType.all,
      destinations: [
        for (final (index, tab) in widget.tabs.indexed)
          NavigationRailDestination(
            icon: _withBadge(Icon(tab.icon), index == widget.badgeTab ? count : 0, l10n),
            selectedIcon: _withBadge(Icon(tab.selectedIcon), index == widget.badgeTab ? count : 0, l10n),
            label: Text(tab.label),
          ),
      ],
    );
    Widget withCount(Widget Function(int count) build) =>
        badge == null
            ? build(0)
            : BlocBuilder<ScheduleBadgeCubit, int>(bloc: badge, builder: (_, count) => build(count));

    // Wide screens (the web dashboard, tablets): navigation on the side, as in a dashboard (D43).
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < AppBreakpoints.sideNavigation) {
          return Scaffold(body: widget.shell, bottomNavigationBar: withCount(bar));
        }
        return Scaffold(
          body: SafeArea(
            child: Row(children: [withCount(rail), const VerticalDivider(width: 1), Expanded(child: widget.shell)]),
          ),
        );
      },
    );
  }

  static Widget _withBadge(Widget icon, int count, AppLocalizations l10n) =>
      count == 0 ? icon : Badge(label: Text(count > 9 ? '9+' : '$count'), child: icon);
}
