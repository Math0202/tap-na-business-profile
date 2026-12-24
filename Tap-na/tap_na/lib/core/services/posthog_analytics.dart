import 'package:flutter/foundation.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import '../models/profile_data.dart';

/// Connects the Tap Na app to the dedicated PostHog project.
class PosthogAnalytics {
  PosthogAnalytics._();

  static const String projectToken = String.fromEnvironment(
    'POSTHOG_PROJECT_TOKEN',
    defaultValue: 'phc_ma9duz6PbLy2FaHDyfkzk8ah9VyCzS2J4BneR3heMskn',
  );
  static const String host = String.fromEnvironment(
    'POSTHOG_HOST',
    defaultValue: 'https://us.i.posthog.com',
  );
  static const String projectId = String.fromEnvironment(
    'POSTHOG_PROJECT_ID',
    defaultValue: '843349',
  );

  static bool _started = false;

  static Future<void> start() async {
    if (_started) return;
    if (projectToken.isEmpty || !projectToken.startsWith('phc_')) {
      const message =
          'POSTHOG_PROJECT_TOKEN variable required by PostHog is missing or un-configured, this causes events to be silently missed. This error stops appearing once POSTHOG_PROJECT_TOKEN is configured';
      if (kDebugMode) {
        throw StateError(message);
      }
      return;
    }

    try {
      final config = PostHogConfig(projectToken);
      config.host = host;
      config.debug = kDebugMode;
      config.captureApplicationLifecycleEvents = true;
      config.capturePushNotificationSubscriptions = false;
      config.capturePushNotificationOpened = false;
      config.sessionReplay = true;
      config.sessionReplayConfig.maskAllTexts = false;
      config.sessionReplayConfig.maskAllImages = false;
      config.errorTrackingConfig.captureFlutterErrors = true;
      config.errorTrackingConfig.capturePlatformDispatcherErrors = true;
      config.errorTrackingConfig.captureNativeCrashes = true;
      await Posthog().setup(config);
      await Posthog().register('app', 'tap_na');
      await Posthog().register('posthog_project_id', projectId);
      _started = true;
      await Posthog().capture(
        eventName: 'app opened',
        properties: {'source': 'flutter'},
      );
      await Posthog().flush();
    } catch (error, stack) {
      debugPrint('PostHog setup failed: $error\n$stack');
    }
  }

  static Future<void> identifyOwner(ProfileData profile) async {
    if (!_started) return;
    final id = profile.profileId.trim();
    if (id.isEmpty) return;
    try {
      await Posthog().identify(
        userId: id,
        userProperties: {
          'audience': 'owner',
          'card_type': profile.cardType,
        },
      );
    } catch (_) {}
  }

  static Future<void> reset() async {
    if (!_started) return;
    try {
      await Posthog().reset();
    } catch (_) {}
  }
}
