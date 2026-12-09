import 'dart:async';

import 'package:biblebookapp/view/constants/colors.dart';
import 'package:biblebookapp/view/constants/theme_provider.dart';
import 'package:biblebookapp/view/constants/images.dart';
import 'package:biblebookapp/core/notifiers/cache.notifier.dart';
import 'package:biblebookapp/view/screens/authenitcation/view/login_screen.dart';
import 'package:biblebookapp/view/screens/authenitcation/view/widget/referral_code_bottom_sheet.dart';
import 'package:biblebookapp/view/screens/prayer_wall/post_prayer_screen.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_wall_comments_sheet.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_wall_local_store.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_wall_login_required_dialog.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_wall_models.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_share_screen.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_wall_report_dialog.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_wall_service.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_wall_status_dialog.dart';
import 'package:biblebookapp/view/screens/prayer_wall/prayer_wall_user_profile_screen.dart';
import 'package:biblebookapp/view/screens/profile/view/edit_profile_screen.dart';
import 'package:biblebookapp/view/screens/profile/view/profile_screen.dart';
import 'package:biblebookapp/view/screens/milestones/milestone_celebration_coordinator.dart';
import 'package:biblebookapp/utils/network_error_message.dart';
import 'package:biblebookapp/view/constants/constant.dart';
import 'package:biblebookapp/services/analytics/mixpanel_analytics_service.dart';
import 'package:biblebookapp/view/widget/delayed_barrier_dismiss.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';
import 'package:provider/provider.dart';

/// Prayer Wall — lists `GET /api/prayers`, supports category filter, like & comment counts.
class PrayerWallScreen extends StatefulWidget {
  const PrayerWallScreen({
    super.key,
    this.openMyProfile = false,
    this.openPostedPrayer,
    this.startPostWithDescription,
  });

  /// When set, Post a Prayer opens once (after the usual login check) with
  /// this text filled in as the description. The user still reviews and
  /// submits it themself.
  final String? startPostWithDescription;

  /// Additive: open Prayer Profile (My Profile) after login check.
  final bool openMyProfile;

  /// Open this prayer's detail after the wall home is shown.
  final PrayerWallItem? openPostedPrayer;

  @override
  State<PrayerWallScreen> createState() => _PrayerWallScreenState();
}

class _PrayerWallScreenState extends State<PrayerWallScreen>
    with WidgetsBindingObserver {
  static const List<String> _sortOptions = [
    'Latest',
    'Most prayed',
  ];
  static const List<String> _myPrayerSortOptions = [
    'Current',
    'Expired',
  ];
  static const List<String> _filterCategories = [
    'All',
    'Health',
    'Family',
    'Financial',
    'Job',
    'Gratitude',
    'Others',
  ];

  List<PrayerWallItem> _all = [];
  Map<String, int> _likeCounts = {};
  Map<String, int> _commentCounts = {};
  final Map<String, GlobalKey<_PrayHandsFloaterState>> _prayFloatKeys = {};
  Map<String, String> _prayerAuthorMap = {};
  Map<String, String> _prayerAuthorUserIdMap = {};
  Set<String> _myPrayerIds = {};
  /// UI-only: prayers reported on this device (flag highlight).
  Set<String> _reportedPrayerIds = {};
  /// UI-only: prayer `_id`s blocked on this device (hide those prayers).
  Set<String> _blockedUserIds = {};
  /// UI-only: blocked id → display name for Blocked list (local cache).
  Map<String, String> _blockedDisplayNames = {};
  String _filter = 'All';
  String _sort = 'Latest';
  /// Inside My Prayers: Current (active) vs Expired (prayer-history).
  String _myPrayerSort = 'Current';
  bool _loading = true;
  String? _error;
  bool _authLoading = true;
  bool _isLoggedIn = false;
  String? _userName;
  String? _userId;
  String? _userEmail;
  /// Resolve `user_id` from POST /api/users/resolve (additive ownership check).
  String? _resolveUserId;
  /// Name last saved when posting (fallback display).
  String? _localDisplayName;
  /// Cached profile photo URL (fallback for my posts if API omits image).
  String? _viewerProfileImage;
  /// Country saved on Edit Bible Profile (show on Prayer Profile if set).
  String? _viewerCountry;
  int _ownFollowersCount = 0;
  int _ownFollowingCount = 0;
  final Set<String> _expandedOwnRecentPrayerIds = {};
  bool _didAutoOpenMyProfile = false;
  bool _didAutoOpenPostedPrayer = false;
  final CacheNotifier _cacheNotifier = CacheNotifier();

  /// Logged-in name if any, otherwise last locally saved post name.
  String get _viewerDisplayName {
    final u = (_userName ?? '').trim();
    if (u.isNotEmpty) return u;
    return (_localDisplayName ?? '').trim();
  }

  /// Maps prayer ObjectId → like document `_id` for unlike (persisted).
  Map<String, String> _likeIdByPrayerId = {};
  final Set<String> _likeToggleBusy = {};
  bool _statusPromptShowing = false;
  bool _openingPostPrayer = false;

  /// UI-only: My Prayer section — posted prayers + blocked list tabs.
  bool _showingHistory = false;
  bool _historyLoading = false;
  String? _historyError;
  List<PrayerWallItem> _historyItems = [];
  /// Additive: expired prayers from GET /api/prayer-history (My Prayers → Expired).
  List<PrayerWallItem> _expiredHistoryItems = [];
  bool _openingHistory = false;

  /// Additive: rotating queue (Hotspot / In Waiting / Coming Up Next).
  PrayerQueueCurrentResult? _queueCurrent;
  PrayerQueueListResult? _queueList;
  String? _queueError;
  bool _queueLoading = false;
  Timer? _queueTickTimer;
  DateTime? _queueSlotEndsAt;
  /// Server remaining time when the queue was fetched. Counted down with a
  /// clock that ignores a manual phone date change.
  int? _queueMsAtFetch;
  final Stopwatch _queueCountdown = Stopwatch();
  bool _waitingViewAll = false;
  /// Prevents double-tap from stacking multiple Hotspot/Prayer detail routes.
  bool _openingQueueDetail = false;

  /// UI-only: blocked prayers list (unblock + count).
  bool _showingBlocked = false;
  /// Ignores repeat ⋮ taps while the Prayer Profile menu is opening/open.
  bool _profileMenuBusy = false;
  /// True when My Prayers sort is Expired.
  bool get _showingExpired =>
      _showingHistory && !_showingBlocked && _myPrayerSort == 'Expired';
  bool _blockedApiRestoreBusy = false;
  /// Login email the in-memory blocked list was loaded for (account scoping).
  String? _blockedListAccountEmail;
  /// Login email [_myPrayerIds] belongs to (account scoping).
  String? _myPrayerListAccountEmail;

  /// True when keyboard is up or a text field is focused (hide FAB overlay).
  bool get _hideFabForInput {
    // While Login/Sign Up covers Wall, keep FAB hidden and ignore underlaid focus.
    if (_suspendFocusFabListener) return true;
    final mqBottom = MediaQuery.viewInsetsOf(context).bottom;
    if (mqBottom > 0) return true;
    final view = View.maybeOf(context);
    if (view != null &&
        view.viewInsets.bottom / view.devicePixelRatio > 0) {
      return true;
    }
    final focusCtx = FocusManager.instance.primaryFocus?.context;
    if (focusCtx == null) return false;
    return focusCtx.findAncestorWidgetOfExactType<TextField>() != null ||
        focusCtx.findAncestorWidgetOfExactType<TextFormField>() != null ||
        focusCtx.widget is EditableText;
  }

  /// UI-only: pause FAB focus rebuilds while Login/Sign Up covers the Wall.
  bool _suspendFocusFabListener = false;

  /// UI-only: freeze Wall MediaQuery while auth is open so keyboard insets
  /// on Sign Up do not rebuild Wall and dismiss the keypad.
  MediaQueryData? _frozenMediaQueryDuringAuth;

  void _onFocusOrMetricsChanged() {
    if (_suspendFocusFabListener) return;
    if (mounted) setState(() {});
  }

  bool _looksOffline(Object e) => isNetworkRelatedError(e);

  String _friendlyError(Object e) => userFacingNetworkMessage(e);

  void _showAppleToast(String message) {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Positioned(
        left: 24,
        right: 24,
        bottom: 88,
        child: IgnorePointer(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.82),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    Future.delayed(const Duration(milliseconds: 1400), () => entry.remove());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_onFocusOrMetricsChanged);
    unawaited(MixpanelAnalyticsService.trackPrayerWallOpened(source: 'home'));
    unawaited(PrayerWallLocalStore.markWallOpened());
    _hydrateLikesFromDisk();
    _hydratePrayerAuthorsFromDisk();
    _hydratePrayerAuthorUserIdsFromDisk();
    _hydrateMyPrayerIdsFromDisk();
    _hydrateReportedPrayerIdsFromDisk();
    _hydrateBlockedUserIdsFromDisk();
    // Resolve viewer user_id first so wall/queue GET sends
    // excludeBlockedForUserId (two-way block) instead of a plain list.
    unawaited(_bootstrapWallLoads());
    final posted = widget.openPostedPrayer;
    if (posted != null && posted.id.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_openPostedPrayerDetail());
      });
    }
  }

  Future<void> _bootstrapWallLoads() async {
    await _loadAuthAndLocalName();
    if (!mounted) return;
    final draft = (widget.startPostWithDescription ?? '').trim();
    if (draft.isNotEmpty && !_didAutoOpenPostDraft) {
      _didAutoOpenPostDraft = true;
      if (_isLoggedIn) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          unawaited(_openPostPrayerScreen(
            showSuccessToast: true,
            initialDescription: draft,
          ));
        });
      } else {
        // Logged out: only show the wall. No login pop-up on arrival; the
        // draft is used the first time the user taps "+".
        _pendingPostDraft = draft;
      }
    }
    unawaited(_refreshQueue());
    await _refresh();
  }

  Future<void> _openPostedPrayerDetail() async {
    final item = widget.openPostedPrayer;
    if (item == null || _didAutoOpenPostedPrayer || !mounted) return;
    _didAutoOpenPostedPrayer = true;
    if (!_myPrayerIds.contains(item.id)) {
      setState(() {
        _myPrayerIds = {..._myPrayerIds, item.id};
      });
    }
    await _openQueuePrayerDetail(item);
  }

  @override
  void dispose() {
    _queueTickTimer?.cancel();
    _queueCountdown.stop();
    FocusManager.instance.removeListener(_onFocusOrMetricsChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    _onFocusOrMetricsChanged();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Timer and countdown pause in background; reload queue on return.
    if (state == AppLifecycleState.resumed && mounted && !_showingHistory) {
      unawaited(_refreshQueue());
    }
  }

  Future<void> _loadAuthAndLocalName() async {
    try {
      final authtoken = await _cacheNotifier.readCache(key: 'authtoken');
      final userid = await _cacheNotifier.readCache(key: 'userid');
      final name = await _cacheNotifier.readCache(key: 'name');
      final emailCache = await _cacheNotifier.readCache(key: 'user');
      final profileImage =
          await _cacheNotifier.readCache(key: 'profile_image');
      final countryCache = await _cacheNotifier.readCache(key: 'country');
      final localName = await PrayerWallLocalStore.loadLastDisplayName();

      final loggedIn = (authtoken != null && authtoken.toString().isNotEmpty) ||
          (userid != null && userid.toString().isNotEmpty);
      final email = (emailCache ?? '').toString().trim();

      if (!mounted) return;
      setState(() {
        _isLoggedIn = loggedIn;
        _userId = userid?.toString();
        _userName = name?.toString();
        _userEmail = loggedIn && email.isNotEmpty ? email : null;
        _localDisplayName = localName;
        final img = profileImage?.toString().trim() ?? '';
        _viewerProfileImage = img.isNotEmpty ? img : null;
        final country = countryCache?.toString().trim() ?? '';
        _viewerCountry = country.isNotEmpty ? country : null;
        _authLoading = false;
      });
      if (loggedIn && email.isNotEmpty) {
        await _syncBlockedUserIdsForAccount(email);
        await _syncMyPrayerIdsForAccount(email);
        await _hydrateResolveUserId();
        // Rebuild again once resolve user_id is ready (re-login ownership).
        await _rebuildMyPrayerIdsForCurrentAccount();
      } else {
        await _syncBlockedUserIdsForAccount(null);
        await _syncMyPrayerIdsForAccount(null);
        if (!mounted) return;
        setState(() => _resolveUserId = null);
      }
      if (!mounted) return;
      unawaited(_restoreBlockedUserIdsFromApi());
      if (widget.openMyProfile &&
          loggedIn &&
          !_didAutoOpenMyProfile &&
          !_showingHistory) {
        _didAutoOpenMyProfile = true;
        unawaited(_openMyPrayerHistory());
      }
    } catch (_) {
      if (!mounted) return;
      final localName = await PrayerWallLocalStore.loadLastDisplayName();
      if (!mounted) return;
      setState(() {
        _isLoggedIn = false;
        _userId = null;
        _userName = null;
        _userEmail = null;
        _localDisplayName = localName;
        _viewerProfileImage = null;
        _viewerCountry = null;
        _resolveUserId = null;
        _authLoading = false;
      });
    }
  }

  Future<void> _reloadLocalDisplayName() async {
    final n = await PrayerWallLocalStore.loadLastDisplayName();
    if (!mounted) return;
    setState(() => _localDisplayName = n);
  }

  Future<void> _hydrateLikesFromDisk() async {
    final m = await PrayerWallLocalStore.loadLikeMap();
    if (!mounted) return;
    setState(() => _likeIdByPrayerId = m);
  }

  Future<void> _hydratePrayerAuthorsFromDisk() async {
    final m = await PrayerWallLocalStore.loadPrayerAuthorMap();
    if (!mounted) return;
    setState(() => _prayerAuthorMap = m);
  }

  Future<void> _hydratePrayerAuthorUserIdsFromDisk() async {
    final m = await PrayerWallLocalStore.loadPrayerAuthorUserIdMap();
    if (!mounted) return;
    setState(() => _prayerAuthorUserIdMap = m);
  }

  Future<void> _mergeAuthorUserIdsFromPrayers(List<PrayerWallItem> prayers) async {
    final m = await PrayerWallLocalStore.loadPrayerAuthorUserIdMap();
    var changed = false;
    for (final p in prayers) {
      // Prefer resolve identityUserId (person id) when API sends it.
      final uid = (p.identityUserId ?? p.authorUserId ?? '').trim();
      if (uid.isEmpty) continue;
      if (m[p.id] == uid) continue;
      m[p.id] = uid;
      changed = true;
    }
    if (!changed) return;
    await PrayerWallLocalStore.savePrayerAuthorUserIdMap(m);
    if (!mounted) return;
    setState(() => _prayerAuthorUserIdMap = m);
  }

  /// My Prayers / ownership: prayer email must match this login when email is known.
  bool _prayerMatchesLoginEmail(PrayerWallItem item, [String? emailOverride]) {
    final want = (emailOverride ?? _userEmail ?? '').trim().toLowerCase();
    if (want.isEmpty) return true;
    final prayerEmail = (item.email ?? '').trim().toLowerCase();
    return prayerEmail.isNotEmpty && prayerEmail == want;
  }

  /// Additive: rebuild My Prayer ids for this login from device-owned + wall
  /// email/identity matches (fixes empty My Prayers after logout → login).
  Future<void> _rebuildMyPrayerIdsForCurrentAccount() async {
    final want = (_userEmail ?? '').trim().toLowerCase();
    if (want.isEmpty) {
      await PrayerWallLocalStore.saveMyPrayerIds({});
      if (!mounted) return;
      setState(() => _myPrayerIds = {});
      return;
    }

    final owned = await PrayerWallLocalStore.loadOwnedPrayerIds();
    final merged = <String>{...owned};
    final resolveId = (_resolveUserId ?? '').trim();

    for (final p in _all) {
      final prayerEmail = (p.email ?? '').trim().toLowerCase();
      if (prayerEmail.isNotEmpty && prayerEmail == want) {
        merged.add(p.id);
        continue;
      }
      if (resolveId.isEmpty) continue;
      if ((p.identityUserId ?? '').trim() == resolveId) {
        merged.add(p.id);
        continue;
      }
      final mapped = (_prayerAuthorUserIdMap[p.id] ?? '').trim();
      final authorUid = (p.authorUserId ?? '').trim();
      if (mapped == resolveId || authorUid == resolveId) {
        merged.add(p.id);
      }
    }

    await PrayerWallLocalStore.saveMyPrayerIds(merged);
    if (!mounted) return;
    setState(() => _myPrayerIds = merged);
  }

  /// Drop previous account's posted-id cache when login email changes,
  /// then rebuild for the current account (do not leave My Prayers empty).
  Future<void> _syncMyPrayerIdsForAccount(String? email) async {
    final key = (email ?? '').trim().toLowerCase();
    if (key.isEmpty) {
      if (!mounted) return;
      setState(() {
        _myPrayerIds = {};
        _myPrayerListAccountEmail = null;
      });
      await PrayerWallLocalStore.saveMyPrayerIds({});
      return;
    }
    final switched = _myPrayerListAccountEmail != key;
    if (!mounted) return;
    setState(() => _myPrayerListAccountEmail = key);
    if (switched) {
      await PrayerWallLocalStore.saveMyPrayerIds({});
      if (!mounted) return;
      setState(() => _myPrayerIds = {});
    }
    await _rebuildMyPrayerIdsForCurrentAccount();
  }

  Future<void> _hydrateMyPrayerIdsFromDisk() async {
    final want = (_userEmail ?? '').trim().toLowerCase();
    if (want.isNotEmpty && _myPrayerListAccountEmail != want) {
      await _syncMyPrayerIdsForAccount(_userEmail);
      return;
    }
    await _rebuildMyPrayerIdsForCurrentAccount();
  }

  Future<void> _hydrateReportedPrayerIdsFromDisk() async {
    final s = await PrayerWallLocalStore.loadReportedPrayerIds();
    if (!mounted) return;
    setState(() => _reportedPrayerIds = s);
  }

  /// Additive: cache resolve `user_id` for prayer ownership after logout/reinstall.
  Future<void> _hydrateResolveUserId() async {
    if (!_isLoggedIn) {
      if (!mounted) return;
      setState(() => _resolveUserId = null);
      return;
    }
    final cached = await PrayerWallLocalStore.loadIdentityUserId();
    final id = (cached != null && cached.isNotEmpty)
        ? cached
        : await PrayerWallService.ensureIdentityUserId();
    if (!mounted) return;
    setState(() => _resolveUserId = id);
  }

  Future<void> _hydrateBlockedUserIdsFromDisk() async {
    // Account-scoped list loads in [_loadAuthAndLocalName]; avoid stale device-wide ids.
    if (!mounted) return;
    setState(() {
      _blockedUserIds = {};
      _blockedDisplayNames = {};
    });
  }

  /// Load blocked ids for the current login email only (not other accounts).
  Future<void> _syncBlockedUserIdsForAccount(String? email) async {
    final key = (email ?? '').trim().toLowerCase();
    if (key.isEmpty) {
      if (!mounted) return;
      setState(() {
        _blockedUserIds = {};
        _blockedDisplayNames = {};
        _blockedListAccountEmail = null;
      });
      return;
    }
    final forAccount =
        await PrayerWallLocalStore.loadBlockedUserIdsForEmail(key);
    final names =
        await PrayerWallLocalStore.loadBlockedDisplayNamesForEmail(key);
    if (!mounted) return;
    setState(() {
      _blockedUserIds = forAccount;
      _blockedDisplayNames = names;
      _blockedListAccountEmail = key;
    });
  }

  /// Additive: refill local blocked ids from GET /api/blocked-users.
  /// Same `user_id` as POST (this account's prayer `_id`s). Does not change
  /// block/unblock POST/DELETE or how the wall hides blocked prayers.
  Future<void> _restoreBlockedUserIdsFromApi({
    List<PrayerWallItem>? prayers,
  }) async {
    if (!mounted || _blockedApiRestoreBusy) return;
    var email = (_userEmail ?? '').trim();
    var loggedIn = _isLoggedIn;
    if (!loggedIn || email.isEmpty) {
      try {
        final authtoken = await _cacheNotifier.readCache(key: 'authtoken');
        final userid = await _cacheNotifier.readCache(key: 'userid');
        final emailCache = await _cacheNotifier.readCache(key: 'user');
        loggedIn = loggedIn ||
            (authtoken != null && authtoken.toString().isNotEmpty) ||
            (userid != null && userid.toString().isNotEmpty);
        if (email.isEmpty) {
          email = (emailCache ?? '').toString().trim();
        }
      } catch (_) {}
    }
    if (!loggedIn) return;

    final emailKey = email.trim().toLowerCase();
    if (_blockedListAccountEmail != emailKey) {
      await _syncBlockedUserIdsForAccount(email);
      if (!mounted) return;
    }

    if (_blockedApiRestoreBusy) return;
    _blockedApiRestoreBusy = true;
    try {
      final fromApi =
          await PrayerWallService.fetchBlockedUsersDetailedForAccount(
        email: email,
      );
      if (!mounted) return;
      // Additive: empty GET must not wipe local blocks (race after Block).
      if (fromApi.ids.isEmpty) {
        print(
          'PrayerWall restore blocked: GET empty — keep local '
          '(${_blockedUserIds.length})',
        );
        return;
      }
      // Merge server + this account's local ids (do not drop local person ids).
      final merged = <String>{..._blockedUserIds, ...fromApi.ids};
      await PrayerWallLocalStore.saveBlockedUserIds(merged, email: email);
      // Additive: persist names from GET for Blocked list (after reinstall).
      final mergedNames = Map<String, String>.from(_blockedDisplayNames);
      for (final e in fromApi.names.entries) {
        final n = e.value.trim();
        if (n.isEmpty) continue;
        mergedNames[e.key] = n;
        await PrayerWallLocalStore.rememberBlockedDisplayName(
          e.key,
          displayName: n,
          email: email,
        );
      }
      if (!mounted) return;
      setState(() {
        _blockedUserIds = merged;
        _blockedDisplayNames = mergedNames;
        _blockedListAccountEmail = emailKey;
      });
    } catch (e) {
      print('PrayerWall _restoreBlockedUserIdsFromApi error: $e');
    } finally {
      _blockedApiRestoreBusy = false;
    }
  }

  /// True if this device has marked the prayer as liked (see persisted map).
  bool _isLiked(String prayerId) =>
      _likeIdByPrayerId.containsKey(prayerId);

  Future<void> _refresh() async {
    // Queue drives main wall UI — refresh it in parallel with wall/likes.
    unawaited(_refreshQueue());
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final authorMap = await PrayerWallLocalStore.loadPrayerAuthorMap();
      final results = await Future.wait([
        PrayerWallService.fetchPrayers(),
        PrayerWallService.fetchLikeCountsByPrayer(),
        PrayerWallService.fetchCommentCountsByPrayer(),
      ]);
      if (!mounted) return;
      final prayers = results[0] as List<PrayerWallItem>;
      await PrayerWallLocalStore.markPrayersAsSeen(prayers.map((p) => p.id));
      await _mergeAuthorUserIdsFromPrayers(prayers);
      final mergedAuthorUserIdMap =
          await PrayerWallLocalStore.loadPrayerAuthorUserIdMap();
      if (!mounted) return;
      setState(() {
        _all = prayers;
        _likeCounts = Map<String, int>.from(results[1] as Map<String, int>);
        _commentCounts = Map<String, int>.from(results[2] as Map<String, int>);
        _prayerAuthorMap = authorMap;
        _prayerAuthorUserIdMap = mergedAuthorUserIdMap;
        _loading = false;
      });
      // Additive: after wall load, restore My Prayer ids for this login email.
      if (_isLoggedIn && (_userEmail ?? '').trim().isNotEmpty) {
        await _rebuildMyPrayerIdsForCurrentAccount();
      }
      unawaited(_restoreBlockedUserIdsFromApi(prayers: prayers));
      await _maybeShowExpiredStatusPrompt();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(e);
        _loading = false;
      });
    }
  }

  /// Additive: `GET /api/prayer-queue` + `/current` — does not change wall GET.
  Future<void> _refreshQueue() async {
    if (!mounted) return;
    setState(() {
      _queueLoading = true;
      _queueError = null;
    });
    try {
      final results = await Future.wait([
        PrayerWallService.fetchPrayerQueueCurrent(),
        PrayerWallService.fetchPrayerQueue(),
      ]);
      if (!mounted) return;
      var current = results[0] as PrayerQueueCurrentResult;
      var list = results[1] as PrayerQueueListResult;
      final hybrid = PrayerHybridRotation.apply(current, list);
      if (hybrid != null) {
        current = hybrid.current;
        list = hybrid.list;
      }
      setState(() {
        _queueCurrent = current;
        _queueList = list;
        _queueSlotEndsAt = current.slotEndsAt ?? list.slotEndsAt;
        _queueMsAtFetch = current.msRemaining > 0
            ? current.msRemaining
            : list.msRemaining;
        _queueCountdown
          ..reset()
          ..start();
        _queueLoading = false;
        _queueError = null;
      });
      _armQueueTickTimer();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _queueError = _friendlyError(e);
        _queueLoading = false;
      });
    }
  }

  void _armQueueTickTimer() {
    _queueTickTimer?.cancel();
    _queueTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      // iPad: setState here rebuilds Prayer Profile and dismisses the ⋮
      // popover / Current dropdown (anchor invalidation). Skip while there.
      if (_showingHistory) return;
      if (_queueMsRemaining <= 0) {
        _queueTickTimer?.cancel();
        unawaited(_refreshQueue());
        return;
      }
      setState(() {});
    });
  }

  int get _queueMsRemaining {
    final atFetch = _queueMsAtFetch;
    if (atFetch != null) {
      final left = atFetch - _queueCountdown.elapsedMilliseconds;
      return left < 0 ? 0 : left;
    }
    return _queueCurrent?.msRemaining ?? _queueList?.msRemaining ?? 0;
  }

  String _formatQueueCountdown(int ms) {
    final totalSec = (ms / 1000).floor().clamp(0, 999999);
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _formatStartsInLabel({
    required int position,
    required int currentPosition,
    required int slotSeconds,
    required int queueCount,
    required bool loops,
  }) {
    var steps = position - currentPosition;
    if (steps <= 0) {
      if (!loops || queueCount <= 0) return 'Soon';
      steps = queueCount - currentPosition + position;
    }
    final ms = _queueMsRemaining;
    final totalSec =
        ((steps - 1) * slotSeconds) + (ms / 1000).floor();
    if (totalSec <= 0) return 'Soon';
    var hours = totalSec ~/ 3600;
    var mins = ((totalSec % 3600) / 60).ceil();
    if (mins == 60) {
      hours += 1;
      mins = 0;
    }
    if (hours <= 0) {
      if (mins <= 1) return 'STARTS IN 1 MIN';
      return 'STARTS IN $mins MIN';
    }
    final hourLabel = hours == 1 ? '1 HR' : '$hours HRS';
    if (mins <= 0) return 'STARTS IN $hourLabel';
    final minLabel = mins == 1 ? '1 MIN' : '$mins MIN';
    return 'STARTS IN $hourLabel $minLabel';
  }

  /// Waiting slots after current, wrapping when `loops` (excludes next/hotspot).
  List<PrayerQueueSlotItem> get _queueWaitingOrdered {
    final list = _queueList;
    if (list == null) return const [];
    final curPos = _queueCurrent?.position ?? list.currentPosition;
    final nextId = (_queueCurrent?.nextPrayerId ?? '').trim();
    final shownNextId = (_queueComingUpNext?.id ?? '').trim();
    final shownHotspotId = (_queueHotspotPrayer?.id ?? '').trim();
    final filtered = list.items.where((slot) {
      if (slot.isCurrent) return false;
      if (_isItemBlocked(slot.prayer)) return false;
      if (_reportedPrayerIds.contains(slot.prayer.id)) return false;
      if (nextId.isNotEmpty && slot.prayer.id == nextId) return false;
      if (shownNextId.isNotEmpty && slot.prayer.id == shownNextId) return false;
      if (shownHotspotId.isNotEmpty && slot.prayer.id == shownHotspotId) {
        return false;
      }
      return true;
    }).toList();
    filtered.sort((a, b) => a.position.compareTo(b.position));
    final after = filtered.where((s) => s.position > curPos).toList();
    final before = filtered.where((s) => s.position < curPos).toList();
    return [...after, ...before];
  }

  PrayerWallItem? get _queueHotspotPrayer {
    final fromCurrent = _queueCurrent?.prayer;
    if (fromCurrent != null && !_isItemBlocked(fromCurrent)) {
      return fromCurrent;
    }
    final list = _queueList;
    if (list == null) return null;
    for (final slot in list.items) {
      if (slot.isCurrent && !_isItemBlocked(slot.prayer)) return slot.prayer;
    }
    // Current hotspot is blocked — show the next available prayer.
    return _nextUnblockedQueuePrayer();
  }

  PrayerWallItem? get _queueComingUpNext {
    final nextId = (_queueCurrent?.nextPrayerId ?? '').trim();
    final list = _queueList;
    if (list == null) return null;
    final skipHotspotId = (_queueHotspotPrayer?.id ?? '').trim();
    if (nextId.isNotEmpty && nextId != skipHotspotId) {
      for (final slot in list.items) {
        if (slot.prayer.id == nextId && !_isItemBlocked(slot.prayer)) {
          return slot.prayer;
        }
      }
    }
    return _nextUnblockedQueuePrayer(skipPrayerId: skipHotspotId);
  }

  /// Next unblocked queue prayer after the current slot (wraps when `loops`).
  PrayerWallItem? _nextUnblockedQueuePrayer({String? skipPrayerId}) {
    final list = _queueList;
    if (list == null) return null;
    final skip = (skipPrayerId ?? '').trim();
    final curPos = _queueCurrent?.position ?? list.currentPosition;
    final candidates = list.items.where((slot) {
      if (slot.isCurrent) return false;
      if (_isItemBlocked(slot.prayer)) return false;
      if (_reportedPrayerIds.contains(slot.prayer.id)) return false;
      if (skip.isNotEmpty && slot.prayer.id == skip) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    final after = candidates.where((s) => s.position > curPos);
    if (after.isNotEmpty) return after.first.prayer;
    if (list.loops && candidates.isNotEmpty) return candidates.first.prayer;
    return null;
  }

  /// UI-only: after exact `postedAt + durationDays`, ask for status.
  Future<void> _maybeShowExpiredStatusPrompt() async {
    if (!mounted || _statusPromptShowing) return;

    final metaMap = await PrayerWallLocalStore.loadPrayerDurationMeta();
    final submitted = await PrayerWallLocalStore.loadStatusSubmittedIds();
    if (!mounted) return;

    String? duePrayerId;
    DateTime? dueAt;
    for (final item in _all) {
      if (!_isMyPrayer(item)) continue;
      if (submitted.contains(item.id)) continue;
      final meta = metaMap[item.id];
      if (meta == null || !meta.isExpired) continue;
      if (dueAt == null || meta.expiresAt.isBefore(dueAt)) {
        dueAt = meta.expiresAt;
        duePrayerId = item.id;
      }
    }
    if (duePrayerId == null || !mounted) return;

    _statusPromptShowing = true;
    try {
      final status = await PrayerWallStatusDialog.show(context);
      if (!mounted) return;
      if (status == null) return;
      await PrayerWallLocalStore.markStatusSubmitted(duePrayerId);
      if (!mounted) return;
      Constants.showToast(
        'Thank you for sharing. Keep trusting and praying🙏',
        2200,
      );
    } finally {
      _statusPromptShowing = false;
    }
  }
  List<PrayerWallItem> get _visible {
    final List<PrayerWallItem> source;
    if (_showingHistory && !_showingBlocked && _myPrayerSort == 'Expired') {
      source = _expiredHistoryItems;
    } else if (_showingHistory) {
      source = _historyItems.where((p) => !p.isDurationExpired).toList();
    } else {
      source = _all;
    }
    // UI-only: prayers this user/device reported stay hidden for them only.
    // Does not change report API, ownership, or what other users see.
    final notReported = source.where((p) => !_reportedPrayerIds.contains(p.id));
    // UI-only: hide prayers this user blocked (prayer `_id` or their user id).
    final notBlocked =
        notReported.where((p) => !_isItemBlocked(p));
    final base = _filter == 'All'
        ? List<PrayerWallItem>.from(notBlocked)
        : notBlocked.where((p) => p.category == _filter).toList();

    int createdMs(PrayerWallItem p) =>
        p.createdAt?.millisecondsSinceEpoch ?? 0;

    if (_sort == 'Most prayed') {
      base.sort((a, b) {
        final la = _likeCounts[a.id] ?? 0;
        final lb = _likeCounts[b.id] ?? 0;
        if (lb != la) return lb.compareTo(la);
        return createdMs(b).compareTo(createdMs(a));
      });
    } else {
      base.sort((a, b) => createdMs(b).compareTo(createdMs(a)));
    }
    return base;
  }

  /// Owner only: same login email on the prayer, else this session's posted ids.
  bool _isMyPrayer(PrayerWallItem item) {
    final myEmail = (_userEmail ?? '').trim().toLowerCase();
    final prayerEmail = (item.email ?? '').trim().toLowerCase();
    if (myEmail.isNotEmpty && prayerEmail.isNotEmpty) {
      return myEmail == prayerEmail;
    }
    final resolveId = (_resolveUserId ?? '').trim();
    if (resolveId.isNotEmpty) {
      final prayerIdentity = (item.identityUserId ?? '').trim();
      if (prayerIdentity.isNotEmpty && prayerIdentity == resolveId) {
        if (myEmail.isNotEmpty && prayerEmail.isNotEmpty) {
          return prayerEmail == myEmail;
        }
        if (myEmail.isNotEmpty && prayerEmail.isEmpty) {
          return _myPrayerIds.contains(item.id);
        }
        return prayerEmail.isEmpty || _myPrayerIds.contains(item.id);
      }
      final authorUid = (_prayerAuthorUserIdMap[item.id] ?? '').trim();
      if (authorUid.isNotEmpty && authorUid == resolveId) {
        if (myEmail.isNotEmpty && prayerEmail.isNotEmpty) {
          return prayerEmail == myEmail;
        }
        if (myEmail.isNotEmpty && prayerEmail.isEmpty) {
          return _myPrayerIds.contains(item.id);
        }
        return prayerEmail.isEmpty || _myPrayerIds.contains(item.id);
      }
    }
    if (_myPrayerIds.contains(item.id)) return true;
    if (_prayerAuthorMap.containsKey(item.id)) return true;
    return false;
  }

  Future<void> _refreshCommentCountsOnly() async {
    try {
      final c = await PrayerWallService.fetchCommentCountsByPrayer();
      if (!mounted) return;
      setState(() => _commentCounts = c);
    } catch (_) {}
  }

  /// UI-only: blocks parallel embedded-login routes from Like/Comment/Post taps.
  static bool _embeddedLoginGateBusy = false;

  /// UI gate only: show Login Required, then open LoginScreen. No API changes.
  /// Uses Navigator.push (not Get.to) so Block/Like/Comment/Post/My Prayers
  /// login shares one stack with Prayer Wall — Login always pops cleanly.
  Future<bool> _ensureLoggedIn({
    required String message,
    VoidCallback? replaceOnSuccess,
  }) async {
    if (_isLoggedIn) return true;
    if (_embeddedLoginGateBusy) return false;

    final goLogin = await PrayerWallLoginRequiredDialog.show(
      context,
      message: message,
    );
    if (goLogin != true || !mounted) return false;

    _embeddedLoginGateBusy = true;
    // UI-only: Wall under Login must not rebuild on Sign Up field focus.
    _frozenMediaQueryDuringAuth = MediaQuery.of(context).copyWith(
      viewInsets: EdgeInsets.zero,
    );
    _suspendFocusFabListener = true;
    if (mounted) setState(() {});
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      final result = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          settings: const RouteSettings(
            name: PrayerWallEmbeddedAuthHost.routeName,
          ),
          builder: (_) => PrayerWallEmbeddedAuthHost(
            replaceOnSuccess: replaceOnSuccess,
          ),
        ),
      );
      if (!mounted) return false;
      ReferralCodeBottomSheet.resetPresentationLock();
      FocusManager.instance.primaryFocus?.unfocus();
      await _loadAuthAndLocalName();
      return _isLoggedIn || result == true;
    } finally {
      _suspendFocusFabListener = false;
      _frozenMediaQueryDuringAuth = null;
      _embeddedLoginGateBusy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _toggleLike(PrayerWallItem item) async {
    final allowed = await _ensureLoggedIn(
      message:
          'Please log in to support this prayer request and leave a comment.',
    );
    if (!allowed || !mounted) return;

    final pid = item.id;
    if (_likeToggleBusy.contains(pid)) return;
    setState(() => _likeToggleBusy.add(pid));

    try {
      if (_isLiked(pid)) {
        final likeId = _likeIdByPrayerId[pid];
        await PrayerWallService.deleteLike(
          likeId: (likeId != null && likeId.isNotEmpty) ? likeId : null,
          prayerId: pid,
        );
        _likeIdByPrayerId.remove(pid);
        await PrayerWallLocalStore.saveLikeMap(_likeIdByPrayerId);
        if (!mounted) return;
        setState(() {
          final n = (_likeCounts[pid] ?? 1) - 1;
          _likeCounts[pid] = n < 0 ? 0 : n;
        });
      } else {
        // Seed before earn so unlock can show on this screen.
        await MilestoneCelebrationCoordinator.seedBaselineIfNeeded();
        final newId = await PrayerWallService.postLike(pid);
        if (newId != null && newId.isNotEmpty) {
          _likeIdByPrayerId[pid] = newId;
        } else {
          _likeIdByPrayerId[pid] = '';
        }
        await PrayerWallLocalStore.saveLikeMap(_likeIdByPrayerId);
        if (!mounted) return;
        setState(() {
          _likeCounts[pid] = (_likeCounts[pid] ?? 0) + 1;
        });
        // Show unlock on this screen when a Prayer milestone is newly earned.
        await MilestoneCelebrationCoordinator.checkAndShow(context);
      }
    } catch (e) {
      if (!mounted) return;
      _showAppleToast(_looksOffline(e)
          ? 'No internet connection. Please try again.'
          : 'Like update failed. Please try again.');
    } finally {
      if (mounted) {
        setState(() => _likeToggleBusy.remove(pid));
      }
    }
  }

  /// Comments: anyone may open/view. Posting still requires login via [_ensureCanPostComment].
  Future<bool> _ensureCanComment() => Future<bool>.value(true);

  /// UI gate only: login required before posting a comment.
  Future<bool> _ensureCanPostComment() {
    return _ensureLoggedIn(
      message:
          'Please log in to support this prayer request and leave a comment.',
    );
  }

  Future<void> _openReport(PrayerWallItem item) async {
    final reason = await PrayerWallReportDialog.show(context);
    if (reason == null || reason.trim().isEmpty || !mounted) return;

    try {
      final rawReporterId = ((_userId ?? '').trim().isNotEmpty)
          ? _userId!.trim()
          : await PrayerWallLocalStore.getOrCreateReporterId();
      final reporterId =
          PrayerWallLocalStore.normalizeReporterId(rawReporterId);
      print(
        'PrayerWall _openReport data => '
        'prayerId=${item.id}, reporter_id=$reporterId '
        '(len=${reporterId.length}/128), '
        'report_reason=${reason.trim()}',
      );
      await PrayerWallService.reportPrayer(
        prayerId: item.id,
        reporterId: reporterId,
        reportReason: reason.trim(),
      );
      if (!mounted) return;
      await PrayerWallLocalStore.markPrayerReported(item.id);
      if (!mounted) return;
      setState(() => _reportedPrayerIds.add(item.id));
      Constants.showToast('Report submitted successfully', 2000);
    } catch (e) {
      print('PrayerWall _openReport error: $e');
      if (!mounted) return;
      _showAppleToast(_looksOffline(e)
          ? 'No internet connection. Please try again.'
          : 'Could not submit report. Please try again.');
    }
  }

  /// Prayer `_id` from GET /api/prayers, e.g. `6a8fbde1beff837effb65eed`.
  static final RegExp _mongoObjectId = RegExp(r'^[a-fA-F0-9]{24}$');

  String? _mongoPrayerId(String? raw) {
    final id = (raw ?? '').trim();
    if (!_mongoObjectId.hasMatch(id)) return null;
    return id;
  }

  String? _blockPrayerId(PrayerWallItem item) => _mongoPrayerId(item.id);

  /// Block target = poster's resolve user id only (two-way excludeBlocked).
  /// Never send prayer `_id` as blocked_user_id.
  String? _blockTargetId(PrayerWallItem item) {
    return _mongoPrayerId(item.identityUserId) ??
        _mongoPrayerId(item.authorUserId) ??
        _mongoPrayerId(_prayerAuthorUserIdMap[item.id]);
  }

  bool _itemMatchesBlockedId(PrayerWallItem p, String id) {
    if (id.isEmpty) return false;
    if (p.id == id) return true;
    if ((p.identityUserId ?? '').trim() == id) return true;
    if ((p.authorUserId ?? '').trim() == id) return true;
    if ((_prayerAuthorUserIdMap[p.id] ?? '').trim() == id) return true;
    return false;
  }

  bool _isItemBlocked(PrayerWallItem p) {
    for (final id in _blockedUserIds) {
      if (_itemMatchesBlockedId(p, id)) return true;
    }
    return false;
  }

  /// Resolve `user_id` from POST /api/users/resolve (used as block API `user_id`).
  /// Additive retries when cache is empty (iPad/iPhone after login) — same resolve
  /// API / JSON body; does not change block/unblock request shape.
  Future<String?> _resolveUserIdForBlock() async {
    Future<String?> readOnce() async {
      final id = await PrayerWallService.ensureIdentityUserId();
      final trimmed = (id ?? '').trim();
      if (trimmed.isNotEmpty) return trimmed;
      // Additive: Unblock can run before disk cache is ready; reuse session id.
      final fallback = (_resolveUserId ?? '').trim();
      return fallback.isEmpty ? null : fallback;
    }

    Future<String?> forceResolveOnce() async {
      try {
        final email = (await _cacheNotifier.readCache(key: 'user') ?? '')
            .toString()
            .trim();
        final name = (await _cacheNotifier.readCache(key: 'name') ?? '')
            .toString()
            .trim();
        if (email.isEmpty) return null;
        final again = await PrayerWallService.resolveIdentityUser(
          email: email,
          userName: name.isEmpty ? null : name,
        );
        final t = (again ?? '').trim();
        return t.isEmpty ? null : t;
      } catch (e) {
        print('PrayerWall _resolveUserIdForBlock forceResolve error: $e');
        return null;
      }
    }

    var uid = await readOnce();
    if (uid != null && uid.isNotEmpty) {
      if (mounted && (_resolveUserId ?? '').trim() != uid) {
        setState(() => _resolveUserId = uid);
      }
      return uid;
    }

    // Retries: slower devices (esp. iPad) often miss resolve right after login.
    for (final delayMs in <int>[450, 900]) {
      await Future<void>.delayed(Duration(milliseconds: delayMs));
      if (!mounted) return null;
      final forced = await forceResolveOnce();
      if (forced != null && forced.isNotEmpty) {
        if (mounted) setState(() => _resolveUserId = forced);
        return forced;
      }
      uid = await readOnce();
      if (uid != null && uid.isNotEmpty) {
        if (mounted) setState(() => _resolveUserId = uid);
        return uid;
      }
    }

    return null;
  }

  List<PrayerWallItem> get _blockedItemsOnWall =>
      _all.where(_isItemBlocked).toList();

  List<String> get _blockedIdsNotOnWall {
    return _blockedUserIds.where((id) {
      for (final p in _all) {
        if (_itemMatchesBlockedId(p, id)) return false;
      }
      return true;
    }).toList();
  }

  /// UI-only: one wall card per blocked person (not one per prayer).
  /// Hide/block APIs still use [_blockedUserIds] unchanged.
  List<PrayerWallItem> get _blockedPeopleOnWall {
    final unique = <PrayerWallItem>[];
    final consumed = <String>{};
    for (final item in _blockedItemsOnWall) {
      final seed = (_blockTargetId(item) ?? item.id).trim();
      if (seed.isEmpty) continue;
      if (consumed.contains(item.id) || consumed.contains(seed)) continue;
      if (consumed.any((id) => _itemMatchesBlockedId(item, id))) continue;
      unique.add(item);
      consumed.addAll(_relatedLocalBlockedIds(seed));
      consumed.add(item.id);
    }
    return unique;
  }

  /// UI-only: leftover blocked ids that are not already in a person row.
  List<String> get _blockedPeopleIdsNotOnWall {
    final consumed = <String>{};
    for (final item in _blockedPeopleOnWall) {
      final seed = (_blockTargetId(item) ?? item.id).trim();
      consumed.addAll(_relatedLocalBlockedIds(seed));
      consumed.add(item.id);
    }
    final leftover = <String>[];
    for (final id in _blockedIdsNotOnWall) {
      if (consumed.contains(id)) continue;
      final related = _relatedLocalBlockedIds(id);
      if (related.any(consumed.contains)) continue;
      leftover.add(id);
      consumed.addAll(related);
      consumed.add(id);
    }
    return leftover;
  }

  /// UI-only: count of Blocked list rows (not raw stored ids).
  /// Hide/block APIs still use [_blockedUserIds] unchanged.
  int get _blockedListDisplayCount =>
      _blockedPeopleOnWall.length + _blockedPeopleIdsNotOnWall.length;

  Future<void> _openBlockedList() async {
    // Blocked list lives inside My Prayer — open that section first.
    if (!_showingHistory) {
      final allowed = await _ensureLoggedIn(
        message: 'Please log in to view blocked users.',
      );
      if (!allowed || !mounted) return;
      setState(() {
        _showingHistory = true;
        _showingBlocked = true;
        _myPrayerSort = 'Current';
        _historyError = null;
      });
      unawaited(_reloadMyPrayerHistory());
      unawaited(_backfillBlockedDisplayNamesFromWall());
      return;
    }
    // Open only — never toggle Blocked closed; only Back closes it.
    if (_showingBlocked) return;
    setState(() => _showingBlocked = true);
    unawaited(_backfillBlockedDisplayNamesFromWall());
  }

  Future<void> _onPrayerProfileMoreTap(BuildContext buttonContext) async {
    if (_profileMenuBusy || _showingBlocked) return;
    _profileMenuBusy = true;
    try {
      // iPad: same pattern as Prayer Detail ⋯ / Chat — delay so the opening
      // tap-up does not land on the menu barrier and dismiss it immediately.
      final tablet = isTabletLayout(context);
      if (tablet) {
        showTapShield(context, duration: const Duration(milliseconds: 280));
        await Future<void>.delayed(const Duration(milliseconds: 280));
        if (!mounted || _showingBlocked) return;
      }
      await _showPrayerProfileOverflowMenu(buttonContext);
    } finally {
      _profileMenuBusy = false;
    }
  }

  /// UI-only: ⋮ on Prayer Profile → small menu → Block List.
  Future<void> _showPrayerProfileOverflowMenu(BuildContext buttonContext) async {
    final renderObject = buttonContext.findRenderObject();
    if (renderObject is! RenderBox) {
      await _openBlockedPeopleFromMenu();
      return;
    }
    // Additive: iPad showMenu on the page navigator can pop Prayer Wall
    // with the menu. Host the menu on the root overlay so Blocked stays open.
    final overlayState = Navigator.of(context, rootNavigator: true).overlay;
    final overlayBox = overlayState?.context.findRenderObject();
    if (overlayBox is! RenderBox) {
      await _openBlockedPeopleFromMenu();
      return;
    }
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        renderObject.localToGlobal(Offset.zero, ancestor: overlayBox),
        renderObject.localToGlobal(
          renderObject.size.bottomRight(Offset.zero),
          ancestor: overlayBox,
        ),
      ),
      Offset.zero & overlayBox.size,
    );
    final count = _blockedListDisplayCount;
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final isDark = themeProvider.themeMode == ThemeMode.dark;
    const cream = Color(0xFFFFF9F3);
    const ink = Color(0xFF3D2914);
    const brown = Color(0xFF5C4033);

    final selected = await showMenu<String>(
      context: context,
      useRootNavigator: true,
      position: position,
      color: isDark ? const Color(0xFF2C2118) : cream,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDark
              ? const Color(0xFF5A4638)
              : brown.withValues(alpha: 0.2),
        ),
      ),
      items: [
        PopupMenuItem<String>(
          value: 'blocked',
          // iPad: a repeat tap on the dimmed area right after the menu opens
          // would close it before "Block List" can be tapped.
          child: DelayedBarrierDismiss(
            enabled: isTabletLayout(context),
            child: Row(
              children: [
                Icon(
                  Icons.block_outlined,
                  size: 20,
                  color: isDark ? Colors.white : brown,
                ),
                const SizedBox(width: 10),
                Text(
                  count == 0 ? 'Block List' : 'Block List ($count)',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    if (!mounted || selected != 'blocked') return;
    // iPad: while the menu fades out, repeat taps fall through to the page
    // underneath (switching to Blocked). Swallow them briefly.
    if (isTabletLayout(context)) showTapShield(context);
    await _openBlockedPeopleFromMenu();
  }

  /// UI-only: always open blocked people (does not toggle closed).
  Future<void> _openBlockedPeopleFromMenu() async {
    if (!_showingHistory) {
      await _openBlockedList();
      return;
    }
    if (_showingBlocked) return;
    setState(() => _showingBlocked = true);
    unawaited(_backfillBlockedDisplayNamesFromWall());
  }

  void _selectMyPrayerTab({required bool blocked}) {
    if (!_showingHistory) return;
    setState(() {
      _showingBlocked = blocked;
      if (!blocked) _myPrayerSort = 'Current';
    });
    // Additive UI: fill missing Blocked-list names from wall cards (no API change).
    if (blocked) {
      // Warm resolve so Unblock on iPad works without app restart.
      unawaited(_resolveUserIdForBlock());
      unawaited(_backfillBlockedDisplayNamesFromWall());
    }
  }

  bool _isUsableBlockedName(String value) {
    final n = value.trim();
    if (n.isEmpty) return false;
    final lower = n.toLowerCase();
    return lower != 'blocked prayer' && lower != 'blocked user';
  }

  /// Cached name for a leftover blocked id (person id or prayer id).
  String _blockedListNameForId(String id) {
    String? pick(String? raw) {
      final n = (raw ?? '').trim();
      return _isUsableBlockedName(n) ? n : null;
    }

    final direct = pick(_blockedDisplayNames[id]);
    if (direct != null) return direct;
    for (final rid in _relatedLocalBlockedIds(id)) {
      final named = pick(_blockedDisplayNames[rid]) ??
          pick(_prayerAuthorMap[rid]);
      if (named != null) return named;
    }
    return pick(_prayerAuthorMap[id]) ?? '';
  }

  /// Additive: when a blocked person still has a wall card, copy that name onto
  /// matching blocked ids that have no cached label yet.
  Future<void> _backfillBlockedDisplayNamesFromWall() async {
    if (_blockedUserIds.isEmpty) return;
    final next = Map<String, String>.from(_blockedDisplayNames);
    var changed = false;

    Future<void> applyName(String id, String name) async {
      if ((next[id] ?? '').trim().isNotEmpty) return;
      if (!_isUsableBlockedName(name)) return;
      next[id] = name.trim();
      await PrayerWallLocalStore.rememberBlockedDisplayName(
        id,
        displayName: name.trim(),
        email: _userEmail,
      );
      changed = true;
    }

    for (final item in [..._all, ..._historyItems]) {
      if (!_isItemBlocked(item)) continue;
      final name = _cardDisplayName(item).trim();
      if (!_isUsableBlockedName(name)) continue;
      for (final id in _blockedUserIds) {
        if (!_itemMatchesBlockedId(item, id)) continue;
        await applyName(id, name);
      }
    }

    // Wall GET hides blocked people, so leftover ids have no card. Look up
    // the prayer/user with existing GETs (not block POST/DELETE).
    for (final id in List<String>.from(_blockedPeopleIdsNotOnWall)) {
      if ((next[id] ?? '').trim().isNotEmpty) continue;
      PrayerWallItem? found;
      try {
        found = await PrayerWallService.fetchPrayerByPrayerId(id);
      } catch (_) {}
      if (found == null) {
        try {
          final posted =
              await PrayerWallService.fetchPrayersPostedByIdentity(id);
          if (posted.isNotEmpty) found = posted.first;
        } catch (_) {}
      }
      if (found == null) continue;
      final name = _cardDisplayName(found).trim();
      if (!_isUsableBlockedName(name)) continue;
      await applyName(id, name);
      for (final rid in _relatedLocalBlockedIds(id)) {
        await applyName(rid, name);
      }
    }

    if (changed && mounted) {
      setState(() => _blockedDisplayNames = next);
    }
  }

  String _avatarInitialsForName(String value) {
    final raw = value.trim().replaceAll(RegExp(r'\s+'), '');
    if (raw.isEmpty) return '?';
    if (raw.length == 1) return raw[0].toUpperCase();
    return '${raw[0].toUpperCase()}${raw[1].toUpperCase()}';
  }

  PrayerWallItem? _prayerItemById(String id) {
    for (final p in _all) {
      if (p.id == id) return p;
    }
    for (final p in _historyItems) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<bool> _confirmBlockAction({
    required bool unblock,
    String? displayName,
    String? profileImageUrl,
  }) async {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final isDark = themeProvider.themeMode == ThemeMode.dark;
    const cream = Color(0xFFFFF9F3);
    const ink = Color(0xFF4B3423);
    const muted = Color(0xFF6B4E3D);
    const brown = Color(0xFF5C4033);
    final bg = isDark ? CommanColor.darkPrimaryColor : cream;
    final titleColor = isDark ? Colors.white : ink;
    final bodyColor = isDark ? Colors.white70 : muted;
    final accent = isDark ? const Color(0xFFE8C9A0) : brown;

    final name = (displayName ?? '').trim();
    final who = name.isNotEmpty ? name : 'this user';
    final photoUrl = (profileImageUrl ?? '').trim();
    final hasPhoto = photoUrl.isNotEmpty;
    final initials = _avatarInitialsForName(
      name.isNotEmpty ? name : 'Community member',
    );

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (ctx) {
        final dialogWidth = MediaQuery.sizeOf(ctx).width * 0.88;
        return Dialog(
        backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: SizedBox(
            width: dialogWidth,
            child: Material(
              color: bg,
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundColor: isDark
                          ? const Color(0xFF4A382C)
                          : brown.withValues(alpha: 0.15),
                      backgroundImage:
                          hasPhoto ? NetworkImage(photoUrl) : null,
                      onBackgroundImageError: hasPhoto ? (_, __) {} : null,
                      child: hasPhoto
                          ? null
                          : Text(
                              initials,
                              style: TextStyle(
                                color: isDark ? Colors.white : brown,
                                fontWeight: FontWeight.w700,
                                fontSize: 30,
                              ),
                            ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      unblock ? 'Unblock $who?' : 'Block $who?',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Georgia',
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (unblock)
                      Text(
                        'Their prayers will show on your wall again.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          fontWeight: FontWeight.w500,
                          color: bodyColor,
                        ),
                      )
                    else ...[
                      Text(
                        'You will no longer see prayers or activity from this user.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          fontWeight: FontWeight.w500,
                          color: bodyColor,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Their prayers will be removed from your Prayer Wall.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          fontWeight: FontWeight.w500,
                          color: bodyColor,
                        ),
                      ),
                    ],
                    const SizedBox(height: 26),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: accent,
                                backgroundColor: isDark
                                    ? Colors.transparent
                                    : cream,
                                side: BorderSide(
                                  color: brown.withValues(alpha: 0.55),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Cancel',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: () => Navigator.of(ctx).pop(true),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: brown,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                unblock ? 'Unblock' : 'Block',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ),
      ),
    );
      },
    );
    return ok == true;
  }

  Future<void> _unblockByPrayerId(String prayerId) async {
    final blockedId = _mongoPrayerId(prayerId);
    if (blockedId == null) return;
    final uid = await _resolveUserIdForBlock();
    if (uid == null) {
      _showAppleToast('Cannot unblock this user right now.');
      return;
    }
    final blockedItem = _prayerItemById(prayerId);
    final confirmed = await _confirmBlockAction(
      unblock: true,
      displayName:
          blockedItem != null ? _cardDisplayName(blockedItem) : null,
      profileImageUrl: blockedItem?.profileImage,
    );
    if (!confirmed || !mounted) return;
    try {
      // Same DELETE API. Try seed id first, then related local ids (iPad often
      // has prayer id in the list while server row used person id at Block).
      final relatedIds = _relatedLocalBlockedIds(blockedId);
      final candidates = <String>[
        blockedId,
        ...relatedIds.where((id) => id != blockedId),
      ];
      Object? lastError;
      var apiOk = false;
      for (final id in candidates) {
        try {
          await PrayerWallService.unblockUser(
            userId: uid,
            blockedUserId: id,
          );
          apiOk = true;
          for (final other in candidates) {
            if (other == id) continue;
            try {
              await PrayerWallService.unblockUser(
                userId: uid,
                blockedUserId: other,
              );
            } catch (_) {}
          }
          break;
        } catch (e) {
          lastError = e;
          if (_looksOffline(e)) rethrow;
        }
      }
      if (!apiOk) {
        throw lastError ?? Exception('Unblock user failed');
      }
      for (final id in relatedIds) {
        await PrayerWallLocalStore.unmarkBlockedUser(
          id,
          email: _userEmail,
        );
      }
      if (!mounted) return;
      setState(() {
        _blockedUserIds.removeAll(relatedIds);
        for (final id in relatedIds) {
          _blockedDisplayNames.remove(id);
        }
      });
      Constants.showToast('User unblocked', 2000);
    } catch (e) {
      print('PrayerWall _unblockByPrayerId error: $e');
      if (!mounted) return;
      _showAppleToast(_looksOffline(e)
          ? 'No internet connection. Please try again.'
          : 'Could not update block. Please try again.');
    }
  }

  /// Local ids stored for one blocked person (person id + prayer ids + namesakes).
  /// Used so Blocked-list Unblock clears the whole row, not one leftover id.
  Set<String> _relatedLocalBlockedIds(String seedId) {
    final seed = seedId.trim();
    if (seed.isEmpty) return {};
    final related = <String>{seed};

    var changed = true;
    while (changed) {
      changed = false;
      for (final p in _all) {
        final touches = related.any((id) => _itemMatchesBlockedId(p, id));
        if (!touches) continue;
        for (final raw in <String?>[
          p.id,
          p.identityUserId,
          p.authorUserId,
          _prayerAuthorUserIdMap[p.id],
        ]) {
          final c = (raw ?? '').trim();
          if (c.isNotEmpty && related.add(c)) changed = true;
        }
        for (final id in _blockedUserIds) {
          if (_itemMatchesBlockedId(p, id) && related.add(id)) changed = true;
        }
      }
    }

    // Leftover list rows: sibling ids often share the cached display name.
    final names = <String>{};
    for (final id in related) {
      final n = (_blockedDisplayNames[id] ?? '').trim().toLowerCase();
      if (n.isNotEmpty) names.add(n);
    }
    if (names.isNotEmpty) {
      for (final id in _blockedUserIds) {
        final n = (_blockedDisplayNames[id] ?? '').trim().toLowerCase();
        if (names.contains(n)) related.add(id);
      }
    }
    return related;
  }

  Future<bool> _openBlockUser(PrayerWallItem item) async {
    print('unique prayer id: ${item.id}');

    final prayerId = _blockPrayerId(item);
    final blockedId = _blockTargetId(item);
    if (blockedId == null) {
      _showAppleToast('Cannot block this user right now.');
      return false;
    }

    final allowed = await _ensureLoggedIn(
      message: 'Please log in to block users.',
    );
    if (!allowed || !mounted) return false;

    final uid = await _resolveUserIdForBlock();
    if (uid == null) {
      _showAppleToast('Cannot block this user right now.');
      return false;
    }

    print('block user_id (resolve user_id): $uid');
    print('block blocked_user_id: $blockedId');

    final already = _isItemBlocked(item);
    final confirmed = await _confirmBlockAction(
      unblock: already,
      displayName: _cardDisplayName(item),
      profileImageUrl: item.profileImage,
    );
    if (!confirmed || !mounted) return false;

    try {
      if (already) {
        // Same DELETE API; try person id then related ids (iPad id mismatch).
        final relatedIds = <String>{blockedId};
        if (prayerId != null) relatedIds.add(prayerId);
        for (final p in _all) {
          if (!_itemMatchesBlockedId(p, blockedId)) continue;
          relatedIds.add(p.id);
          final iid = (p.identityUserId ?? '').trim();
          if (iid.isNotEmpty) relatedIds.add(iid);
          final aid = (p.authorUserId ?? '').trim();
          if (aid.isNotEmpty) relatedIds.add(aid);
        }
        final candidates = <String>[
          blockedId,
          ...relatedIds.where((id) => id != blockedId),
        ];
        Object? lastError;
        var apiOk = false;
        for (final id in candidates) {
          try {
            await PrayerWallService.unblockUser(
              userId: uid,
              blockedUserId: id,
            );
            apiOk = true;
            for (final other in candidates) {
              if (other == id) continue;
              try {
                await PrayerWallService.unblockUser(
                  userId: uid,
                  blockedUserId: other,
                );
              } catch (_) {}
            }
            break;
          } catch (e) {
            lastError = e;
            if (_looksOffline(e)) rethrow;
          }
        }
        if (!apiOk) {
          throw lastError ?? Exception('Unblock user failed');
        }
        for (final id in relatedIds) {
          await PrayerWallLocalStore.unmarkBlockedUser(
            id,
            email: _userEmail,
          );
        }
        if (!mounted) return false;
        setState(() {
          _blockedUserIds.removeAll(relatedIds);
          for (final id in relatedIds) {
            _blockedDisplayNames.remove(id);
          }
        });
        Constants.showToast('User unblocked', 2000);
        return true;
      } else {
        await PrayerWallService.blockUser(
          userId: uid,
          blockedUserId: blockedId,
          blockedUserName: _cardDisplayName(item),
        );
        // Additive: store person id + all their wall prayer ids so every
        // post from them hides (not only the tapped card).
        final relatedIds = <String>{blockedId};
        if (prayerId != null) relatedIds.add(prayerId);
        for (final p in _all) {
          if (!_itemMatchesBlockedId(p, blockedId)) continue;
          relatedIds.add(p.id);
          final iid = (p.identityUserId ?? '').trim();
          if (iid.isNotEmpty) relatedIds.add(iid);
          final aid = (p.authorUserId ?? '').trim();
          if (aid.isNotEmpty) relatedIds.add(aid);
        }
        final displayName = _cardDisplayName(item);
        for (final id in relatedIds) {
          await PrayerWallLocalStore.markBlockedUser(
            id,
            email: _userEmail,
          );
          // Additive UI: cache name for Blocked list (APIs unchanged).
          await PrayerWallLocalStore.rememberBlockedDisplayName(
            id,
            displayName: displayName,
            email: _userEmail,
          );
        }
        if (!mounted) return false;
        setState(() {
          _blockedUserIds.addAll(relatedIds);
          for (final id in relatedIds) {
            if (displayName.trim().isNotEmpty) {
              _blockedDisplayNames[id] = displayName.trim();
            }
          }
        });
        Constants.showToast('User blocked', 2000);
        return true;
      }
    } catch (e) {
      print('PrayerWall _openBlockUser error: $e');
      if (!mounted) return false;
      _showAppleToast(_looksOffline(e)
          ? 'No internet connection. Please try again.'
          : 'Could not update block. Please try again.');
      return false;
    }
  }

  /// Owner only: same confirm + server delete as the old wall card.
  Future<bool> _confirmAndDeleteOwnPrayer(PrayerWallItem item) async {
    if (!_isMyPrayer(item)) return false;
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final isDark = themeProvider.themeMode == ThemeMode.dark;
    const cream = Color(0xFFFFF9F3);
    const ink = Color(0xFF4B3423);
    const muted = Color(0xFF6B4E3D);
    const deleteRed = Color(0xFFC62828);
    final bg = isDark ? CommanColor.darkPrimaryColor : cream;
    final titleColor = isDark ? Colors.white : ink;
    final bodyColor = isDark ? Colors.white70 : muted;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Delete Prayer?',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Georgia',
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Are you sure you want to delete this prayer request? This action cannot be undone.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                          color: bodyColor,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: titleColor,
                                  side: BorderSide(
                                    color: titleColor.withValues(
                                      alpha: isDark ? 0.55 : 0.75,
                                    ),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'Cancel',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: ElevatedButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: deleteRed,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'Delete',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(ctx, false),
                    icon: Icon(
                      Icons.close,
                      color: bodyColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (ok != true) return false;
    try {
      await PrayerWallService.deletePrayer(item.id);
      await PrayerWallLocalStore.removePrayerAuthor(prayerId: item.id);
      await PrayerWallLocalStore.removePrayerDurationMeta(prayerId: item.id);
      await PrayerWallLocalStore.removeMyPrayerId(item.id);
      if (!mounted) return false;
      await _hydratePrayerAuthorsFromDisk();
      await _hydrateMyPrayerIdsFromDisk();
      await _refresh();
      if (!mounted) return false;
      Constants.showToast('Post deleted.');
      return true;
    } catch (e) {
      if (!mounted) return false;
      _showAppleToast(_looksOffline(e)
          ? 'No internet connection. Please try again.'
          : 'Could not delete. Please try again.');
      return false;
    }
  }

  bool _isPrayerInputTooShort(String text) {
    final trimmed = text.trim();
    if (trimmed.length < 50) return true;
    final words =
        trimmed.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;
    return words < 3;
  }

  Future<void> _openPrayerActions(PrayerWallItem item) async {
    final isMine = _isMyPrayer(item);
    if (!isMine) return;

    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final isDark = themeProvider.themeMode == ThemeMode.dark;
    final brown = const Color(0xFF5C4033);

    final titleCtrl = TextEditingController(text: item.title);
    final descCtrl = TextEditingController(
      text: PrayerDualDescription.isDual(item.description)
          ? (PrayerDualDescription.aiPrayer(item.description) ??
                  PrayerDualDescription.myWords(item.description) ??
                  '')
              .trim()
          : item.description
              .replaceAll(PrayerDualDescription.myWordsMarker, '')
              .replaceAll(PrayerDualDescription.aiMarker, '')
              .trim(),
    );
    final scrollCtrl = ScrollController();

    void scrollFieldIntoView() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!scrollCtrl.hasClients) return;
        scrollCtrl.animateTo(
          scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      });
    }

    String? action;
    try {
      action = await showDialog<String>(
        context: context,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (ctx) {
          final media = MediaQuery.of(ctx);
          final bottomInset = media.viewInsets.bottom;
          final topInset = media.padding.top;
          final maxSheetHeight =
              media.size.height - topInset - bottomInset - 24;
          const parchment = Color(0xFFF5EFE4);
          const ink = Color(0xFF4B3423);
          const muted = Color(0xFF6B4E3D);
          const fieldCream = Color(0xFFFFFFFF);
          const deleteBorder = Color(0xFFB85C4A);
          final sheetBg = isDark ? CommanColor.darkPrimaryColor : parchment;
          final titleColor = isDark ? Colors.white : ink;
          final labelColor = isDark ? Colors.white70 : brown;
          final fieldBg = isDark
              ? Colors.white.withValues(alpha: 0.06)
              : fieldCream;
          final fieldBorder = isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFE2D5C4);

          Widget quillIcon({double size = 42}) {
            return SizedBox(
              width: size,
              height: size,
              child: Image.asset(
                'assets/edit_post_quill_icon.png',
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Icon(
                  Icons.edit_outlined,
                  size: size * 0.55,
                  color: isDark ? Colors.white70 : brown,
                ),
              ),
            );
          }

          Widget crossDivider() {
            final line = Color(0xFFD4C4B0).withValues(alpha: isDark ? 0.35 : 1);
            return Row(
              children: [
                Expanded(child: Divider(color: line, thickness: 1, height: 1)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    Icons.add,
                    size: 14,
                    color: isDark ? Colors.white54 : const Color(0xFF8B7355),
                  ),
                ),
                Expanded(child: Divider(color: line, thickness: 1, height: 1)),
              ],
            );
          }

          return AnimatedPadding(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: topInset + 12,
              bottom: bottomInset + 12,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: Material(
                color: sheetBg,
                elevation: 14,
                shadowColor: Colors.black45,
                surfaceTintColor: Colors.transparent,
                borderRadius: BorderRadius.circular(28),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 420,
                    maxHeight: maxSheetHeight.clamp(280.0, media.size.height),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 8, 6),
                        child: Row(
                          children: [
                            quillIcon(size: 44),
                            Expanded(
                              child: Text(
                                'Edit Your Post',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Georgia',
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: titleColor,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.pop(ctx, 'cancel'),
                              icon: Icon(
                                Icons.close,
                                color: isDark ? Colors.white70 : brown,
                              ),
                              tooltip: 'Close',
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
                        child: crossDivider(),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          controller: scrollCtrl,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'TITLE',
                                style: TextStyle(
                                  fontFamily: 'Georgia',
                                  fontSize: 12,
                                  letterSpacing: 1.1,
                                  fontWeight: FontWeight.w700,
                                  color: labelColor,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Material(
                                color: fieldBg,
                                elevation: 0,
                                shadowColor: Colors.transparent,
                                surfaceTintColor: Colors.transparent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(color: fieldBorder),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: TextField(
                                  controller: titleCtrl,
                                  maxLength: 120,
                                  cursorColor: brown,
                                  style: TextStyle(
                                    color: isDark ? Colors.white : brown,
                                    fontSize: 15,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'Enter a short title',
                                    hintStyle: TextStyle(
                                        color: isDark
                                            ? Colors.white54
                                          : Colors.grey.shade600,
                                    ),
                                    filled: true,
                                    fillColor: fieldBg,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: const EdgeInsets.fromLTRB(
                                        14, 14, 14, 12),
                                    counterText: '',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'DETAILS',
                                style: TextStyle(
                                  fontFamily: 'Georgia',
                                  fontSize: 12,
                                  letterSpacing: 1.1,
                                  fontWeight: FontWeight.w700,
                                  color: labelColor,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Material(
                                color: fieldBg,
                                elevation: 0,
                                shadowColor: Colors.transparent,
                                surfaceTintColor: Colors.transparent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(color: fieldBorder),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: TextField(
                                  controller: descCtrl,
                                  maxLines: 5,
                                  maxLength: 2000,
                                  onTap: scrollFieldIntoView,
                                  cursorColor: brown,
                                  style: TextStyle(
                                      color: isDark ? Colors.white : brown,
                                    height: 1.35,
                                    fontSize: 15,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'Write your prayer details…',
                                    hintStyle: TextStyle(
                                        color: isDark
                                            ? Colors.white54
                                          : Colors.grey.shade600,
                                    ),
                                    filled: true,
                                    fillColor: fieldBg,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: const EdgeInsets.fromLTRB(
                                        14, 14, 14, 12),
                                    counterText: '',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 48,
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      Navigator.pop(ctx, 'delete'),
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18),
                                  label: const Text(
                                    'Delete',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: deleteBorder,
                                    side: const BorderSide(
                                      color: deleteBorder,
                                      width: 1.4,
                                    ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: SizedBox(
                                height: 48,
                              child: ElevatedButton(
                                onPressed: () => Navigator.pop(ctx, 'save'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: brown,
                                    foregroundColor: const Color(0xFFF5EFE4),
                                    elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: const [
                                      Text(
                                  'Save',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Icon(Icons.edit, size: 16),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Icon(
                          Icons.diamond_outlined,
                          size: 12,
                          color: isDark
                              ? Colors.white38
                              : muted.withValues(alpha: 0.45),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    } finally {
      scrollCtrl.dispose();
    }

    if (action == null || action == 'cancel') return;

    if (action == 'delete') {
      await _confirmAndDeleteOwnPrayer(item);
      return;
    }

    if (action == 'save') {
      final newTitle = titleCtrl.text.trim();
      var newDesc = descCtrl.text
          .replaceAll(PrayerDualDescription.myWordsMarker, '')
          .replaceAll(PrayerDualDescription.aiMarker, '')
          .trim();
      if (_isPrayerInputTooShort(newTitle) || _isPrayerInputTooShort(newDesc)) {
        if (!mounted) return;
        Constants.showToast('Please enter at least 50 characters.');
        return;
      }
      if (PrayerDualDescription.isDual(item.description)) {
        newDesc = PrayerDualDescription.encode(
          originalWords: PrayerDualDescription.myWords(item.description) ?? '',
          englishPrayer: newDesc,
        );
      }
      try {
        await PrayerWallService.updatePrayer(
          prayerId: item.id,
          prayerTitle: newTitle,
          prayerDescription: newDesc,
        );
        if (!mounted) return;
        await _refresh();
        if (!mounted) return;
        Constants.showToast('Post updated.');
      } catch (e) {
        if (!mounted) return;
        _showAppleToast(_looksOffline(e)
            ? 'No internet connection. Please try again.'
            : 'Could not update. Please try again.');
      }
    }
  }

  String _timeLabel(PrayerWallItem item) {
    final d = item.createdAt;
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (diff.inDays >= 1) return '${diff.inDays}d ago';
    if (diff.inHours >= 1) return '${diff.inHours}h ago';
    if (diff.inMinutes >= 1) return '${diff.inMinutes}m ago';
    return 'Just now';
  }

  /// Newest profile name used by prayers that share one email.
  String _latestAuthorNameForEmail(String email) {
    final want = email.trim().toLowerCase();
    if (want.isEmpty) return '';
    PrayerWallItem? newest;
    void consider(PrayerWallItem? prayer) {
      if (prayer == null || prayer.isAnonymous) return;
      if ((prayer.email ?? '').trim().toLowerCase() != want) return;
      final name = (prayer.authorName ?? '').trim();
      if (name.isEmpty) return;
      final current = newest;
      if (current == null) {
        newest = prayer;
        return;
      }
      final at = prayer.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final best = current.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      if (at.isAfter(best)) newest = prayer;
    }

    for (final prayer in _all) {
      consider(prayer);
    }
    for (final prayer in _historyItems) {
      consider(prayer);
    }
    final queued = _queueList?.items ?? const <PrayerQueueSlotItem>[];
    for (final slot in queued) {
      consider(slot.prayer);
    }
    consider(_queueCurrent?.prayer);
    consider(_queueComingUpNext);
    return (newest?.authorName ?? '').trim();
  }

  /// Display name on a card. Own posts use the name saved with the prayer
  /// (API / local map), not a forced login-cache override.
  String _cardDisplayName(PrayerWallItem item) {
    if (!item.isAnonymous) {
      final email = (item.email ?? '').trim().toLowerCase();
      if (email.isNotEmpty) {
        final latest = _latestAuthorNameForEmail(email);
        if (latest.isNotEmpty) return latest;
      }
    }
    final fromApi = (item.authorName ?? '').trim();
    final fromMap = (_prayerAuthorMap[item.id] ?? '').trim();

    if (_isMyPrayer(item)) {
      if (fromApi.isNotEmpty) return fromApi;
      if (fromMap.isNotEmpty) return fromMap;
      if (_viewerDisplayName.isNotEmpty) return _viewerDisplayName;
      return 'You';
    }

    if (item.isAnonymous) return 'Anonymous';
    if (fromApi.isNotEmpty) return fromApi;

    final authorId = (item.authorUserId ?? '').trim();
    final uid = (_userId ?? '').trim();
    if (authorId.isNotEmpty &&
        uid.isNotEmpty &&
        authorId == uid &&
        _viewerDisplayName.isNotEmpty) {
      return _viewerDisplayName;
    }
    if (fromMap.isNotEmpty) return fromMap;
    return 'Community member';
  }

  /// Additive: open Prayer Wall profile for this prayer's author.
  Future<void> _openUserProfile(PrayerWallItem item) async {
    if (item.isAnonymous) {
      Constants.showToast('This prayer was posted anonymously.');
      return;
    }
    final identity = (item.identityUserId ?? '').trim();
    final author = (item.authorUserId ?? '').trim();
    final mapped = (_prayerAuthorUserIdMap[item.id] ?? '').trim();
    final profileId = identity.isNotEmpty
        ? identity
        : (mapped.isNotEmpty ? mapped : author);
    if (profileId.isEmpty) {
      Constants.showToast('Profile is not available for this user.');
      return;
    }
    var viewerId = (_resolveUserId ?? '').trim();
    if (viewerId.isEmpty) {
      viewerId = (await _resolveUserIdForBlock() ?? '').trim();
    }
    if (!mounted) return;
    final photo = (item.profileImage ?? '').trim();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PrayerWallUserProfileScreen(
          profileUserId: profileId,
          displayName: _cardDisplayName(item),
          profileImageUrl: photo.isNotEmpty
              ? photo
              : (_isMyPrayer(item) ? _viewerProfileImage : null),
          viewerUserId: viewerId.isNotEmpty ? viewerId : null,
          wallPrayers: List<PrayerWallItem>.from(_all),
          canBlock: !_isMyPrayer(item),
          isBlocked: _isItemBlocked(item),
          onBlockUser: () => _openBlockUser(item),
        ),
      ),
    );
  }

  Widget _myPrayerSegmentChip({
    required String label,
    required bool selected,
    required Color brown,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? brown
              : (isDark ? Colors.white12 : Colors.white),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? brown
                : (isDark ? const Color(0xFF5A4638) : Colors.grey.shade400),
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 12,
            color: selected
                ? Colors.white
                : (isDark ? Colors.white : brown),
          ),
        ),
      ),
    );
  }

  Widget _buildBlockedList({
    required Color brown,
    required bool isDark,
  }) {
    final items = _blockedPeopleOnWall;
    final leftover = _blockedPeopleIdsNotOnWall;
    // UI-only: match tab/header count to visible rows (ids may be > people).
    final count = _blockedListDisplayCount;
    final cardBg = isDark ? const Color(0xFF2C2118) : const Color(0xFFFFF9F3);
    final border =
        isDark ? Colors.white.withValues(alpha: 0.35) : const Color(0xFFE2D2C0);
    final ink = isDark ? Colors.white : const Color(0xFF3D2914);
    final muted = isDark ? Colors.white70 : const Color(0xFF6B5344);
    final peach = isDark ? const Color(0xFF4A382C) : const Color(0xFFF3E4D8);

    String initials(String name) {
      final raw = name.trim().replaceAll(RegExp(r'\s+'), '');
      if (raw.isEmpty) return '?';
      if (raw.length == 1) return raw[0].toUpperCase();
      return '${raw[0].toUpperCase()}${raw[1].toUpperCase()}';
    }

    Widget unblockChip(VoidCallback onTap) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF3D2E24) : peach,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.55)
                    : brown.withValues(alpha: 0.35),
              ),
            ),
            child: Text(
              'Unblock',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: isDark ? Colors.white : brown,
              ),
            ),
          ),
        ),
      );
    }

    Widget blockedCard({
      required String name,
      required String subtitle,
      required VoidCallback onUnblock,
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: peach,
              child: Text(
                initials(name),
                style: TextStyle(
                  color: isDark ? Colors.white : brown,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Georgia',
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.3,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            unblockChip(onUnblock),
          ],
        ),
      );
    }

    if (count == 0) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 100),
        children: [
          const SizedBox(height: 48),
          Center(
            child: Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                color: peach,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.block_outlined,
                size: 36,
                color: isDark ? Colors.white : brown,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'No blocked profiles',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Georgia',
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'People you block will appear here.\nYou can unblock them anytime.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: muted,
            ),
          ),
        ],
      );
    }

    final rows = <({int rank, Widget card})>[
      ...items.map((item) {
        final name = _cardDisplayName(item);
        final title = item.title.isNotEmpty ? item.title : item.description;
        final seed = (_blockTargetId(item) ?? item.id).trim();
        return (
          rank: _blockedRecencyRank(
              {item.id, ..._relatedLocalBlockedIds(seed)}),
          card: blockedCard(
            name: name,
            subtitle: title,
            onUnblock: () => _unblockByPrayerId(item.id),
          ),
        );
      }),
      ...leftover.map((id) {
        final name = _blockedListNameForId(id);
        final shown = name.isNotEmpty ? name : 'Blocked user';
        return (
          rank: _blockedRecencyRank(_relatedLocalBlockedIds(id)),
          card: blockedCard(
            name: shown,
            subtitle: 'This profile is hidden from your wall.',
            onUnblock: () => _unblockByPrayerId(id),
          ),
        );
      }),
    ]..sort((a, b) => b.rank.compareTo(a.rank));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF3A2C22) : peach,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.35)
                  : brown.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF4A382C) : Colors.white,
                  shape: BoxShape.circle,
                  border: isDark
                      ? Border.all(color: Colors.white.withValues(alpha: 0.35))
                      : null,
                ),
                child: Icon(
                  Icons.block_rounded,
                  size: 20,
                  color: isDark ? Colors.white : brown,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'You blocked $count ${count == 1 ? 'person' : 'people'}',
                      style: TextStyle(
                        fontFamily: 'Georgia',
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tap Unblock to see their prayers again.',
                      style: TextStyle(
                        fontSize: 12,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ...rows.map((r) => r.card),
      ],
    );
  }

  /// UI-only: position of the latest-blocked id in [_blockedUserIds]
  /// (insertion order = block order). Higher means blocked more recently.
  int _blockedRecencyRank(Iterable<String> ids) {
    final order = _blockedUserIds.toList();
    var best = -1;
    for (final id in ids) {
      final i = order.indexOf(id);
      if (i > best) best = i;
    }
    return best;
  }

  /// Additive: follow counts for own Prayer Profile (existing Follow APIs).
  Future<void> _loadOwnFollowStats() async {
    final id = (_resolveUserId ?? '').trim();
    if (id.isEmpty) return;
    try {
      final followers = await PrayerWallService.fetchFollowers(userId: id);
      final following = await PrayerWallService.fetchFollowing(userId: id);
      if (!mounted) return;
      setState(() {
        _ownFollowersCount = followers.count;
        _ownFollowingCount = following.count;
      });
    } catch (_) {}
  }

  Future<void> _openEditBibleProfileForPhoto() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const EditProfileScreen()),
    );
    if (!mounted) return;
    await _loadAuthAndLocalName();
  }

  Future<void> _openAccountProfile() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );
    if (!mounted) return;
    await _loadAuthAndLocalName();
  }

  String _ownRecentPrayerTitle(PrayerWallItem p) {
    final t = p.title.trim();
    if (t.isEmpty) return '';
    if (PrayerDualDescription.titleRepeatsPrayer(t, p.description)) return '';
    return t;
  }

  String _ownRecentPrayerSubtitle(PrayerWallItem p) {
    final body = PrayerDualDescription.visibleBody(p.description);
    if (body.isEmpty) return '';
    if (PrayerDualDescription.titleRepeatsPrayer(p.title, p.description)) {
      return body;
    }
    if (body != p.title.trim()) return body;
    return '';
  }

  /// Additive: queue card title = user-typed `prayer_title` (max 5 words).
  String _queueCardTitle(PrayerWallItem p) =>
      _ellipsisWords(_ownRecentPrayerTitle(p), maxWords: 5);

  /// Additive: waiting cards — short one-line preview.
  String _queueCardSubtitle(PrayerWallItem p) =>
      _ellipsisWords(_ownRecentPrayerSubtitle(p), maxWords: 8);

  /// Hotspot subtitle: line1 = 5 words, line2 = 4 words.
  String _hotspotCardSubtitle(PrayerWallItem p) {
    final words = _ownRecentPrayerSubtitle(p)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '';
    final line1 = words.take(5).join(' ');
    if (words.length <= 5) return line1;
    final line2Words = words.skip(5).take(4).toList();
    final truncated = words.length > 9;
    final line2 = truncated
        ? '${line2Words.join(' ')}...'
        : line2Words.join(' ');
    return '$line1\n$line2';
  }

  /// UI-only: keep card preview short by word count.
  String _ellipsisWords(String raw, {required int maxWords}) {
    final words = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '';
    if (words.length <= maxWords) return words.join(' ');
    return '${words.take(maxWords).join(' ')}...';
  }

  Future<void> _openQueuePrayerDetail(
    PrayerWallItem item, {
    bool fromHotspot = false,
  }) async {
    if (!mounted || _openingQueueDetail) return;
    _openingQueueDetail = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _QueuePrayerDetailScreen(
            item: item,
            fromHotspot: fromHotspot,
            displayName: _cardDisplayName(item),
            timeLabel: _timeLabel(item),
            profileImageUrl: () {
              final fromApi = item.profileImage?.trim() ?? '';
              if (fromApi.isNotEmpty) return fromApi;
              if (_isMyPrayer(item) &&
                  (_viewerProfileImage?.trim().isNotEmpty ?? false)) {
                return _viewerProfileImage!.trim();
              }
              return null;
            }(),
            likeCountOf: () => _likeCounts[item.id] ?? 0,
            likedOf: () => _isLiked(item.id),
            likeBusyOf: () => _likeToggleBusy.contains(item.id),
            commentCountOf: () => _commentCounts[item.id] ?? 0,
            onToggleLike: () => _toggleLike(item),
            onOpenComments: () => _openQueueComments(item),
            onShare: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PrayerShareScreen(
                    prayerId: item.id,
                    title: item.title,
                    description: item.description,
                  ),
                ),
              );
            },
            onMore: () => _showQueueCardMoreMenu(item),
            onDeleteOwn: () => _confirmAndDeleteOwnPrayer(item),
            isMine: _isMyPrayer(item),
            onProfileTap: () => _openUserProfile(item),
          ),
        ),
      );
    } finally {
      _openingQueueDetail = false;
      if (mounted) setState(() {});
    }
  }

  Widget _ownProfileStatCell(
    String value,
    String label,
    bool isDark, {
    VoidCallback? onTap,
  }) {
    final child = Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Georgia',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white : const Color(0xFF5C4033),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            color: isDark ? Colors.white60 : const Color(0xFF6B5344),
          ),
        ),
      ],
    );
    return Expanded(
      child: onTap == null
          ? child
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: child,
              ),
            ),
    );
  }

  Future<void> _openOwnFollowPeopleList({required bool followers}) async {
    var id = (_resolveUserId ?? '').trim();
    if (id.isEmpty) {
      final allowed = await _ensureLoggedIn(
        message: 'Please log in to view this list.',
      );
      if (!allowed || !mounted) return;
      id = (_resolveUserId ?? '').trim();
    }
    if (id.isEmpty) {
      Constants.showToast('Please log in to view this list.', 2000);
      return;
    }
    await showPrayerWallFollowPeopleSheet(
      context: context,
      userId: id,
      followers: followers,
      wallPrayers: List<PrayerWallItem>.from(_all),
    );
  }

  Future<void> _openQueueComments(PrayerWallItem item) async {
    final ok = await _ensureCanComment();
    if (!ok || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark =
            Provider.of<ThemeProvider>(ctx, listen: false).themeMode ==
                ThemeMode.dark;
        final sheetColor =
            isDark ? const Color(0xFF2C2118) : const Color(0xFFFFF9F3);
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            minChildSize: 0.45,
            maxChildSize: 0.95,
            builder: (_, scrollController) {
              return Material(
                color: sheetColor,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(22)),
                clipBehavior: Clip.antiAlias,
                child: PrayerWallCommentsSheet(
                  prayerId: item.id,
                  titlePreview:
                      item.title.isNotEmpty ? item.title : item.description,
                  largeSheet: true,
                  scrollController: scrollController,
                  onEnsureCanPost: _ensureCanPostComment,
                  onChanged: () {
                    unawaited(_refreshCommentCountsOnly());
                  },
                ),
              );
            },
          ),
        );
      },
    );
    if (mounted) unawaited(_refreshCommentCountsOnly());
  }

  Future<void> _showQueueCardMoreMenu(PrayerWallItem item) async {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final isDark = themeProvider.themeMode == ThemeMode.dark;
    final brown = isDark ? Colors.brown.shade200 : const Color(0xFF5C4033);
    const cream = Color(0xFFFFF9F3);
    const ink = Color(0xFF4B3423);
    final sheetBg = isDark ? const Color(0xFF2C2118) : cream;
    final isReported = _reportedPrayerIds.contains(item.id);
    final isBlocked = _isItemBlocked(item);
    final canBlock = !_isMyPrayer(item);
    // iPad: a stray drag/scroll while the sheet is still sliding up (< half
    // open) makes Flutter dismiss it right away. Repeat taps on ⋯ also land
    // on the dimmed overlay and close it. Disable drag/outside-tap there and
    // host it on the root navigator; Cancel / Report / Block still close it.
    final isTablet = MediaQuery.of(context).size.shortestSide >= 600;
    if (isTablet) showTapShield(context);

    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: isTablet,
      enableDrag: !isTablet,
      isDismissible: !isTablet,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DelayedBarrierDismiss(
          enabled: isTablet,
          child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Material(
              color: sheetBg,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white24
                          : const Color(0xFFD0C4B4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  ListTile(
                    leading: Icon(
                      isReported ? Icons.flag_rounded : Icons.flag_outlined,
                      color: isReported
                          ? const Color(0xFFC45C3A)
                          : (isDark ? Colors.white : brown),
                    ),
                    title: Text(
                      'Report Prayer',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : ink,
                      ),
                    ),
                    onTap: () => Navigator.of(ctx).pop('report'),
                  ),
                  if (canBlock)
                    ListTile(
                      leading: Icon(
                        isBlocked
                            ? Icons.block_rounded
                            : Icons.block_outlined,
                        color: isBlocked
                            ? const Color(0xFFC45C3A)
                            : (isDark ? Colors.white : brown),
                      ),
                      title: Text(
                        isBlocked ? 'Unblock User' : 'Block User',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : ink,
                        ),
                      ),
                      onTap: () => Navigator.of(ctx).pop('block'),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: brown,
                          side: BorderSide(
                              color: brown.withValues(alpha: 0.55)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == 'report') {
      await _openReport(item);
    } else if (action == 'block') {
      await _openBlockUser(item);
    }
  }

  Widget _buildQueueWallScroll({
    required Color brown,
    required bool isDark,
  }) {
    if (_queueLoading && _queueCurrent == null && _queueList == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_queueError != null && _queueCurrent == null && _queueList == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.of(context).size.height * 0.2),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  _queueError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isDark ? Colors.white70 : Colors.grey.shade800,
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: _refreshQueue,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brown,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final hotspot = _queueHotspotPrayer;
    final waiting = _queueWaitingOrdered;
    final visibleWaiting =
        _waitingViewAll ? waiting : waiting.take(3).toList();
    final comingNext = _queueComingUpNext;
    final queueCount = _queueList?.queueCount ?? waiting.length;
    final slotSeconds =
        _queueCurrent?.slotSeconds ?? _queueList?.slotSeconds ?? 420;
    final curPos =
        _queueCurrent?.position ?? _queueList?.currentPosition ?? 1;
    final loops = _queueCurrent?.loops ?? _queueList?.loops ?? true;
    final ink = isDark ? Colors.white : const Color(0xFF3D2914);
    final muted = isDark ? Colors.white70 : const Color(0xFF6B5344);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        if (hotspot != null) ...[
          _buildHotspotCard(
            item: hotspot,
            brown: brown,
            isDark: isDark,
          ),
          const SizedBox(height: 22),
        ] else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No hotspot prayer right now.',
              textAlign: TextAlign.center,
              style: TextStyle(color: muted),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'COMING UP NEXT',
                    style: TextStyle(
                      fontFamily: 'Georgia',
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      letterSpacing: 0.4,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Next in fair rotation',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (comingNext == null)
          Text('No upcoming prayer.', style: TextStyle(color: muted))
        else
          _buildQueueWaitingCard(
            item: comingNext,
            badge: 'UP NEXT',
            brown: brown,
            isDark: isDark,
            upNext: true,
          ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'IN WAITING • $queueCount PRAYERS',
                    style: TextStyle(
                      fontFamily: 'Georgia',
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      letterSpacing: 0.4,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'New prayers are waiting for their turn.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            if (waiting.length > 3)
              TextButton(
                onPressed: () =>
                    setState(() => _waitingViewAll = !_waitingViewAll),
                child: Text(
                  _waitingViewAll ? 'Show Less' : 'View All >',
                  style: TextStyle(
                    color: isDark ? Colors.white : brown,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (visibleWaiting.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'No prayers waiting.',
              style: TextStyle(color: muted),
            ),
          )
        else
          ...visibleWaiting.map((slot) {
            return _buildQueueWaitingCard(
              item: slot.prayer,
              badge: _formatStartsInLabel(
                position: slot.position,
                currentPosition: curPos,
                slotSeconds: slotSeconds,
                queueCount: queueCount,
                loops: loops,
              ),
              brown: brown,
              isDark: isDark,
            );
          }),
      ],
    );
  }

  GlobalKey<_PrayHandsFloaterState> _prayFloatKey(String id) {
    return _prayFloatKeys.putIfAbsent(
      id,
      () => GlobalKey<_PrayHandsFloaterState>(),
    );
  }

  Widget _buildHotspotCard({
    required PrayerWallItem item,
    required Color brown,
    required bool isDark,
  }) {
    final name = _cardDisplayName(item);
    final time = _timeLabel(item);
    final photo = (item.profileImage ?? '').trim();
    final countdown = _formatQueueCountdown(_queueMsRemaining);
    final likeBusy = _likeToggleBusy.contains(item.id);
    final liked = _isLiked(item.id);
    final commentCount = _commentCounts[item.id] ?? 0;
    final title = _queueCardTitle(item);
    final subtitle = _hotspotCardSubtitle(item);

    // Referral Hotspot CTA (paywall dark brown).
    const ctaBrown = Color(0xFF3A2B18);
    const ink = Color(0xFF3D2914);
    const mutedInk = Color(0xFF6B5344);
    const creamPill = Color(0xFFF3E6D6);

    return SizedBox(
      height: 242,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openQueuePrayerDetail(item, fromHotspot: true),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Image.asset(
                    'assets/prayer_wall/hotspot_prayer_bg.jpg',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Image.asset(
                      'assets/prayer_wall/prayer_review_bg.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: isDark ? const Color(0xFF2C2118) : brown,
                      ),
                    ),
                  ),
                ),
                // Light parchment wash so cross/mountain bg stays visible.
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          const Color(0xFFF5EFE4).withValues(alpha: 0.18),
                          const Color(0xFFF5EFE4).withValues(alpha: 0.28),
                          const Color(0xFFE8DCC8).withValues(alpha: 0.38),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'PRAYER TO LIFT UP NOW',
                              style: TextStyle(
                                color: ink,
                                fontFamily: 'Georgia',
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: creamPill,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.timer_outlined,
                                    color: ink, size: 13),
                                const SizedBox(width: 3),
                                Text(
                                  countdown,
                                  style: const TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          GestureDetector(
                            onTap: () => _openUserProfile(item),
                            child: CircleAvatar(
                              radius: 16,
                              backgroundColor: creamPill,
                              backgroundImage: photo.isNotEmpty
                                  ? NetworkImage(photo)
                                  : null,
                              onBackgroundImageError:
                                  photo.isNotEmpty ? (_, __) {} : null,
                              child: photo.isNotEmpty
                                  ? null
                                  : Text(
                                      name.isEmpty
                                          ? '?'
                                          : name.trim()[0].toUpperCase(),
                                      style: const TextStyle(
                                        color: ink,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: GestureDetector(
                              onTap: () => _openUserProfile(item),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: const TextStyle(
                                      color: ink,
                                      fontFamily: 'Georgia',
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text.rich(
                                    TextSpan(
                                      style: const TextStyle(
                                        color: mutedInk,
                                        fontSize: 11,
                                      ),
                                      children: [
                                        TextSpan(text: time),
                                        if (item.category.trim().isNotEmpty)
                                          TextSpan(
                                            text: ' • ${item.category.trim()}',
                                          ),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (title.isNotEmpty)
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: mutedInk,
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                      ],
                      const Spacer(),
                      Row(
                        children: [
                          ElevatedButton.icon(
                            onPressed: likeBusy
                                ? null
                                : () {
                                    _prayFloatKey(item.id)
                                        .currentState
                                        ?.play();
                                    _toggleLike(item);
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: ctaBrown,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 34),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: _PrayHandsFloater(
                              key: _prayFloatKey(item.id),
                              filled: liked,
                              size: 28,
                              emptyColor: Colors.white,
                            ),
                            label: Text(
                              liked ? 'Prayed for $name' : 'Pray for $name',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: () => _openQueueComments(item),
                            child: Row(
                              children: [
                                const Icon(Icons.chat_bubble_outline,
                                    color: ink, size: 17),
                                const SizedBox(width: 4),
                                Text(
                                  '$commentCount',
                                  style: const TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _showQueueCardMoreMenu(item),
                            icon: const Icon(Icons.more_horiz, color: ink),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQueueWaitingCard({
    required PrayerWallItem item,
    required String badge,
    required Color brown,
    required bool isDark,
    bool upNext = false,
  }) {
    final name = _cardDisplayName(item);
    final time = _timeLabel(item);
    final photo = (item.profileImage ?? '').trim();
    final cardBg =
        isDark ? const Color(0xFF2C2118) : Colors.white.withValues(alpha: 0.92);
    final ink = isDark ? Colors.white : const Color(0xFF3D2914);
    final muted = isDark ? Colors.white70 : const Color(0xFF6B5344);
    final commentCount = _commentCounts[item.id] ?? 0;
    final liked = _isLiked(item.id);
    final likeBusy = _likeToggleBusy.contains(item.id);
    final title = _queueCardTitle(item);
    final subtitle = _queueCardSubtitle(item);
    final isMine = _isMyPrayer(item);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openQueuePrayerDetail(item, fromHotspot: false),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF5A4638)
                  : brown.withValues(alpha: 0.12),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: () => _openUserProfile(item),
                    child: CircleAvatar(
                      radius: 20,
                      backgroundColor: isDark
                          ? const Color(0xFF4A382C)
                          : brown.withValues(alpha: 0.15),
                      backgroundImage:
                          photo.isNotEmpty ? NetworkImage(photo) : null,
                      onBackgroundImageError:
                          photo.isNotEmpty ? (_, __) {} : null,
                      child: photo.isNotEmpty
                          ? null
                          : Text(
                              name.isEmpty
                                  ? '?'
                                  : name.trim()[0].toUpperCase(),
                              style: TextStyle(
                                color: isDark ? Colors.white : brown,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            if (isMine) ...[
                              const SizedBox(width: 6),
                              _metaChip(
                                label: 'You',
                                brown: brown,
                                isDark: isDark,
                              ),
                            ],
                          ],
                        ),
                        Text.rich(
                          TextSpan(
                            style: TextStyle(fontSize: 11, color: muted),
                            children: [
                              TextSpan(text: time),
                              if (item.category.trim().isNotEmpty)
                                TextSpan(
                                  text: ' • ${item.category.trim()}',
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: upNext
                          ? brown.withValues(alpha: isDark ? 0.35 : 0.12)
                          : (isDark
                              ? Colors.white12
                              : const Color(0xFFF3E6D6)),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      badge,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : brown,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (title.isNotEmpty)
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: muted,
                    fontSize: 13,
                    height: 1.3,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  InkWell(
                    onTap: likeBusy
                        ? null
                        : () {
                            _prayFloatKey(item.id).currentState?.play();
                            _toggleLike(item);
                          },
                    child: _PrayHandsFloater(
                      key: _prayFloatKey(item.id),
                      filled: liked,
                      size: 34,
                      emptyColor: isDark ? Colors.white : brown,
                    ),
                  ),
                  const SizedBox(width: 14),
                  InkWell(
                    onTap: () => _openQueueComments(item),
                    child: Row(
                      children: [
                        Icon(
                          Icons.chat_bubble_outline,
                          size: 18,
                          color: isDark ? Colors.white70 : brown,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '$commentCount',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white70 : brown,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (isMine)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _openPrayerActions(item),
                      icon: Icon(
                        Icons.edit_outlined,
                        color: isDark ? Colors.white70 : brown,
                      ),
                    )
                  else
                    IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _showQueueCardMoreMenu(item),
                    icon: Icon(
                      Icons.more_horiz,
                      color: isDark ? Colors.white70 : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

    /// Own Prayer Profile header (My Profile) — UI only.
  Widget _buildOwnPrayerProfileHeader({
    required Color brown,
    required bool isDark,
  }) {
    final name = _viewerDisplayName.isEmpty ? 'You' : _viewerDisplayName;
    final photo = (_viewerProfileImage ?? '').trim();
    final country = (_viewerCountry ?? '').trim();
    final initials = () {
      final raw = name.replaceAll(RegExp(r'\s+'), '');
      if (raw.isEmpty) return '?';
      if (raw.length == 1) return raw[0].toUpperCase();
      return '${raw[0].toUpperCase()}${raw[1].toUpperCase()}';
    }();
    final cardBg =
        isDark ? const Color(0xFF2C2118) : Colors.white.withOpacity(0.9);
    final ink = isDark ? Colors.white : const Color(0xFF3D2914);

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: _openEditBibleProfileForPhoto,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundColor: isDark
                          ? const Color(0xFF4A382C)
                          : brown.withOpacity(0.18),
                      backgroundImage:
                          photo.isNotEmpty ? NetworkImage(photo) : null,
                      onBackgroundImageError:
                          photo.isNotEmpty ? (_, __) {} : null,
                      child: photo.isNotEmpty
                          ? null
                          : Text(
                              initials,
                              style: TextStyle(
                                color: isDark ? Colors.white : brown,
                                fontWeight: FontWeight.w700,
                                fontSize: 24,
                              ),
                            ),
                    ),
                    Positioned(
                      bottom: 2,
                      right: 2,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF5C4033),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF2C2118)
                                : const Color(0xFFF5F0E6),
                            width: 2,
                          ),
                        ),
                        child: const Icon(
                          Icons.camera_alt,
                          color: Colors.white,
                          size: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          fontFamily: 'Georgia',
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: ink,
                        ),
                      ),
                      if (country.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on,
                              size: 16,
                              color: isDark ? Colors.white70 : brown,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                country,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: isDark ? Colors.white70 : brown,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        '“Trust in the Lord always.”',
                        style: TextStyle(
                          fontFamily: 'Georgia',
                          fontSize: 14,
                          height: 1.35,
                          fontStyle: FontStyle.italic,
                          color: isDark
                              ? Colors.white70
                              : const Color(0xFF5C4A3A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Proverbs 3:5',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? Colors.white54
                              : const Color(0xFF6B5344),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF5A4638)
                    : brown.withOpacity(0.12),
              ),
              boxShadow: [
                if (!isDark)
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
              ],
            ),
            child: Row(
              children: [
                _ownProfileStatCell(
                  '${_historyItems.where((p) => !p.isDurationExpired).length}',
                  'Prayers Shared',
                  isDark,
                ),
                Container(
                  width: 1,
                  height: 38,
                  color: isDark ? Colors.white24 : brown.withOpacity(0.15),
                ),
                _ownProfileStatCell(
                  '$_ownFollowersCount',
                  'Followers',
                  isDark,
                  onTap: () => unawaited(
                    _openOwnFollowPeopleList(followers: true),
                  ),
                ),
                Container(
                  width: 1,
                  height: 38,
                  color: isDark ? Colors.white24 : brown.withOpacity(0.15),
                ),
                _ownProfileStatCell(
                  '$_ownFollowingCount',
                  'Following',
                  isDark,
                  onTap: () => unawaited(
                    _openOwnFollowPeopleList(followers: false),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _openAccountProfile,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF5A4638)
                        : brown.withOpacity(0.12),
                  ),
                  boxShadow: [
                    if (!isDark)
                      BoxShadow(
                        color: Colors.black.withOpacity(0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: brown.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.menu_book_outlined,
                        color: isDark ? Colors.white : brown,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Account Profile',
                            style: TextStyle(
                              fontFamily: 'Georgia',
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Reading, library, backup & account',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? Colors.white60
                                  : const Color(0xFF6B5344),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      color: isDark ? Colors.white54 : brown,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent Prayers',
                  style: TextStyle(
                    fontFamily: 'Georgia',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
              DropdownButton<String>(
                value: _myPrayerSort,
                underline: const SizedBox.shrink(),
                dropdownColor:
                    isDark ? CommanColor.darkPrimaryColor : Colors.white,
                items: _myPrayerSortOptions
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(
                          s,
                          style: TextStyle(
                            color: isDark ? Colors.white : brown,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _myPrayerSort = v);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _buildOwnRecentPrayerTile({
    required PrayerWallItem item,
    required Color brown,
    required bool isDark,
  }) {
    final title = _ownRecentPrayerTitle(item);
    final subtitle = _ownRecentPrayerSubtitle(item);
    final expanded = _expandedOwnRecentPrayerIds.contains(item.id);
    final cardBg =
        isDark ? const Color(0xFF2C2118) : Colors.white.withOpacity(0.9);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() {
            if (expanded) {
              _expandedOwnRecentPrayerIds.remove(item.id);
            } else {
              _expandedOwnRecentPrayerIds.add(item.id);
            }
          });
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF5A4638) : brown.withOpacity(0.12),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title.isNotEmpty && subtitle.isNotEmpty) ...[
                Text(
                  title,
                  maxLines: expanded ? null : 1,
                  overflow:
                      expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF3D2914),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  maxLines: expanded ? null : 2,
                  overflow:
                      expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: isDark ? Colors.white70 : const Color(0xFF5C4A3A),
                  ),
                ),
              ] else
                Text(
                  title.isNotEmpty ? title : subtitle,
                  maxLines: expanded ? null : 2,
                  overflow:
                      expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF3D2914),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                _timeLabel(item),
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white54 : Colors.grey.shade700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// UI-only: header uses profile photo (or person icon) — same tap target.
  Widget _buildHeaderProfileIcon() {
    final url = (_viewerProfileImage ?? '').trim();
    const size = 34.0;
    final isDark =
        Provider.of<ThemeProvider>(context, listen: false).isDarkMode;
    final iconColor = isDark ? Colors.white : const Color(0xFF5C4033);
    if (url.isNotEmpty) {
      return ClipOval(
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Icon(
            Icons.person_outline,
            size: size,
            color: iconColor,
          ),
        ),
      );
    }
    return Icon(
      Icons.person_outline,
      size: size,
      color: iconColor,
    );
  }

  /// Additive: device-posted ids can be missing from identity GET; fill from wall
  /// cache and existing `fetchPrayersByPrayerIds` without changing identity flow.
  Future<List<PrayerWallItem>> _mergeDevicePostedIntoHistory({
    required List<PrayerWallItem> fromIdentity,
    required Set<String> ownedIds,
    String? accountEmail,
  }) async {
    final want = (accountEmail ?? _userEmail ?? '').trim().toLowerCase();
    final seen = fromIdentity.map((p) => p.id).toSet();
    final localIds = {...ownedIds, ...await PrayerWallLocalStore.loadMyPrayerIds()};
    final missing = localIds.where((id) => !seen.contains(id)).toSet();
    if (missing.isEmpty) return fromIdentity;

    final merged = List<PrayerWallItem>.from(fromIdentity);
    for (final p in _all) {
      if (!missing.contains(p.id)) continue;
      if (want.isNotEmpty && !_prayerMatchesLoginEmail(p, want)) continue;
      merged.add(p);
      seen.add(p.id);
    }

    final stillMissing = missing.where((id) => !seen.contains(id)).toList();
    if (stillMissing.isNotEmpty) {
      try {
        final fetched =
            await PrayerWallService.fetchPrayersByPrayerIds(stillMissing);
        for (final p in fetched) {
          if (want.isNotEmpty && !_prayerMatchesLoginEmail(p, want)) continue;
          if (seen.add(p.id)) merged.add(p);
        }
      } catch (e) {
        print('PrayerWall merge device-posted into My Prayer: $e');
      }
    }

    merged.sort((a, b) {
      final am = a.createdAt?.millisecondsSinceEpoch ?? 0;
      final bm = b.createdAt?.millisecondsSinceEpoch ?? 0;
      return bm.compareTo(am);
    });
    return merged;
  }

  /// UI-only: My Prayer — load prayers I posted (ids from local store + ?prayerId=).
  Future<void> _openMyPrayerHistory() async {
    if (_openingHistory) return;
    // Already open (e.g. a repeat tap landing late): keep Prayer Profile /
    // Blocked as is — only the Back button closes them.
    if (_showingHistory) return;

    final allowed = await _ensureLoggedIn(
      message: 'Please log in to view your prayers.',
    );
    if (!allowed || !mounted) return;
    if (_showingHistory) return;

    setState(() {
      _showingHistory = true;
      _showingBlocked = false;
      _myPrayerSort = 'Current';
    });
    // Do not await — show Prayer Profile immediately; load prayers in background.
    unawaited(_reloadMyPrayerHistory());
  }

  Future<void> _reloadMyPrayerHistory() async {
    if (_openingHistory) return;
    _openingHistory = true;
    try {
      if (!mounted) return;
      setState(() {
        _historyLoading = true;
        _historyError = null;
      });

      if (!mounted) return;
      await _syncMyPrayerIdsForAccount(_userEmail);
      if ((_resolveUserId ?? '').trim().isEmpty) {
        await _hydrateResolveUserId();
      }
      if (!mounted) return;

      // Prefer rebuilt ids (wall email/identity + device-owned) after re-login.
      final postedIds = await PrayerWallLocalStore.loadMyPrayerIds();
      final ownedFallback = await PrayerWallLocalStore.loadOwnedPrayerIds();
      final effectiveOwned = postedIds.isNotEmpty
          ? postedIds
          : ownedFallback;
      await PrayerWallLocalStore.saveMyPrayerIds(effectiveOwned);
      if (!mounted) return;

      final fromIdentity =
          await PrayerWallService.fetchPrayersByIdentityUserId();
      if (!mounted) return;
      final myEmail = (_userEmail ?? '').trim().toLowerCase();
      final mine = myEmail.isEmpty
          ? fromIdentity
          : fromIdentity
              .where((p) => _prayerMatchesLoginEmail(p, myEmail))
              .toList();
      final historyItemsRaw = await _mergeDevicePostedIntoHistory(
        fromIdentity: mine,
        ownedIds: effectiveOwned,
        accountEmail: myEmail.isEmpty ? null : myEmail,
      );
      // Additive: include wall posts matching this login (visible on Wall but
      // missing from identity GET after logout → login).
      var wallForMerge = _all;
      if (wallForMerge.isEmpty && myEmail.isNotEmpty) {
        try {
          wallForMerge = await PrayerWallService.fetchPrayers();
          if (mounted && wallForMerge.isNotEmpty) {
            setState(() => _all = wallForMerge);
            await _rebuildMyPrayerIdsForCurrentAccount();
          }
        } catch (_) {}
      }
      final seen = historyItemsRaw.map((p) => p.id).toSet();
      final mergedHistory = List<PrayerWallItem>.from(historyItemsRaw);
      if (myEmail.isNotEmpty) {
        for (final p in wallForMerge) {
          if (seen.contains(p.id)) continue;
          if (!_prayerMatchesLoginEmail(p, myEmail)) continue;
          mergedHistory.add(p);
          seen.add(p.id);
        }
      }
      mergedHistory.sort((a, b) {
        final am = a.createdAt?.millisecondsSinceEpoch ?? 0;
        final bm = b.createdAt?.millisecondsSinceEpoch ?? 0;
        return bm.compareTo(am);
      });
      final historyItems = myEmail.isEmpty
          ? mergedHistory
          : mergedHistory
              .where((p) => _prayerMatchesLoginEmail(p, myEmail))
              .toList();
      final ids = historyItems.map((p) => p.id).toSet();
      if (ids.isNotEmpty) {
        await PrayerWallLocalStore.saveMyPrayerIds(ids);
      }

      var fromHistoryApi = <PrayerWallItem>[];
      try {
        fromHistoryApi = await PrayerWallService.fetchPrayerHistory();
      } catch (e) {
        print('PrayerWall fetchPrayerHistory: $e');
      }
      if (!mounted) return;
      final historyMine = myEmail.isEmpty
          ? fromHistoryApi
          : fromHistoryApi.where((p) {
              final e = (p.email ?? '').trim().toLowerCase();
              if (e.isEmpty) return true;
              return e == myEmail;
            }).toList();
      final expired = <PrayerWallItem>[];
      final expiredSeen = <String>{};
      void addExpired(PrayerWallItem p) {
        if (expiredSeen.add(p.id)) expired.add(p);
      }
      final activeIds = historyItems
          .where((p) => !p.isDurationExpired)
          .map((p) => p.id)
          .toSet();
      for (final p in historyItems) {
        if (p.isDurationExpired) addExpired(p);
      }
      for (final p in historyMine) {
        if (p.isDurationExpired) {
          addExpired(p);
        } else if (!activeIds.contains(p.id) &&
            p.expiresAt == null &&
            (p.prayerDuration == null || p.prayerDuration! <= 0)) {
          // History endpoint row with no duration fields: treat as expired.
          addExpired(p);
        }
      }
      expired.sort((a, b) {
        final am = a.createdAt?.millisecondsSinceEpoch ?? 0;
        final bm = b.createdAt?.millisecondsSinceEpoch ?? 0;
        return bm.compareTo(am);
      });

      setState(() {
        _myPrayerIds = ids;
        _historyItems = historyItems;
        _expiredHistoryItems = expired;
        _historyLoading = false;
      });
      unawaited(_loadOwnFollowStats());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _historyLoading = false;
        _historyError = _friendlyError(e);
        _historyItems = [];
        _expiredHistoryItems = [];
      });
    } finally {
      _openingHistory = false;
    }
  }

  bool _didAutoOpenPostDraft = false;
  /// Draft kept for a logged-out arrival; used once by the "+" button.
  String? _pendingPostDraft;

  Future<void> _openPostPrayerScreen({
    bool showSuccessToast = false,
    String? initialDescription,
  }) async {
    if (_openingPostPrayer) return;
    if (mounted) setState(() => _openingPostPrayer = true);
    try {
    final isConnected = await InternetConnection().hasInternetAccess;
    if (!isConnected) {
      Constants.showToast('No internet connection', 1000);
      return;
    }
      if (!mounted) return;

      // Login first (same as Like/Block), then one Post a Prayer push.
      // Do not Get.off Login → Post (that left stacked routes).
      if (!_isLoggedIn) {
        final allowed = await _ensureLoggedIn(
          message:
              'Please log in to support this prayer request and leave a comment.',
        );
        if (!allowed || !mounted) return;
      }

      if (!mounted) return;
      // Same Navigator stack as Wall (not Get.to) so X/Cancel pop cleanly
      // and do not leave a stacked Post a Prayer route.
    final posted = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          settings: const RouteSettings(name: PostPrayerScreen.routeName),
        builder: (_) => PostPrayerScreen(
          initialDescription: initialDescription,
        ),
      ),
    );
    if (posted == true && mounted) {
      await _reloadLocalDisplayName();
      await _hydratePrayerAuthorsFromDisk();
        await _hydrateMyPrayerIdsFromDisk();
      await _refresh();
        if (_showingHistory && mounted) {
          await _reloadMyPrayerHistory();
        }
      if (showSuccessToast && mounted) {
        _showAppleToast('Prayer posted successfully.');
        }
      }
    } finally {
      if (mounted) {
        setState(() => _openingPostPrayer = false);
      } else {
        _openingPostPrayer = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isVintage =
        themeProvider.currentCustomTheme == AppCustomTheme.vintage;
    final usesLightCustom = themeProvider.currentCustomTheme ==
            AppCustomTheme.white ||
        themeProvider.currentCustomTheme == AppCustomTheme.lightbrown;
    final isDark =
        themeProvider.themeMode == ThemeMode.dark && !usesLightCustom;
    final brown = const Color(0xFF5C4033);
    final cream = isDark
        ? CommanColor.darkPrimaryColor
        : (isVintage
            ? const Color(0xFFF5F0E6)
            : themeProvider.backgroundColor);
    final userInitials = (() {
      final raw =
          _viewerDisplayName.replaceAll(RegExp(r'\s+'), '');
      if (raw.isEmpty) return '?';
      if (raw.length == 1) return raw[0].toUpperCase();
      return '${raw[0].toUpperCase()}${raw[1].toUpperCase()}';
    })();

    if (_authLoading) {
      return Scaffold(
        backgroundColor: cream,
        body: const Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ),
      );
    }

    // UI-only: while Login/Sign Up is open, Wall must not resize for keyboard
    // insets (that steals/dismisses Sign Up keypad under the auth route).
    final wallIgnoresKeyboard = _suspendFocusFabListener;
    Widget page = Scaffold(
      resizeToAvoidBottomInset: !wallIgnoresKeyboard,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: (_showingHistory || _showingBlocked)
            ? (isDark
                ? BoxDecoration(
                    color: CommanColor.darkPrimaryColor,
                    image: DecorationImage(
                      image: AssetImage(Images.bgImage(context)),
                      fit: BoxFit.cover,
                    ),
                  )
                : const BoxDecoration(
                    image: DecorationImage(
                      image: AssetImage(
                        'assets/prayer_wall/prayer_profile_bg.png',
                      ),
                      fit: BoxFit.cover,
                    ),
                  ))
            : isVintage
            ? BoxDecoration(
                image: DecorationImage(
                  image: AssetImage(Images.bgImage(context)),
                  fit: BoxFit.cover,
                ),
              )
            : BoxDecoration(color: cream),
        child: Scaffold(
          resizeToAvoidBottomInset: !wallIgnoresKeyboard,
          backgroundColor: Colors.transparent,
      floatingActionButton: (_hideFabForInput || _showingBlocked || _showingHistory)
          ? null
          : FloatingActionButton(
        backgroundColor: isDark ? brown.withValues(alpha: 0.9) : brown,
        foregroundColor: Colors.white,
        elevation: isDark ? 8 : 6,
              onPressed: _openingPostPrayer
                  ? null
                  : () {
                      final draft = _pendingPostDraft;
                      _pendingPostDraft = null;
                      _openPostPrayerScreen(
                        showSuccessToast: draft != null,
                        initialDescription: draft,
                      );
                    },
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_showingHistory)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Row(
                children: [
                  IconButton(
                      icon: Icon(Icons.arrow_back_ios,
                          color: isDark ? Colors.white : brown),
                      onPressed: () {
                        if (_showingBlocked) {
                          setState(() => _showingBlocked = false);
                          return;
                        }
                        if (widget.openMyProfile) {
                          Get.back();
                          return;
                        }
                        setState(() {
                          _showingHistory = false;
                          _showingBlocked = false;
                          _myPrayerSort = 'Current';
                          _historyError = null;
                        });
                      },
                  ),
                  Expanded(
                      child: Text(
                        _showingBlocked
                            ? (_blockedListDisplayCount == 0
                                ? 'Blocked'
                                : 'Blocked ($_blockedListDisplayCount)')
                            : 'Prayer Profile',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isDark ? Colors.white : brown,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'Georgia',
                        ),
                      ),
                    ),
                    if (!_showingBlocked)
                      Builder(
                        builder: (btnCtx) => IconButton(
                          tooltip: 'More',
                          icon: Icon(Icons.more_vert,
                              color: isDark ? Colors.white : brown),
                          onPressed: () => _onPrayerProfileMoreTap(btnCtx),
                        ),
                      )
                    else
                  const SizedBox(width: 48),
                ],
              ),
              )
            else
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_back_ios,
                        color: isDark ? Colors.white : brown),
                    onPressed: () {
                      Get.back();
                    },
                  ),
                  Expanded(
                    child: Column(
                children: [
                  Text(
                          'Prayer Wall',
                          textAlign: TextAlign.center,
                    style: TextStyle(
                            color: isDark ? Colors.white : brown,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'Georgia',
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Grow Closer Every Day',
                          textAlign: TextAlign.center,
                              style: TextStyle(
                            color: isDark
                                ? Colors.white70
                                : brown.withValues(alpha: 0.75),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'My Profile',
                    iconSize: 34,
                    icon: _buildHeaderProfileIcon(),
                    onPressed:
                        _openingHistory ? null : _openMyPrayerHistory,
                  ),
                ],
              ),
            ),
            Expanded(
              child: _showingBlocked
                  ? _buildBlockedList(brown: brown, isDark: isDark)
                  : (!_showingHistory &&
                          _queueCurrent == null &&
                          _queueList == null &&
                          (_queueLoading || _loading))
                  ? const Center(child: CircularProgressIndicator())
                      : (!_showingHistory &&
                              _error != null &&
                              _queueCurrent == null &&
                              _queueList == null)
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white70
                                        : Colors.grey.shade800,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                ElevatedButton(
                                  onPressed: _refresh,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: brown,
                                    foregroundColor: Colors.white,
                                  ),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                              onRefresh: _showingHistory
                                  ? _reloadMyPrayerHistory
                                  : _refresh,
                              child: _showingHistory
                              ? ListView(
                                      padding:
                                          const EdgeInsets.only(bottom: 24),
                                  children: [
                                        _buildOwnPrayerProfileHeader(
                                          brown: brown,
                                          isDark: isDark,
                                        ),
                                        if (_historyLoading)
                                          const Padding(
                                            padding: EdgeInsets.symmetric(
                                                vertical: 28),
                                            child: Center(
                                              child: SizedBox(
                                                width: 28,
                                                height: 28,
                                                child:
                                                    CircularProgressIndicator(
                                                        strokeWidth: 3),
                                              ),
                                            ),
                                          )
                                        else if (_historyError != null)
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                                20, 12, 20, 0),
                                            child: Column(
                                              children: [
                                                Text(
                                                  _historyError!,
                                                  textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: isDark
                                              ? Colors.white70
                                                        : Colors
                                                            .grey.shade800,
                                                  ),
                                                ),
                                                const SizedBox(height: 12),
                                                ElevatedButton(
                                                  onPressed:
                                                      _reloadMyPrayerHistory,
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor: brown,
                                                    foregroundColor:
                                                        Colors.white,
                                                  ),
                                                  child: const Text('Retry'),
                                                ),
                                              ],
                                            ),
                                          )
                                        else if (_visible.isEmpty)
                                          Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                                20, 12, 20, 0),
                                            child: Text(
                                              _showingExpired
                                                  ? 'No expired prayers yet.'
                                                  : 'No prayers in My Prayer yet.',
                                              style: TextStyle(
                                                color: isDark
                                                    ? Colors.white70
                                                    : Colors.grey.shade700,
                                              ),
                                            ),
                                          )
                                        else
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 20),
                                            child: Column(
                                              children: _visible
                                                  .map(
                                                    (item) =>
                                                        _buildOwnRecentPrayerTile(
                                      item: item,
                                      brown: brown,
                                      isDark: isDark,
                                                    ),
                                                  )
                                                  .toList(),
                                            ),
                                          ),
                                      ],
                                    )
                                  : _buildQueueWallScroll(
                                      brown: brown,
                                      isDark: isDark,
                                ),
                        ),
            ),
          ],
        ),
      ),
      // bottomNavigationBar: Padding(
      //   padding: EdgeInsets.fromLTRB(
      //     16,
      //     0,
      //     16,
      //     16 + MediaQuery.of(context).padding.bottom,
      //   ),
      //   child: ElevatedButton(
      //     onPressed: () => _openPostPrayerScreen(showSuccessToast: true),
      //     style: ElevatedButton.styleFrom(
      //       backgroundColor: brown,
      //       foregroundColor: Colors.white,
      //       padding: const EdgeInsets.symmetric(vertical: 16),
      //       shape: RoundedRectangleBorder(
      //         borderRadius: BorderRadius.circular(28),
      //       ),
      //     ),
      //     child: const Text(
      //       'Post a Prayer',
      //       style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      //     ),
      //   ),
      // ),
        )
      )
    );
    // Freeze MediaQuery while auth is open — do not re-read live viewInsets
    // (that rebuilds Wall when Sign Up keyboard opens and closes the keypad).
    final frozen = _frozenMediaQueryDuringAuth;
    if (wallIgnoresKeyboard && frozen != null) {
      return MediaQuery(data: frozen, child: page);
    }
    return page;
  }
}

Widget _metaChip({
  required String label,
  required Color brown,
  required bool isDark,
  IconData? leadingIcon,
  String? tooltip,
}) {
  final chip = Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF4A382C) : brown.withOpacity(0.14),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: isDark ? const Color(0xFF6B5344) : brown.withOpacity(0.35),
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leadingIcon != null) ...[
          Icon(
            leadingIcon,
            size: 12,
            color: isDark ? const Color(0xFFF5EDE3) : brown,
          ),
          const SizedBox(width: 4),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isDark ? const Color(0xFFF5EDE3) : brown,
          ),
        ),
      ],
    ),
  );

  if (tooltip == null || tooltip.trim().isEmpty) return chip;
  return Tooltip(message: tooltip, child: chip);
}

class _PrayerCard extends StatefulWidget {
  const _PrayerCard({
    required this.item,
    required this.brown,
    required this.isDark,
    required this.timeLabel,
    required this.displayName,
    this.profileImageUrl,
    required this.isMine,
    required this.onOpen,
    required this.onShare,
    required this.onReport,
    this.isReported = false,
    required this.onBlock,
    this.isBlocked = false,
    this.canBlock = false,
    required this.likeCount,
    required this.liked,
    required this.likeBusy,
    required this.onToggleLike,
    required this.commentCount,
    required this.onEnsureCanComment,
    required this.onEnsureCanPostComment,
    required this.onCommentsChanged,
    this.onProfileTap,
  });

  final PrayerWallItem item;
  final Color brown;
  final bool isDark;
  final String timeLabel;
  final String displayName;
  /// Optional photo URL (API profile_image / cached viewer image).
  final String? profileImageUrl;
  final bool isMine;
  final VoidCallback onOpen;
  final VoidCallback onShare;
  final VoidCallback onReport;
  final bool isReported;
  final VoidCallback onBlock;
  final bool isBlocked;
  final bool canBlock;
  final int likeCount;
  final bool liked;
  final bool likeBusy;
  final VoidCallback onToggleLike;
  final int commentCount;
  final Future<bool> Function() onEnsureCanComment;
  final Future<bool> Function() onEnsureCanPostComment;
  final Future<void> Function() onCommentsChanged;
  /// Additive: tap avatar / name → Prayer Wall user profile.
  final VoidCallback? onProfileTap;

  @override
  State<_PrayerCard> createState() => _PrayerCardState();
}

class _PrayerCardState extends State<_PrayerCard> {
  bool _titleExpanded = false;
  bool _descExpanded = false;
  bool _commentsOpen = false;

  String _avatarInitials(String value) {
    final raw = value.trim().replaceAll(RegExp(r'\s+'), '');
    if (raw.isEmpty) return '?';
    if (raw.length == 1) return raw[0].toUpperCase();
    return '${raw[0].toUpperCase()}${raw[1].toUpperCase()}';
  }

  bool _textOverflows(
    BuildContext context,
    String text, {
    required TextStyle style,
    required int maxLines,
    required double maxWidth,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    return tp.didExceedMaxLines;
  }

  Future<void> _toggleComments() async {
    if (_commentsOpen) {
      setState(() => _commentsOpen = false);
      await widget.onCommentsChanged();
      return;
    }
    final ok = await widget.onEnsureCanComment();
    if (!ok || !mounted) return;
    setState(() => _commentsOpen = true);
  }

  Future<void> _showCardMoreMenu({
    required Color brown,
    required bool isDark,
  }) async {
    const cream = Color(0xFFFFF9F3);
    const ink = Color(0xFF4B3423);
    const muted = Color(0xFF6B4E3D);
    final sheetBg = isDark ? const Color(0xFF2C2118) : cream;
    final titleColor = isDark ? Colors.white : ink;
    final subtitleColor = isDark ? Colors.white70 : muted;

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Material(
              color: sheetBg,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white24
                          : const Color(0xFFD0C4B4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    leading: Icon(
                      widget.isReported
                          ? Icons.flag_rounded
                          : Icons.flag_outlined,
                      color: widget.isReported
                          ? const Color(0xFFC45C3A)
                          : (isDark ? Colors.white : brown),
                    ),
                    title: Text(
                      'Report Prayer',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                    subtitle: Text(
                      'Flag this prayer for review',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    onTap: () => Navigator.of(ctx).pop('report'),
                  ),
                  if (widget.canBlock)
                    ListTile(
                      leading: Icon(
                        widget.isBlocked
                            ? Icons.block_rounded
                            : Icons.block_outlined,
                        color: widget.isBlocked
                            ? const Color(0xFFC45C3A)
                            : (isDark ? Colors.white : brown),
                      ),
                      title: Text(
                        widget.isBlocked ? 'Unblock User' : 'Block User',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      subtitle: Text(
                        widget.isBlocked
                            ? 'Show their prayers on your wall again'
                            : 'Hide prayers from this user',
                        style: TextStyle(color: subtitleColor, fontSize: 12),
                      ),
                      onTap: () => Navigator.of(ctx).pop('block'),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isDark
                              ? const Color(0xFFE8C9A0)
                              : brown,
                          side: BorderSide(
                            color: brown.withValues(alpha: 0.55),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (action == 'report') {
      widget.onReport();
    } else if (action == 'block') {
      widget.onBlock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final brown = widget.brown;
    final isDark = widget.isDark;
    final displayName = widget.displayName;
    final timeLabel = widget.timeLabel;
    final isMine = widget.isMine;
    final likeCount = widget.likeCount;
    final liked = widget.liked;
    final likeBusy = widget.likeBusy;
    final commentCount = widget.commentCount;
    final photoUrl = (widget.profileImageUrl ?? item.profileImage ?? '').trim();
    final hasPhoto = photoUrl.isNotEmpty;

    return InkWell(
      onTap: isMine ? widget.onOpen : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2C2118) : const Color(0xFFFFF6EB),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.25 : 0.08),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
          border: Border.all(
            color: isDark
                ? const Color(0xFF5A4638)
                : const Color(0xFFD4C4B0),
            width: 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  InkWell(
                    onTap: widget.onProfileTap,
                    borderRadius: BorderRadius.circular(24),
                    child: CircleAvatar(
                    radius: 20,
                    backgroundColor: isDark
                        ? const Color(0xFF4A382C)
                        : brown.withOpacity(0.18),
                      backgroundImage:
                          hasPhoto ? NetworkImage(photoUrl) : null,
                      onBackgroundImageError: hasPhoto ? (_, __) {} : null,
                      child: hasPhoto
                          ? null
                          : Text(
                      _avatarInitials(displayName),
                      style: TextStyle(
                        color: isDark ? Colors.white : brown,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          onTap: widget.onProfileTap,
                          child: Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF3D2914),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (timeLabel.isNotEmpty)
                              Text(
                                timeLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? const Color(0xFFE8DDD0)
                                      : const Color(0xFF6B5344),
                                ),
                              ),
                            if (isMine)
                              _metaChip(
                                label: 'You',
                                brown: brown,
                                isDark: isDark,
                              ),
                            _metaChip(
                              label: item.category,
                              brown: brown,
                              isDark: isDark,
                              leadingIcon: Icons.label_outline_rounded,
                              tooltip: 'Prayer category',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: widget.onShare,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.share_outlined,
                        size: 20,
                        color: isDark ? Colors.white : brown,
                      ),
                    ),
                  ),
                  // UI-only: owner sees Edit; others see ⋮ (Report / Block).
                  if (isMine)
                    InkWell(
                      onTap: widget.onOpen,
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.edit_outlined,
                          size: 20,
                          color: isDark ? Colors.white : brown,
                        ),
                      ),
                    )
                  else
                    InkWell(
                      onTap: () => _showCardMoreMenu(
                        brown: brown,
                        isDark: isDark,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.more_vert,
                          size: 22,
                        color: isDark ? Colors.white : brown,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (ctx, constraints) {
                  final titleText =
                      item.title.isNotEmpty ? item.title : item.description;
                  final titleStyle = TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : const Color(0xFF2C2C2C),
                  );
                  final overflow = _textOverflows(
                    context,
                    titleText,
                    style: titleStyle,
                    maxLines: 3,
                    maxWidth: constraints.maxWidth,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titleText,
                        maxLines: _titleExpanded ? null : 3,
                        overflow: _titleExpanded
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                      if (overflow)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 30),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => setState(
                              () => _titleExpanded = !_titleExpanded,
                            ),
                            child: Text(
                              _titleExpanded ? 'Show less' : 'Read more',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFFE8C9A0)
                                    : brown,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (item.title.isNotEmpty) ...[
                const SizedBox(height: 6),
                LayoutBuilder(
                  builder: (ctx, constraints) {
                    final myWords =
                        PrayerDualDescription.myWords(item.description);
                    final aiPrayer =
                        PrayerDualDescription.aiPrayer(item.description);
                    final isDual = myWords != null && aiPrayer != null;

                    if (isDual) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'My Words',
                                      style: TextStyle(
                              fontFamily: 'Georgia',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? const Color(0xFFE8C9A0)
                                  : brown,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            myWords,
                            maxLines: _descExpanded ? null : 3,
                            overflow: _descExpanded
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                                          style: TextStyle(
                              fontFamily: 'Georgia',
                              fontStyle: FontStyle.italic,
                              fontSize: 13,
                              height: 1.35,
                              color: isDark
                                  ? const Color(0xFFE8DDD0)
                                  : const Color(0xFF4A4A4A),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Prayer Created for You',
                            style: TextStyle(
                              fontFamily: 'Georgia',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? const Color(0xFFE8C9A0)
                                  : brown,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            aiPrayer,
                            maxLines: _descExpanded ? null : 4,
                            overflow: _descExpanded
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Georgia',
                              fontSize: 12.5,
                              height: 1.4,
                              color: isDark
                                  ? const Color(0xFFE8DDD0)
                                  : const Color(0xFF4A4A4A),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 30),
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => setState(
                                () => _descExpanded = !_descExpanded,
                              ),
                            child: Text(
                                _descExpanded ? 'Show less' : 'Read more',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFFE8C9A0)
                                    : brown,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                    }

                    final descStyle = TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: isDark
                          ? const Color(0xFFE8DDD0)
                          : const Color(0xFF4A4A4A),
                    );
                    final overflow = _textOverflows(
                      context,
                      item.description,
                      style: descStyle,
                      maxLines: 4,
                      maxWidth: constraints.maxWidth,
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.description,
                          maxLines: _descExpanded ? null : 4,
                          overflow: _descExpanded
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: descStyle,
                        ),
                        if (overflow)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 30),
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => setState(
                                () => _descExpanded = !_descExpanded,
                              ),
                                      child: Text(
                                _descExpanded ? 'Show less' : 'Read more',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? const Color(0xFFE8C9A0)
                                      : brown,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Material(
                      color: isDark
                          ? const Color(0xFF3D2E24)
                          : const Color(0xFFF0E4D4),
                      borderRadius: BorderRadius.circular(24),
                      child: InkWell(
                        onTap: likeBusy ? null : widget.onToggleLike,
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (likeBusy)
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: isDark
                                        ? const Color(0xFFF5EDE3)
                                        : brown,
                                  ),
                                )
                              else
                                Icon(
                                  liked
                                      ? Icons.volunteer_activism
                                      : Icons.volunteer_activism_outlined,
                                  color: liked
                                      ? brown
                                      : (isDark
                                          ? const Color(0xFFF5EDE3)
                                          : brown),
                                  size: 20,
                                ),
                              const SizedBox(width: 8),
                              Text(
                                '$likeCount',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? Colors.white : brown,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Prayed',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  color: isDark ? Colors.white : brown,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Material(
                      color: isDark
                          ? const Color(0xFF3D2E24)
                          : const Color(0xFFF0E4D4),
                      borderRadius: BorderRadius.circular(24),
                      child: InkWell(
                        onTap: _toggleComments,
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.chat_bubble_outline,
                                color: isDark ? Colors.white : brown,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '$commentCount',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? Colors.white : brown,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_commentsOpen)
                PrayerWallCommentsSheet(
                  key: ValueKey('comments_${item.id}'),
                  prayerId: item.id,
                  titlePreview:
                      item.title.isNotEmpty ? item.title : item.description,
                  embedded: true,
                  onEnsureCanPost: widget.onEnsureCanPostComment,
                  onChanged: () {
                    widget.onCommentsChanged();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Additive UI: full prayer detail (Hotspot / Waiting tap) — referral layout.
class _QueuePrayerDetailScreen extends StatefulWidget {
  const _QueuePrayerDetailScreen({
    required this.item,
    required this.fromHotspot,
    required this.displayName,
    required this.timeLabel,
    this.profileImageUrl,
    required this.likeCountOf,
    required this.likedOf,
    required this.likeBusyOf,
    required this.commentCountOf,
    required this.onToggleLike,
    required this.onOpenComments,
    required this.onShare,
    required this.onMore,
    required this.isMine,
    this.onDeleteOwn,
    this.onProfileTap,
  });

  final PrayerWallItem item;
  final bool fromHotspot;
  final String displayName;
  final String timeLabel;
  final String? profileImageUrl;
  final int Function() likeCountOf;
  final bool Function() likedOf;
  final bool Function() likeBusyOf;
  final int Function() commentCountOf;
  final Future<void> Function() onToggleLike;
  final Future<void> Function() onOpenComments;
  final VoidCallback onShare;
  final Future<void> Function() onMore;
  final bool isMine;
  final Future<bool> Function()? onDeleteOwn;
  final VoidCallback? onProfileTap;

  @override
  State<_QueuePrayerDetailScreen> createState() =>
      _QueuePrayerDetailScreenState();
}

class _QueuePrayerDetailScreenState extends State<_QueuePrayerDetailScreen>
    with SingleTickerProviderStateMixin {
  static const _brown = Color(0xFF5C4033);
  static const _ink = Color(0xFF3D2914);
  static const _muted = Color(0xFF6B5344);
  static const _cream = Color(0xFFF5EFE4);

  bool _moreBusy = false;
  late final AnimationController _prayFloat;

  @override
  void initState() {
    super.initState();
    _prayFloat = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
  }

  @override
  void dispose() {
    _prayFloat.dispose();
    super.dispose();
  }

  Widget _prayIconImage({required bool filled}) {
    return _PrayHandsMark(filled: filled, size: 40);
  }

  String get _chosenTitle {
    final t = widget.item.title.trim();
    if (t.isNotEmpty) return t;
    final ai = PrayerDualDescription.aiPrayer(widget.item.description);
    if (ai != null && ai.trim().isNotEmpty) return ai.trim();
    return widget.item.description.trim();
  }

  String? get _myWords => PrayerDualDescription.myWords(widget.item.description);

  String? get _aiPrayer => PrayerDualDescription.aiPrayer(widget.item.description);

  String get _plainBody {
    if (PrayerDualDescription.isDual(widget.item.description)) return '';
    return widget.item.description.trim();
  }

  String _formatCount(int n) {
    if (n >= 1000000) {
      return '${(n / 1000000).toStringAsFixed(n % 1000000 == 0 ? 0 : 1)}M';
    }
    if (n >= 1000) {
      final v = n / 1000.0;
      return '${v.toStringAsFixed(v >= 10 || n % 1000 == 0 ? 0 : 1)}K';
    }
    return '$n';
  }

  Widget _bottomAction({
    IconData? icon,
    Widget? iconChild,
    required String label,
    String? count,
    required VoidCallback? onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 40,
                child: Center(
                  child: iconChild ??
                      Icon(icon ?? Icons.circle, color: _brown, size: 22),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(
                height: 14,
                child: count == null
                    ? null
                    : Text(
                        count,
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionCard({
    required String heading,
    required Widget body,
    Widget? leading,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _brown.withValues(alpha: 0.35), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (leading != null) ...[leading, const SizedBox(width: 6)],
              Text(
                heading,
                style: const TextStyle(
                  fontFamily: 'Georgia',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          body,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photo = (widget.profileImageUrl ?? '').trim();
    final name = widget.displayName;
    final myWords = _myWords?.trim();
    final ai = _aiPrayer?.trim();
    final plain = _plainBody;
    final liked = widget.likedOf();
    final likeBusy = widget.likeBusyOf();
    final likeCount = widget.likeCountOf();
    final commentCount = widget.commentCountOf();
    final category = widget.item.category.trim();
    final isDark =
        Provider.of<ThemeProvider>(context).themeMode == ThemeMode.dark;
    final onBg = isDark ? const Color(0xFFF5EFE4) : _ink;
    final onBgBrown = isDark ? const Color(0xFFE8D4B8) : _brown;
    final onBgMuted = isDark ? const Color(0xFFD8C8B4) : _muted;

    return Scaffold(
      backgroundColor: _cream,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          image: DecorationImage(
            image: AssetImage(Images.bgImage(context)),
            fit: BoxFit.cover,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.arrow_back_ios, color: onBgBrown),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        'Prayer Detail',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Georgia',
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: onBg,
                        ),
                      ),
                    ),
                    // Report is for other users' prayers only.
                    if (widget.isMine)
                      const SizedBox(width: 48)
                    else
                      IconButton(
                        icon: Icon(Icons.more_horiz, color: onBgBrown),
                        onPressed: () async {
                          // iPad: ignore repeat taps while the sheet opens.
                          if (_moreBusy) return;
                          _moreBusy = isTabletLayout(context);
                          try {
                            await widget.onMore();
                          } finally {
                            _moreBusy = false;
                          }
                          if (mounted) setState(() {});
                        },
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        GestureDetector(
                          onTap: widget.onProfileTap,
                          child: CircleAvatar(
                            radius: 22,
                            backgroundColor: isDark
                                ? const Color(0xFF4A382C)
                                : const Color(0xFFE7D3C4),
                            backgroundImage:
                                photo.isNotEmpty ? NetworkImage(photo) : null,
                            onBackgroundImageError:
                                photo.isNotEmpty ? (_, __) {} : null,
                            child: photo.isNotEmpty
                                ? null
                                : Text(
                                    name.trim().isEmpty
                                        ? '?'
                                        : name.trim()[0].toUpperCase(),
                                    style: TextStyle(
                                      color: onBgBrown,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GestureDetector(
                            onTap: widget.onProfileTap,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.isMine ? 'You' : name,
                                  style: TextStyle(
                                    fontFamily: 'Georgia',
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: onBg,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        widget.timeLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: onBgMuted,
                                        ),
                                      ),
                                    ),
                                    if (category.isNotEmpty) ...[
                                      Text(
                                        '  •  ',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: onBgMuted,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF4A382C)
                                              : const Color(0xFFF3EBE0),
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Text(
                                          category,
                                          style: TextStyle(
                                            color: onBgBrown,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _chosenTitle,
                      style: TextStyle(
                        fontFamily: 'Georgia',
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: onBg,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if ((myWords != null && myWords.isNotEmpty) ||
                        (ai != null && ai.isNotEmpty) ||
                        plain.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF2C2118)
                              : Colors.white.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (myWords != null && myWords.isNotEmpty) ...[
                              Row(
                                children: [
                                  Icon(
                                    Icons.description_outlined,
                                    size: 16,
                                    color: onBgMuted,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Original Request',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: onBg,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '(Your words)',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: onBgMuted,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Text(
                                '"$myWords"',
                                style: TextStyle(
                                  fontSize: 16,
                                  height: 1.55,
                                  fontStyle: FontStyle.italic,
                                  color: onBg,
                                ),
                              ),
                            ],
                            if (myWords != null &&
                                myWords.isNotEmpty &&
                                ((ai != null && ai.isNotEmpty) ||
                                    plain.isNotEmpty)) ...[
                              const SizedBox(height: 20),
                              Row(
                                children: [
                                  Expanded(
                                    child: Divider(
                                      color: onBgBrown.withValues(alpha: 0.35),
                                      thickness: 1,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10),
                                    child: Icon(
                                      Icons.menu_book_outlined,
                                      size: 18,
                                      color: onBgBrown,
                                    ),
                                  ),
                                  Expanded(
                                    child: Divider(
                                      color: onBgBrown.withValues(alpha: 0.35),
                                      thickness: 1,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                            ],
                            if ((ai != null && ai.isNotEmpty) ||
                                (plain.isNotEmpty &&
                                    (myWords == null || myWords.isEmpty ||
                                        ai == null ||
                                        ai.isEmpty))) ...[
                              Row(
                                children: [
                                  Text(
                                    'Prayer',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: onBg,
                                    ),
                                  ),
                                  if (ai != null && ai.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      '(Enhanced with AI)',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: onBgMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                (ai != null && ai.isNotEmpty) ? ai : plain,
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.65,
                                  color: isDark
                                      ? const Color(0xFFD5CBE0)
                                      : const Color(0xFF5C5670),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.72),
                  border: Border(
                    top: BorderSide(color: _brown.withValues(alpha: 0.15)),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                clipBehavior: Clip.none,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _bottomAction(
                      iconChild: SizedBox(
                        width: 40,
                        height: 40,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            _prayIconImage(filled: liked),
                            AnimatedBuilder(
                              animation: _prayFloat,
                              builder: (_, __) {
                                final t = _prayFloat.value;
                                if (t == 0) return const SizedBox.shrink();
                                final travel = Curves.easeOut.transform(t);
                                return IgnorePointer(
                                  child: Transform.translate(
                                    offset: Offset(0, -56 * travel),
                                    child: Opacity(
                                      opacity: (1 - travel).clamp(0.0, 1.0),
                                      child: Transform.scale(
                                        scale: 1 + (0.4 * travel),
                                        child: _prayIconImage(filled: true),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      label: 'Pray',
                      count: _formatCount(likeCount),
                      onTap: likeBusy
                          ? null
                          : () async {
                              _prayFloat.forward(from: 0);
                              await widget.onToggleLike();
                              if (mounted) setState(() {});
                            },
                    ),
                    _bottomAction(
                      icon: Icons.chat_bubble_outline,
                      label: 'Comments',
                      count: _formatCount(commentCount),
                      onTap: () async {
                        await widget.onOpenComments();
                        if (mounted) setState(() {});
                      },
                    ),
                    _bottomAction(
                      icon: Icons.ios_share_outlined,
                      label: 'Share',
                      onTap: widget.onShare,
                    ),
                    if (widget.isMine)
                      _bottomAction(
                        icon: Icons.delete_outline,
                        label: 'Delete',
                        onTap: widget.onDeleteOwn == null
                            ? null
                            : () async {
                                final deleted = await widget.onDeleteOwn!();
                                if (deleted && mounted) {
                                  Navigator.of(context).pop();
                                }
                              },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
        );
  }
}

class _PrayHandsMark extends StatelessWidget {
  const _PrayHandsMark({
    required this.filled,
    this.size = 22,
    this.emptyColor = const Color(0xFF5C4033),
  });

  final bool filled;
  final double size;
  final Color emptyColor;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'assets/prayer_wall/prayer_shared_hands.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
    if (filled) return image;
    return Opacity(
      opacity: 0.4,
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(emptyColor, BlendMode.srcIn),
        child: image,
      ),
    );
  }
}

class _PrayHandsFloater extends StatefulWidget {
  const _PrayHandsFloater({
    super.key,
    required this.filled,
    required this.size,
    required this.emptyColor,
  });

  final bool filled;
  final double size;
  final Color emptyColor;

  @override
  State<_PrayHandsFloater> createState() => _PrayHandsFloaterState();
}

class _PrayHandsFloaterState extends State<_PrayHandsFloater>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float;

  @override
  void initState() {
    super.initState();
    _float = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  void play() {
    if (!mounted) return;
    _float.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          _PrayHandsMark(
            filled: widget.filled,
            size: widget.size,
            emptyColor: widget.emptyColor,
          ),
          AnimatedBuilder(
            animation: _float,
            builder: (_, __) {
              final t = _float.value;
              if (t == 0) return const SizedBox.shrink();
              final travel = Curves.easeOut.transform(t);
              return IgnorePointer(
                child: Transform.translate(
                  offset: Offset(0, -48 * travel),
                  child: Opacity(
                    opacity: (1 - travel).clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 1 + (0.4 * travel),
                      child: _PrayHandsMark(
                        filled: true,
                        size: widget.size,
                        emptyColor: widget.emptyColor,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}











