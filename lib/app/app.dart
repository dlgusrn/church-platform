import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/church/presentation/church_selection_screen.dart';
import '../features/church/presentation/join_church_selection_screen.dart';
import '../features/church/presentation/join_request_complete_screen.dart';
import '../features/church/presentation/membership_status_screen.dart';
import 'app_scope.dart';
import 'app_state.dart';
import 'main_shell.dart';

class ChurchApp extends StatelessWidget {
  const ChurchApp({super.key, required this.appState});
  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: appState,
      child: AnimatedBuilder(
        animation: appState,
        builder: (context, _) => MaterialApp(
          // Discard all pushed routes when crossing the sign-in boundary.
          key: ValueKey(appState.status == AppSessionStatus.signedOut),
          title: '교회 통합 앱',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          home: switch (appState.status) {
            AppSessionStatus.restoring => const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
            AppSessionStatus.restoreFailed => Scaffold(
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('자동 로그인을 완료하지 못했습니다.'),
                        const SizedBox(height: 8),
                        Text(appState.authError ?? '', textAlign: TextAlign.center),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: appState.restoreSession,
                          child: const Text('다시 시도'),
                        ),
                        TextButton(
                          onPressed: appState.signOut,
                          child: const Text('로그아웃하고 다른 계정으로 로그인'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            AppSessionStatus.signedOut => const LoginScreen(),
            AppSessionStatus.selectingJoinChurch =>
              const JoinChurchSelectionScreen(onboarding: true),
            AppSessionStatus.approvalPending => const JoinRequestCompleteScreen(
              onboarding: true,
            ),
            AppSessionStatus.membershipStatus => const MembershipStatusScreen(),
            AppSessionStatus.selectingChurch => const ChurchSelectionScreen(),
            AppSessionStatus.authenticated => const MainShell(),
          },
        ),
      ),
    );
  }
}
