import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../core/navigation/app_destination.dart';
import '../features/audio/presentation/audio_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/more/presentation/more_screen.dart';
import '../features/video/presentation/video_screen.dart';
import '../features/work/presentation/work_screen.dart';
import 'app_scope.dart';
import '../features/popup_notices/presentation/popup_notice_host.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  AppDestinationKey _selected = AppDestinationKey.home;

  GlobalKey<NavigatorState> _media = GlobalKey<NavigatorState>();
  (String?, String?, AppDestinationKey)? _mediaScope;

  void _openVideo(Widget? detail) {
    setState(() => _selected = AppDestinationKey.video);
    if (detail == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selected == AppDestinationKey.video) {
        _media.currentState?.push(
          MaterialPageRoute<void>(builder: (_) => detail),
        );
      }
    });
  }

  Widget _mediaTab(Widget root) {
    final key = _media;
    return NavigatorPopHandler<Object?>(
      onPopWithResult: (_) => key.currentState?.maybePop(),
      child: Navigator(
        key: key,
        onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => root),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final destinations = NavigationPolicy.available(state.effectivePermissions);
    if (!destinations.any((item) => item.key == _selected))
      _selected = AppDestinationKey.home;
    final scope = (
      state.currentUser?.id,
      state.activeMembership?.church.id,
      _selected,
    );
    if (_mediaScope != scope) {
      _mediaScope = scope;
      _media = GlobalKey<NavigatorState>();
    }
    final selectedIndex = destinations.indexWhere(
      (item) => item.key == _selected,
    );
    return PopupNoticeHost(
      enabled: _selected == AppDestinationKey.home,
      child: Scaffold(
        body: switch (_selected) {
          AppDestinationKey.home => HomeScreen(onOpenVideo: _openVideo),
          AppDestinationKey.video => _mediaTab(const VideoScreen()),
          AppDestinationKey.audio => _mediaTab(const AudioScreen()),
          AppDestinationKey.work => const WorkScreen(),
          AppDestinationKey.more => const MoreScreen(),
        },
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.divider)),
          ),
          child: SafeArea(
            top: false,
            child: NavigationBar(
              height: 68,
              elevation: 0,
              backgroundColor: AppColors.surface,
              indicatorColor: AppColors.primarySoft,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              selectedIndex: selectedIndex,
              onDestinationSelected: (index) {
                if (destinations[index].key == _selected) {
                  _media.currentState?.popUntil((route) => route.isFirst);
                }
                setState(() => _selected = destinations[index].key);
                if (_selected == AppDestinationKey.home)
                  state.refreshHomeAndMembership();
              },
              destinations: [
                for (final item in destinations)
                  NavigationDestination(
                    icon: Icon(item.icon),
                    selectedIcon: Icon(item.selectedIcon),
                    label: item.label,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
