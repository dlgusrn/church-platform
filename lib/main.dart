import 'features/work/expenses/expense_repository.dart';
import 'features/audio/audio_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'app/app.dart';
import 'app/app_state.dart';
import 'core/auth/api_auth_repository.dart';
import 'core/auth/last_church_store.dart';
import 'core/auth/mock_auth_repository.dart';
import 'core/mock/mock_app_data_store.dart';
import 'core/network/api_client.dart';
import 'core/network/api_config.dart';
import 'core/network/http_transport.dart';
import 'core/network/token_store.dart';
import 'core/permission/api_role_repository.dart';
import 'core/permission/mock_role_repository.dart';
import 'features/church/data/api_church_repository.dart';
import 'features/church/data/api_membership_repository.dart';
import 'features/church/data/mock_church_repository.dart';
import 'features/church/data/mock_membership_repository.dart';
import 'features/home/data/mock_home_repository.dart';
import 'features/home/data/api_home_repository.dart';
import 'features/live/data/api_live_access_service.dart';
import 'features/notices/data/api_notice_repository.dart';
import 'features/notices/data/mock_notice_repository.dart';
import 'features/popup_notices/data/api_popup_notice_repository.dart';
import 'features/video/data/api_video_repository.dart';
import 'features/video/data/mock_video_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  late final AppState appState;
  if (kDebugMode && ApiConfig.useMockRepositories) {
    final store = MockAppDataStore();
    final home = MockHomeRepository();
    appState = AppState(
      authRepository: MockAuthRepository(store),
      churchRepository: MockChurchRepository(store),
      membershipRepository: MockMembershipRepository(store),
      roleRepository: MockRoleRepository(store),
      homeRepository: home,
      liveAccessService: home.liveAccess,
      noticeRepository: MockNoticeRepository(),
      videoRepository: MockVideoRepository(),
    );
  } else {
    Uri baseUri;
    try {
      baseUri = ApiConfig.requireBaseUri();
    } on ApiConfigurationException {
      baseUri = Uri();
    }
    if (kDebugMode) {
      debugPrint('[API] Base URL: $baseUri');
    }
    final client = ApiClient(
      baseUri: baseUri,
      transport: createPlatformHttpTransport(),
      tokenStore: PlatformSecureTokenStore(),
    );
    appState = AppState(
      authRepository: ApiAuthRepository(client),
      lastChurchStore: LastChurchStore(baseUri.toString()),
      churchRepository: ApiChurchRepository(client),
      membershipRepository: ApiMembershipRepository(client),
      roleRepository: ApiRoleRepository(client),
      homeRepository: ApiHomeRepository(client),
      liveAccessService: ApiLiveAccessService(client),
      noticeRepository: ApiNoticeRepository(client),
      expenseRepository: ExpenseRepository(client),
      audioRepository: AudioRepository(client),
      videoRepository: ApiVideoRepository(client),
      popupNoticeRepository: ApiPopupNoticeRepository(client),
    );
    client.onSessionExpired = appState.handleSessionExpired;
  }
  runApp(ChurchApp(appState: appState));
  await appState.restoreSession();
}
