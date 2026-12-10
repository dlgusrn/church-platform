import '../features/video/data/api_video_repository.dart';
import '../features/work/expenses/expense_repository.dart';
import '../features/audio/audio_repository.dart';
import 'package:flutter/foundation.dart';

import '../core/auth/auth_repository.dart';
import '../core/auth/last_church_store.dart';
import '../core/network/api_client.dart';
import '../core/network/api_config.dart';
import '../core/permission/app_permission.dart';
import '../core/permission/app_role.dart';
import '../core/permission/effective_permission.dart';
import '../core/permission/role_repository.dart';
import '../features/church/data/church_repository.dart';
import '../features/church/data/membership_repository.dart';
import '../features/home/data/home_repository.dart';
import '../features/home/domain/home_models.dart';
import '../features/live/data/live_access_service.dart';
import '../features/notices/data/notice_repository.dart';
import '../features/notices/domain/notice_models.dart';
import '../features/popup_notices/data/popup_notice_repository.dart';
import '../features/popup_notices/data/popup_suppression_store.dart';
import '../features/popup_notices/domain/popup_notice_models.dart';
import '../features/video/data/video_repository.dart';
import '../features/video/domain/video_models.dart';
import '../shared/models/church.dart';
import '../shared/models/user.dart';

part 'home_state.dart';
part 'notice_actions.dart';
part 'worship_actions.dart';

enum AppSessionStatus {
  restoring,
  restoreFailed,
  signedOut,
  selectingJoinChurch,
  approvalPending,
  membershipStatus,
  selectingChurch,
  authenticated,
}

enum PendingMembershipCheckResult {
  pending,
  approved,
  rejected,
  unavailable,
  error,
}

class AppState extends ChangeNotifier with _WorshipActions, _NoticeActions {
  AppState({
    required this.authRepository,
    this.lastChurchStore,
    required this.churchRepository,
    required this.membershipRepository,
    required this.roleRepository,
    required this.homeRepository,
    required this.liveAccessService,
    required this.noticeRepository,
    this.expenseRepository,
    this.audioRepository,
    this.videoRepository,
    this.popupNoticeRepository,
    PopupSuppressionStore? popupSuppressionStore,
  }) : _popupSuppressionStore = popupSuppressionStore;

  final AuthRepository authRepository;
  final LastChurchStore? lastChurchStore;
  final ChurchRepository churchRepository;
  final MembershipRepository membershipRepository;
  final RoleRepository roleRepository;
  final HomeRepository homeRepository;
  final LiveAccessService liveAccessService;
  final NoticeRepository noticeRepository;
  final ExpenseRepository? expenseRepository;
  final AudioRepository? audioRepository;
  final VideoRepository? videoRepository;
  final PopupNoticeRepository? popupNoticeRepository;
  PopupSuppressionStore? _popupSuppressionStore;
  PopupSuppressionStore get popupSuppressionStore =>
      _popupSuppressionStore ??= PopupSuppressionStore();

  AppSessionStatus status = AppSessionStatus.restoring;
  AppUser? currentUser;
  ChurchMembership? activeMembership;
  ChurchMembership? previewMembership;
  ChurchMembership? lastRequestedMembership;
  HomeContent? homeContent;
  List<Notice>? homeNotices;
  final home = HomeSections();
  String? get homeError => home.errors['live'];
  List<Church> churches = [];
  List<AppRole> roles = [];
  bool isBusy = false;
  String? authError;
  String? loginNotice;
  String? registrationError;
  String? membershipError;
  final Set<AppPermission> _runtimeAddedPermissions = {};
  int _homeLoadGeneration = 0;
  int _popupGeneration = 0;
  PopupNotice? pendingPopupNotice;
  bool popupFetchInProgress = false;
  final Set<String> _popupSessionSuppressed = {};
  final Set<String> _popupClaims = {};

  ChurchMembership? get currentChurchMembership =>
      activeMembership ?? previewMembership;
  Set<AppPermission> get effectivePermissions => {
    ...?activeMembership?.effectivePermissions,
    ..._runtimeAddedPermissions,
  };
  List<ChurchMembership> get approvedMemberships =>
      currentUser?.approvedMemberships ?? const [];
  List<Church> get joinableChurches {
    final existingIds =
        currentUser?.memberships
            .where(
              (membership) => membership.status != MembershipStatus.rejected,
            )
            .map((membership) => membership.church.id)
            .toSet() ??
        <String>{};
    return churches
        .where((church) => !existingIds.contains(church.id))
        .toList();
  }

  bool has(AppPermission permission) =>
      effectivePermissions.contains(permission);
  bool hasAny(Set<AppPermission> permissions) =>
      EffectivePermission.hasAny(effectivePermissions, permissions);
  String _popupKey(String churchId, String popupId) => '$churchId/$popupId';

  bool claimPendingPopup(PopupNotice popup) =>
      _popupClaims.add(_popupKey(popup.churchId, popup.id));
  void expirePopup(PopupNotice popup, {bool refresh = true}) {
    _popupClaims.remove(_popupKey(popup.churchId, popup.id));
    consumePopup(popup);
    if (refresh) refreshPopup();
  }

  void consumePopup(PopupNotice popup) {
    if (pendingPopupNotice?.id == popup.id &&
        pendingPopupNotice?.churchId == popup.churchId) {
      pendingPopupNotice = null;
      notifyListeners();
    }
  }

  void dismissPopupForSession(PopupNotice popup) {
    _popupSessionSuppressed.add(_popupKey(popup.churchId, popup.id));
    consumePopup(popup);
  }

  Future<void> dismissPopupForToday(PopupNotice popup) async {
    final key = _popupKey(popup.churchId, popup.id);
    consumePopup(popup);
    try {
      await popupSuppressionStore.suppressToday(
        popup.churchId,
        popup.id,
        DateTime.now(),
      );
    } catch (_) {
      // If local storage fails, still respect dismissal for this session.
      _popupSessionSuppressed.add(key);
    } finally {
      _popupClaims.remove(key);
    }
  }

  Future<void> restoreSession() async {
    status = AppSessionStatus.restoring;
    authError = null;
    notifyListeners();
    try {
      final user = await authRepository.restoreSession();
      if (user == null) {
        status = AppSessionStatus.signedOut;
        return;
      }
      currentUser = user;
      await loadCatalogs();
      final lastChurch = user.approvedMemberships.length > 1
          ? await lastChurchStore?.read(user.id)
          : null;
      final previous = user.approvedMemberships
          .where((m) => m.church.id == lastChurch)
          .firstOrNull;
      if (previous != null) {
        await activateChurch(previous);
      } else {
        await _routeAuthenticatedUser(user);
      }
    } catch (error) {
      currentUser = null;
      _clearChurchContext();
      if (error is SessionExpiredException ||
          (error is ApiException && error.statusCode == 401)) {
        await authRepository.signOut();
        status = AppSessionStatus.signedOut;
      } else {
        status = AppSessionStatus.restoreFailed;
      }
      authError = _message(error);
    } finally {
      notifyListeners();
    }
  }

  Future<void> loadCatalogs() async {
    churches = await churchRepository.getChurches();
    notifyListeners();
  }

  Future<List<AppRole>> loadRolesForActiveChurch() async {
    final churchId = activeMembership?.church.id;
    if (churchId == null || !has(AppPermission.roleView)) return const [];
    roles = await roleRepository.getRoles(churchId);
    notifyListeners();
    return roles;
  }

  Future<void> signIn({
    required String loginId,
    required String password,
  }) async {
    isBusy = true;
    loginNotice = null;
    authError = null;
    notifyListeners();
    try {
      final user = await authRepository.signIn(
        loginId: loginId,
        password: password,
      );
      _clearChurchContext();
      currentUser = user;
      await loadCatalogs();
      await _routeAuthenticatedUser(user);
    } catch (error) {
      authError = _message(error);
      status = AppSessionStatus.signedOut;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> register({
    required String name,
    required String loginId,
    required String password,
  }) async {
    isBusy = true;
    registrationError = null;
    notifyListeners();
    try {
      currentUser = await authRepository.register(
        RegisterRequest(name: name, loginId: loginId, password: password),
      );
      _clearChurchContext();
      await loadCatalogs();
      status = AppSessionStatus.selectingJoinChurch;
      return true;
    } catch (error) {
      registrationError = _message(error);
      return false;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  Future<ChurchMembership?> requestJoin(
    Church church, {
    required bool onboarding,
  }) async {
    membershipError = null;
    try {
      final membership = await membershipRepository.requestJoin(
        userId: currentUser!.id,
        churchId: church.id,
      );
      await refreshCurrentUser();
      lastRequestedMembership = membership;
      if (onboarding) status = AppSessionStatus.approvalPending;
      notifyListeners();
      return membership;
    } catch (error) {
      membershipError = _message(error);
      notifyListeners();
      return null;
    }
  }

  Future<PendingMembershipCheckResult> checkPendingMembershipApproval() async {
    final requested = lastRequestedMembership;
    if (requested == null) return PendingMembershipCheckResult.unavailable;

    membershipError = null;
    try {
      // The membership response is the source of truth here. A pending
      // membership must never become an active church context merely so the
      // user can leave the confirmation screen.
      await refreshCurrentUser();
      final membership = currentUser?.memberships
          .where((item) => item.id == requested.id)
          .firstOrNull;
      if (membership == null) {
        await _routeAuthenticatedUser(currentUser!);
        notifyListeners();
        return PendingMembershipCheckResult.unavailable;
      }

      lastRequestedMembership = membership;
      switch (membership.status) {
        case MembershipStatus.pending:
          activeMembership = null;
          previewMembership = null;
          status = AppSessionStatus.approvalPending;
          notifyListeners();
          return PendingMembershipCheckResult.pending;
        case MembershipStatus.approved:
          await activateChurch(membership);
          return PendingMembershipCheckResult.approved;
        case MembershipStatus.rejected:
          _clearChurchContext();
          await _routeAuthenticatedUser(currentUser!);
          notifyListeners();
          return PendingMembershipCheckResult.rejected;
      }
    } catch (error) {
      membershipError = _message(error);
      notifyListeners();
      return PendingMembershipCheckResult.error;
    }
  }

  Future<void> activateChurch(ChurchMembership membership) async {
    if (!membership.isApproved ||
        currentUser?.memberships.any((item) => item.id == membership.id) !=
            true)
      return;
    final transitionGeneration = _invalidateHomeContent();
    _runtimeAddedPermissions.clear();
    membershipError = null;
    notifyListeners();
    try {
      final breakdown = await membershipRepository.getPermissions(
        membership.id,
      );
      if (transitionGeneration != _homeLoadGeneration) return;
      membership = membership.copyWith(
        role: membership.role == null
            ? null
            : AppRole(
                id: membership.role!.id,
                code: membership.role!.code,
                name: membership.role!.name,
                isSystem: membership.role!.isSystem,
                defaultPermissions: breakdown.rolePermissions,
              ),
        addedPermissions: breakdown.grantedPermissions,
        excludedPermissions: breakdown.deniedPermissions,
        resolvedPermissions: breakdown.effectivePermissions,
      );
      _replaceCurrentMembership(membership);
    } catch (error) {
      if (transitionGeneration != _homeLoadGeneration) return;
      if (status == AppSessionStatus.restoring) rethrow;
      membershipError = _message(error);
      status = AppSessionStatus.selectingChurch;
      notifyListeners();
      return;
    }
    previewMembership = null;
    activeMembership = membership;
    lastChurchStore?.remember(membership.userId, membership.church.id);
    status = AppSessionStatus.authenticated;
    await _loadHome(membership);
    if (activeMembership?.id == membership.id) _loadCurrentPopup(membership);
  }

  Future<void> _loadHome(ChurchMembership membership) async {
    final generation = ++_homeLoadGeneration;
    await home.load(this, membership, generation);
  }

  Future<void> refreshVideos() => home.refreshVideos(this);

  Future<void> refreshLive() => home.refreshLive(this);

  Future<void> refreshHomeAndMembership() async {
    final previous = activeMembership;
    final userId = currentUser?.id;
    if (previous == null || userId == null) return reloadHome();
    final generation = _homeLoadGeneration;
    AppUser? updated;
    try {
      updated = await authRepository.getUser(userId);
    } catch (_) {
      // Home sections can still refresh independently.
    }
    if (generation != _homeLoadGeneration || currentUser?.id != userId ||
        activeMembership?.id != previous.id) return;
    if (updated != null) {
      final next = updated.approvedMemberships.where((m) => m.id == previous.id).firstOrNull;
      if (next == null) {
        currentUser = updated;
        _clearChurchContext();
        await _routeAuthenticatedUser(updated);
        notifyListeners();
        return;
      }
      if (updated.isPlatformAdmin != currentUser?.isPlatformAdmin ||
          next.church.name != previous.church.name ||
          !listEquals(updated.memberships.map((m) => (m.id, m.status, m.church.name)).toList(),
              currentUser?.memberships.map((m) => (m.id, m.status, m.church.name)).toList()) ||
          updated.name != currentUser?.name || updated.email != currentUser?.email ||
          updated.phone != currentUser?.phone || next.role?.id != previous.role?.id || next.role?.name != previous.role?.name ||
          !setEquals(next.effectivePermissions, previous.effectivePermissions)) {
        currentUser = updated;
        await activateChurch(next);
        return;
      }
    }
    _loadCurrentPopup(previous);
    await reloadHome();
  }

  Future<void> reloadHome() async {
    final membership = currentChurchMembership;
    if (membership != null) await _loadHome(membership);
  }

  Future<void> refreshChurchSelection() async {
    final user = currentUser;
    if (user == null) return;
    final updated = await authRepository.getUser(user.id);
    if (!identical(currentUser, user) ||
        status != AppSessionStatus.selectingChurch) return;
    if (updated == null || updated.id != user.id) {
      throw StateError('교회 목록을 새로 불러오지 못했습니다.');
    }
    currentUser = updated;
    final activeId = activeMembership?.id;
    final active = updated.approvedMemberships
        .where((m) => m.id == activeId)
        .firstOrNull;
    if (activeId != null && active == null) _clearChurchContext();
    activeMembership = active;
    if (updated.approvedMemberships.isEmpty) await _routeAuthenticatedUser(updated);
    notifyListeners();
  }

  void requestChurchSelection() {
    if (currentUser?.isPlatformAdmin == true || approvedMemberships.length > 1) {
      status = AppSessionStatus.selectingChurch;
      notifyListeners();
    }
  }

  void cancelChurchSelection() {
    if (currentChurchMembership != null) {
      status = AppSessionStatus.authenticated;
      notifyListeners();
    }
  }

  void toggleRuntimePermission(AppPermission permission) {
    if (_runtimeAddedPermissions.contains(permission)) {
      _runtimeAddedPermissions.remove(permission);
    } else {
      _runtimeAddedPermissions.add(permission);
    }
    notifyListeners();
  }

  void applyProfile(AppUser updated) {
    final user = currentUser;
    if (user == null || user.id != updated.id) return;
    currentUser = updated.copyWith(memberships: user.memberships);
    notifyListeners();
  }

  Future<void> refreshCurrentUser() async {
    final userId = currentUser?.id;
    if (userId == null) return;
    currentUser = await authRepository.getUser(userId);
    if (activeMembership != null) {
      activeMembership = currentUser?.memberships
          .where((item) => item.id == activeMembership!.id)
          .firstOrNull;
    }
    if (previewMembership != null) {
      previewMembership = currentUser?.memberships
          .where((item) => item.id == previewMembership!.id)
          .firstOrNull;
      if (previewMembership?.isApproved == true) {
        activeMembership = previewMembership;
        previewMembership = null;
      }
    }
    notifyListeners();
  }

  Future<AppUser?> userForMembership(ChurchMembership membership) =>
      membership.applicantName == null
      ? authRepository.getUser(membership.userId)
      : Future.value(
          AppUser(
            id: membership.userId,
            name: membership.applicantName!,
            loginId: membership.applicantLoginId ?? '',
            memberships: const [],
          ),
        );

  Future<List<ChurchMembership>> getPendingMemberships() async {
    final churchId = activeMembership?.church.id;
    if (churchId == null || !has(AppPermission.memberView)) return const [];
    return membershipRepository.getPendingMemberships(churchId: churchId);
  }

  Future<bool> approveMembership({
    required ChurchMembership membership,
    required AppRole role,
    required Set<AppPermission> addedPermissions,
    required Set<AppPermission> excludedPermissions,
  }) async {
    membershipError = null;
    try {
      await membershipRepository.approve(
        churchId: membership.church.id,
        membershipId: membership.id,
        role: role,
        addedPermissions: addedPermissions,
        excludedPermissions: excludedPermissions,
      );
      await refreshCurrentUser();
      notifyListeners();
      return true;
    } catch (error) {
      membershipError = _message(error);
      notifyListeners();
      return false;
    }
  }

  Future<bool> rejectMembership(ChurchMembership membership) async {
    membershipError = null;
    try {
      await membershipRepository.reject(
        churchId: membership.church.id,
        membershipId: membership.id,
      );
      await refreshCurrentUser();
      notifyListeners();
      return true;
    } catch (error) {
      membershipError = _message(error);
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateMembershipPermissions({
    required ChurchMembership membership,
    required AppRole role,
    required Set<AppPermission> addedPermissions,
    required Set<AppPermission> excludedPermissions,
  }) async {
    membershipError = null;
    try {
      await membershipRepository.updatePermissions(
        churchId: membership.church.id,
        membershipId: membership.id,
        role: role,
        addedPermissions: addedPermissions,
        excludedPermissions: excludedPermissions,
      );
      if (membership.userId != currentUser?.id) return true;
      await refreshCurrentUser();
      final refreshed = currentUser?.memberships
          .where((item) => item.id == membership.id)
          .firstOrNull;
      if (refreshed != null) await activateChurch(refreshed);
      return true;
    } catch (error) {
      membershipError = _message(error);
      notifyListeners();
      return false;
    }
  }

  Future<void> signOut({String? notice}) async {
    await authRepository.signOut();
    currentUser = null;
    _clearChurchContext();
    status = AppSessionStatus.signedOut;
    loginNotice = notice;
    authError = null;
    registrationError = null;
    membershipError = null;
    _popupSessionSuppressed.clear();
    _popupClaims.clear();
    pendingPopupNotice = null;
    notifyListeners();
  }

  void _clearChurchContext() {
    activeMembership = null;
    previewMembership = null;
    lastRequestedMembership = null;
    _invalidateHomeContent();
    roles = [];
    _runtimeAddedPermissions.clear();
    _popupGeneration++;
    popupFetchInProgress = false;
    pendingPopupNotice = null;
  }

  void refreshRecentNotices() {
    final id = activeMembership?.church.id;
    if (id != null && !home.loading('notices')) _reloadHomeNotices(id);
  }

  void refreshPopup() {
    final membership = activeMembership;
    if (membership != null && !popupFetchInProgress) {
      _loadCurrentPopup(membership);
    }
  }

  Future<void> _loadCurrentPopup(ChurchMembership membership) async {
    final repository = popupNoticeRepository;
    if (repository == null || !membership.isApproved) return;
    final generation = ++_popupGeneration;
    final previous = pendingPopupNotice;
    popupFetchInProgress = true;
    try {
      final popup = await repository.current(membership.church.id);
      if (generation != _popupGeneration || activeMembership?.id != membership.id) return;
      if (popup == null || popup.churchId != membership.church.id) {
        pendingPopupNotice = null;
        return;
      }
      final key = _popupKey(popup.churchId, popup.id);
      final hidden = await popupSuppressionStore.isSuppressedToday(
        popup.churchId, popup.id, DateTime.now(),
      );
      if (generation != _popupGeneration || activeMembership?.id != membership.id) return;
      pendingPopupNotice = hidden || _popupSessionSuppressed.contains(key) ||
              _popupClaims.contains(key)
          ? null
          : popup;
    } catch (_) {
      // A popup failure must not block authenticated home entry.
    } finally {
      if (generation == _popupGeneration) {
        popupFetchInProgress = false;
        if (previous != pendingPopupNotice) notifyListeners();
      }
    }
  }

  int _invalidateHomeContent() {
    homeContent = null;
    homeNotices = null;
    home.clear();
    return ++_homeLoadGeneration;
  }

  Future<void> _reloadHomeNotices(String churchId) async {
    if (!has(AppPermission.noticeView) ||
        activeMembership?.church.id != churchId) {
      return;
    }
    await home.refreshNotices(this, churchId, _homeLoadGeneration);
  }

  void _homeChanged() => notifyListeners();

  Future<void> handleSessionExpired() async {
    currentUser = null;
    _clearChurchContext();
    authError = '로그인 세션이 만료되었습니다. 다시 로그인해주세요.';
    status = AppSessionStatus.signedOut;
    notifyListeners();
  }

  Future<void> _routeAuthenticatedUser(AppUser user) async {
    final approved = user.approvedMemberships;
    if (approved.length == 1) {
      await activateChurch(approved.single);
    } else if (approved.length > 1) {
      status = AppSessionStatus.selectingChurch;
    } else {
      final pending = user.memberships
          .where((item) => item.status == MembershipStatus.pending)
          .firstOrNull;
      if (pending != null) {
        lastRequestedMembership = pending;
        status = AppSessionStatus.approvalPending;
      } else if (user.memberships.isNotEmpty) {
        status = AppSessionStatus.membershipStatus;
      } else {
        status = AppSessionStatus.selectingJoinChurch;
      }
    }
  }

  void _replaceCurrentMembership(ChurchMembership updated) {
    final user = currentUser;
    if (user == null) return;
    currentUser = user.copyWith(
      memberships: [
        for (final membership in user.memberships)
          if (membership.id == updated.id) updated else membership,
      ],
    );
  }

  static String _message(Object error) => switch (error) {
    AuthException(:final message) => message,
    MembershipException(:final message) => message,
    HomeDataException(:final message) => message,
    ApiException(:final message) => message,
    ApiConfigurationException(:final message) => message,
    _ => '요청을 처리하지 못했습니다. 잠시 후 다시 시도해주세요.',
  };
}
