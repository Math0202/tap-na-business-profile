import 'dart:async';

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/profile_api_service.dart';
import '../../core/services/profile_cache_service.dart';
import '../../core/services/session_service.dart';
import '../../core/services/deep_link_service.dart';
import '../../core/services/lock_screen_qr_service.dart';
import '../../core/services/posthog_analytics.dart';
import '../../core/services/widget_sync_service.dart';
import '../contacts/contact_store.dart';
import '../contacts/lead_exchange.dart';
import '../events/badge_open_page.dart';
import '../events/events_api.dart';
import '../notes/note_store.dart';
import '../notes/note_sync.dart';
import '../shell/app_shell.dart';
import 'app_signup_page.dart';
import 'interests_onboarding_page.dart';
import 'web_login_shell.dart';

class SessionGate extends StatefulWidget {
  const SessionGate({super.key});

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  final SessionService _sessionService = SessionService();
  final ConnectivityService _connectivityService = ConnectivityService();
  final ProfileCacheService _cacheService = ProfileCacheService();
  final ProfileApiService _profileApiService = ProfileApiService();
  final WidgetSyncService _widgetSync = WidgetSyncService();
  final WebViewControllerHandle _webHandle = WebViewControllerHandle();

  StreamSubscription<bool>? _connectivitySub;
  StreamSubscription<Uri?>? _widgetClickSub;
  StreamSubscription<Uri>? _linkSub;
  bool _ready = false;
  bool _loggedIn = false;
  bool _online = false;
  bool _handlingToken = false;
  bool _showAppSignup = false;
  bool _needsInterests = false;
  bool _freshLoginRequired = false;
  ProfileData? _cachedProfile;
  String? _errorMessage;
  String? _pendingBadgeSlug;
  String? _pendingExchangeSlug;
  int _initialTab = 0;
  int _openTabToken = 0;
  int? _openTab;

  @override
  void initState() {
    super.initState();
    _bootstrap();
    _listenWidgetLaunches();
    _listenDeepLinks();
    _connectivitySub = _connectivityService.onStatusChanged.listen((online) {
      if (!mounted) return;
      setState(() => _online = online);
      if (online && _loggedIn) {
        _refreshProfile();
        NoteSync.instance.flush(retryErrors: true);
      }
    });
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _widgetClickSub?.cancel();
    _linkSub?.cancel();
    super.dispose();
  }

  Future<void> _listenDeepLinks() async {
    await DeepLinkService.instance.start();
    try {
      final initial = await DeepLinkService.instance.initialLink();
      _handleDeepLink(initial);
    } catch (_) {}
    _linkSub = DeepLinkService.instance.stream.listen(_handleDeepLink);
  }

  void _handleDeepLink(Uri? uri) {
    if (uri == null) return;
    final tab = DeepLinkService.shellTabFrom(uri);
    if (tab != null) {
      _openShellTab(tab, fromLaunch: !_loggedIn);
      return;
    }
    final exchangeSlug = DeepLinkService.exchangeSlugFrom(uri);
    if (exchangeSlug != null && exchangeSlug.isNotEmpty) {
      _pendingExchangeSlug = exchangeSlug;
      if (_loggedIn && _cachedProfile != null && !_needsInterests) {
        _openPendingExchange();
      }
      return;
    }
    final slug = DeepLinkService.badgeSlugFrom(uri);
    if (slug == null || slug.isEmpty) return;
    _pendingBadgeSlug = slug;
    if (_loggedIn && _cachedProfile != null && !_needsInterests) {
      _openPendingBadge();
    }
  }

  void _openPendingBadge() {
    final slug = _pendingBadgeSlug;
    if (slug == null || slug.isEmpty) return;
    _pendingBadgeSlug = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => BadgeOpenPage(slug: slug)),
      );
    });
  }

  void _openPendingExchange() {
    final slug = _pendingExchangeSlug;
    if (slug == null || slug.isEmpty) return;
    _pendingExchangeSlug = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final channel = slug.length == 6 ? 'nfc' : 'qr';
      openLeadExchange(context, slug, channel: channel);
    });
  }

  Future<void> _listenWidgetLaunches() async {
    try {
      final initial = await HomeWidget.initiallyLaunchedFromHomeWidget();
      _handleWidgetUri(initial, fromLaunch: true);
    } catch (_) {}
    try {
      _widgetClickSub = HomeWidget.widgetClicked.listen((uri) {
        _handleWidgetUri(uri, fromLaunch: false);
      });
    } catch (_) {}
  }

  void _handleWidgetUri(Uri? uri, {required bool fromLaunch}) {
    if (uri == null) return;
    final raw = uri.toString().toLowerCase();
    final isScan =
        uri.host == 'scan' ||
        uri.pathSegments.contains('scan') ||
        raw.contains('://scan');
    if (!isScan) return;
    _openShellTab(1, fromLaunch: fromLaunch);
  }

  void _openShellTab(int tab, {required bool fromLaunch}) {
    if (!mounted) {
      _initialTab = tab;
      return;
    }
    setState(() {
      if (fromLaunch && !_loggedIn) {
        _initialTab = tab;
      }
      _openTab = tab;
      _openTabToken++;
      if (fromLaunch) _initialTab = tab;
    });
  }

  Future<void> _bootstrap() async {
    var hasSession = false;
    var online = true;
    ProfileData? cached;
    try {
      hasSession = await _sessionService.hasActiveSession();
    } catch (_) {}
    try {
      cached = await _cacheService.getCachedProfile();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _loggedIn = hasSession;
      _cachedProfile = cached;
      _ready = true;
    });
    if (hasSession && cached != null && !_needsInterests) {
      _openPendingBadge();
      _openPendingExchange();
    }

    try {
      await _widgetSync.configure();
    } catch (_) {}
    try {
      online = await _connectivityService.hasConnection();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _online = online;
        if (hasSession && !online) {
          _errorMessage = 'Offline – view only';
        }
      });
    }

    if (cached != null) {
      await _bindTenant(cached);
      await PosthogAnalytics.identifyOwner(cached);
      await _widgetSync.sync(cached);
    }
    if (hasSession && cached != null) {
      await LockScreenQrService.instance.showIfEnabled(cached);
    } else {
      await LockScreenQrService.instance.hide();
    }
    if (hasSession && online) {
      await _refreshProfile(loadHomeIfLogin: true);
      NoteSync.instance.watch();
      await _maybeShowInterests();
    } else if (hasSession) {
      NoteSync.instance.watch();
    }
    if (_loggedIn && _cachedProfile != null) {
      _openPendingBadge();
      _openPendingExchange();
    }
  }

  Future<void> _maybeShowInterests() async {
    if (!await _sessionService.shouldShowInterestsOnboarding()) return;
    try {
      final data = await EventsApi().interests();
      if (data.interests.isNotEmpty) {
        await _sessionService.markInterestsOnboardingSeen();
        return;
      }
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _needsInterests = true);
  }

  Future<void> _refreshProfile({bool loadHomeIfLogin = false}) async {
    final token = await _sessionService.accessToken;
    final result = await _profileApiService.fetchProfile(token: token);
    if (result.unauthorized) {
      await _logout(fromExpiredSession: true);
      return;
    }
    if (result.profile != null) {
      await _adoptProfile(result.profile!);
    } else if (_cachedProfile != null && mounted) {
      setState(() {
        _errorMessage = _online
            ? 'Could not refresh profile. Showing saved details.'
            : 'Offline – view only';
      });
    }
  }

  Future<void> _onTokenCaptured(String token) async {
    if (_handlingToken) return;
    _handlingToken = true;
    _freshLoginRequired = false;
    await _sessionService.storeSession(accessToken: token);
    if (!mounted) return;
    setState(() => _loggedIn = true);
    NoteSync.instance.watch();

    final result = await _profileApiService.fetchProfile(token: token);
    if (result.unauthorized) {
      _handlingToken = false;
      await _logout(fromExpiredSession: true);
      return;
    }
    if (result.profile != null) {
      await _adoptProfile(result.profile!, hideSignup: true);
    }
    await _maybeShowInterests();
    _handlingToken = false;
    _openPendingBadge();
    _openPendingExchange();
  }

  Future<void> _logout({bool fromExpiredSession = false}) async {
    _freshLoginRequired = true;
    _handlingToken = false;
    await clearWebCookies();
    final controller = _webHandle.controller;
    if (controller != null) {
      await clearWebSession(controller);
    }
    await _sessionService.clearSession();
    await _cacheService.clearCache();
    await _widgetSync.clear();
    await LockScreenQrService.instance.hide();
    await PosthogAnalytics.reset();
    await _bindTenant(null);
    if (!mounted) return;
    setState(() {
      _loggedIn = false;
      _cachedProfile = null;
      _needsInterests = false;
      _showAppSignup = false;
      _errorMessage = fromExpiredSession
          ? 'Your session expired. Please log in.'
          : null;
    });
  }

  Future<void> _bindTenant(ProfileData? profile) async {
    final id = profile?.profileId ?? '';
    await ContactStore.instance.bindProfile(id);
    await NoteStore.instance.bindProfile(id);
  }

  Future<void> _adoptProfile(
    ProfileData profile, {
    bool hideSignup = false,
  }) async {
    final previousId = _cachedProfile?.profileId ?? '';
    final nextId = profile.profileId;
    if (previousId.isNotEmpty && nextId.isNotEmpty && previousId != nextId) {
      await LockScreenQrService.instance.hide();
      await _widgetSync.clear();
      await _cacheService.clearCache();
    }
    await _bindTenant(profile);
    await PosthogAnalytics.identifyOwner(profile);
    final saved = await _cacheService.saveProfile(profile);
    await _widgetSync.sync(saved);
    await LockScreenQrService.instance.showIfEnabled(saved);
    if (!mounted) return;
    setState(() {
      _cachedProfile = saved;
      _errorMessage = null;
      if (hideSignup) _showAppSignup = false;
    });
  }

  Future<void> _onUrlChanged(String url) async {
    if (url.startsWith(AppConstants.baseUrl)) {
      await _sessionService.saveLastUrl(url);
    }
  }

  bool get _showConnectOnly => _ready && !_loggedIn && !_online;

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return Scaffold(
        backgroundColor: AppConstants.backgroundColor(context),
        body: const SizedBox.expand(),
      );
    }

    if (_showConnectOnly) {
      return const _ConnectToLoginScreen();
    }

    if (_loggedIn && _needsInterests && _cachedProfile != null) {
      return InterestsOnboardingPage(
        onDone: () async {
          await _sessionService.markInterestsOnboardingSeen();
          if (!mounted) return;
          setState(() => _needsInterests = false);
          _openPendingBadge();
          _openPendingExchange();
        },
      );
    }

    if (_loggedIn && _cachedProfile != null) {
      return AppShell(
        key: ValueKey(_cachedProfile!.profileId),
        profile: _cachedProfile!,
        onLogout: _logout,
        errorMessage: _errorMessage,
        offline: !_online,
        initialTab: _initialTab,
        openTabToken: _openTabToken,
        openTab: _openTab,
        onProfileUpdated: (profile) {
          setState(() {
            _cachedProfile = profile;
            _errorMessage = null;
          });
          unawaited(() async {
            await _widgetSync.sync(profile);
            await LockScreenQrService.instance.refresh(profile);
          }());
        },
      );
    }

    if (_loggedIn) {
      return Scaffold(
        backgroundColor: AppConstants.backgroundColor(context),
        body: const SizedBox.expand(),
      );
    }

    if (_showAppSignup) {
      return AppSignupPage(
        onSignedUp: _onTokenCaptured,
        onCancel: () => setState(() => _showAppSignup = false),
      );
    }

    return Stack(
      children: [
        WebLoginShell(
          key: const ValueKey('tapna-login-webview'),
          initialUrl: AppConstants.loginUrl,
          showAppBar: false,
          enableTokenCapture: true,
          clearExistingSession: _freshLoginRequired,
          controllerHandle: _webHandle,
          onTokenCaptured: _onTokenCaptured,
          onLogout: _logout,
          onUrlChanged: _onUrlChanged,
          onAppSignup: () => setState(() => _showAppSignup = true),
        ),
      ],
    );
  }
}

class _ConnectToLoginScreen extends StatelessWidget {
  const _ConnectToLoginScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off, color: AppConstants.mint, size: 48),
              const SizedBox(height: 16),
              Text(
                'Connect to log in',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppConstants.textColor(context),
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Tap Na needs a network connection the first time you sign in.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppConstants.textSecondaryColor(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
