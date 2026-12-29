import 'package:flutter/material.dart';

import '../services/auto_sync.dart';
import '../services/sync_service.dart';
import '../theme.dart';
import '../widgets/app_logo.dart';
import '../widgets/color_swatches.dart';
import 'account_screen.dart';
import 'book_list_screen.dart';
import 'goals_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _account = 2;

  int _selected = 0;
  // The library and progress pages each open books in their own space, so the
  // menu stays put and an unsaved edit survives a look at the other page
  final _pages = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];
  final _heroes = [
    MaterialApp.createMaterialHeroController(),
    MaterialApp.createMaterialHeroController(),
  ];

  @override
  void dispose() {
    for (final hero in _heroes) {
      hero.dispose();
    }
    super.dispose();
  }

  void _select(int index) => setState(() => _selected = index);

  static String _describe(SyncStatus? status) {
    if (status == null) return 'Not signed in';
    if (status.running) return 'Syncing...';
    if (status.needsAttention) return 'Needs your attention';
    if (status.error != null) return "Couldn't sync";
    return status.lastSynced == null ? 'Not synced yet' : 'Synced';
  }

  @override
  Widget build(BuildContext context) {
    final content = IndexedStack(
      index: _selected,
      children: [
        _buildPage(0, const BookListScreen()),
        _buildPage(1, const GoalsScreen()),
        // Only opened when asked for
        _selected == _account ? const AccountScreen() : const SizedBox.shrink(),
      ],
    );

    if (MediaQuery.sizeOf(context).width < 760) {
      return Scaffold(
        body: SafeArea(child: content),
        bottomNavigationBar: NavigationBar(
          backgroundColor: context.colors.soft,
          // Colors opens a box instead of a page
          selectedIndex: _selected == _account ? 3 : _selected,
          onDestinationSelected: (index) => index == 2
              ? showPalettePicker(context)
              : _select(index == 3 ? _account : index),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.auto_stories_outlined),
              label: 'Library',
            ),
            const NavigationDestination(
              icon: Icon(Icons.bar_chart_rounded),
              label: 'Progress',
            ),
            const NavigationDestination(
              icon: Icon(Icons.palette_outlined),
              label: 'Colors',
            ),
            NavigationDestination(icon: _buildAccountIcon(), label: 'Account'),
          ],
        ),
      );
    }

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 232,
            color: context.colors.soft,
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const AppLogo(size: 52),
                    const SizedBox(width: 8),
                    Expanded(child: Text("Pooks' Books", style: heading(22))),
                  ],
                ),
                const SizedBox(height: 24),
                _buildMenuItem(
                  0,
                  const Icon(Icons.auto_stories_outlined),
                  const Text('Library'),
                ),
                const SizedBox(height: 8),
                _buildMenuItem(
                  1,
                  const Icon(Icons.bar_chart_rounded),
                  const Text('Progress'),
                ),
                const Spacer(),
                _buildMenuItem(
                  null,
                  const Icon(Icons.palette_outlined),
                  const Text('Colors'),
                  onTap: () => showPalettePicker(context),
                ),
                const SizedBox(height: 8),
                _buildMenuItem(
                  _account,
                  _buildAccountIcon(),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Account'),
                      ValueListenableBuilder(
                        valueListenable: AutoSync.instance.status,
                        builder: (context, status, _) => Text(
                          _describe(status),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }

  Widget _buildPage(int index, Widget page) => HeroControllerScope(
    controller: _heroes[index],
    child: Navigator(
      key: _pages[index],
      onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => page),
    ),
  );

  // A dot appears when syncing needs the user
  Widget _buildAccountIcon() => ValueListenableBuilder(
    valueListenable: AutoSync.instance.needsAttention,
    builder: (context, needsAttention, child) =>
        Badge(isLabelVisible: needsAttention, child: child),
    child: const Icon(Icons.account_circle_outlined),
  );

  // Shows a page, unless it's given something else to do
  Widget _buildMenuItem(
    int? index,
    Widget icon,
    Widget label, {
    VoidCallback? onTap,
  }) {
    final selected = index == _selected;
    final color = selected ? Colors.white : context.colors.ink;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? context.colors.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap ?? () => _select(index!),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: IconTheme.merge(
              data: IconThemeData(color: color),
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: color,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
                child: Row(
                  children: [
                    icon,
                    const SizedBox(width: 12),
                    Expanded(child: label),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
