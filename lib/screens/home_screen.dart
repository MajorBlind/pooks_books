import 'package:flutter/material.dart';

import '../services/auto_sync.dart';
import '../services/sync_service.dart';
import '../theme.dart';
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
          backgroundColor: AppColors.petal,
          selectedIndex: _selected,
          onDestinationSelected: _select,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.auto_stories_outlined),
              label: 'Library',
            ),
            const NavigationDestination(
              icon: Icon(Icons.bar_chart_rounded),
              label: 'Progress',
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
            color: AppColors.petal,
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Image.asset(
                      'assets/icon/app_icon_1024.png',
                      width: 52,
                      cacheWidth: 156,
                      filterQuality: FilterQuality.medium,
                      excludeFromSemantics: true,
                    ),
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

  Widget _buildMenuItem(int index, Widget icon, Widget label) {
    final selected = index == _selected;
    final color = selected ? Colors.white : AppColors.ink;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? AppColors.rose : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _select(index),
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
