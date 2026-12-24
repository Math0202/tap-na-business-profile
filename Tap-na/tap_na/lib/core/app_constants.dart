import 'package:flutter/material.dart';

class AppConstants {
  static const String appName = 'Tap Na';
  static const String baseUrl = 'https://tapnam.com';
  static const String appPublicOrigin = 'https://app.tapnam.com';
  static const String loginUrl = '$baseUrl/login';
  static const String profileUrl = '$baseUrl/profile';
  static const String venueUrl = '$baseUrl/venue';
  static const String supportUrl = '$baseUrl/support';
  static const String privacyUrl = '$baseUrl/privacy';
  static const String deleteAccountUrl = '$baseUrl/delete-account';

  static const String profileApiEndpoint = '$baseUrl/api/app/me';
  static const String profileApiFallbackEndpoint = '$baseUrl/api/me';

  static const String appGroupId = 'group.tapna.app';
  static const String widgetName = 'TapNaCardWidget';
  static const String widgetQrName = 'TapNaQrWidget';
  static const String widgetCardName = 'TapNaCardWidget';
  static const List<String> androidWidgetNames = [
    widgetQrName,
    widgetCardName,
  ];
  static const String androidApplicationId = 'com.tapna.app';
  /// Home-screen widget deep link that opens the in-app scanner.
  static const String widgetScanUri = 'tapna://scan';

  static const Color cream = Color(0xFFF4F1EA);
  static const Color mint = Color(0xFF5FDFC2);
  static const Color ink = Color(0xFF1A1A1A);
  static const Color bg = Color(0xFF121212);
  static const Color bgElevated = Color(0xFF1A1A1A);
  static const Color card = Color(0xFF2A2A2A);
  static const Color border = Color(0xFF3A3A3A);
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color textMuted = Color(0xFF71717A);
  static const Color btnSecondary = Color(0xFF3F3F46);

  static const Color lightBg = Color(0xFFE4E4E7);
  static const Color lightBgElevated = Color(0xFFF4F4F5);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFD4D4D8);
  static const Color lightText = Color(0xFF111111);
  static const Color lightTextSecondary = Color(0xFF52525B);
  static const Color lightTextMuted = Color(0xFF3F3F46);
  static const Color lightBtnSecondary = Color(0xFFD4D4D8);
  static const String logoUrl = '$baseUrl/tap-na_logo.png';

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color backgroundColor(BuildContext context) =>
      isDark(context) ? bg : lightBg;

  static Color elevatedColor(BuildContext context) =>
      isDark(context) ? bgElevated : lightBgElevated;

  static Color cardColor(BuildContext context) =>
      isDark(context) ? card : lightCard;

  static Color borderColor(BuildContext context) =>
      isDark(context) ? border : lightBorder;

  static Color avatarBorderColor(BuildContext context) =>
      isDark(context) ? bg : lightBg;

  static Color textColor(BuildContext context) =>
      isDark(context) ? Colors.white : lightText;

  static Color textSecondaryColor(BuildContext context) =>
      isDark(context) ? textSecondary : lightTextSecondary;

  static Color textMutedColor(BuildContext context) =>
      isDark(context) ? textMuted : lightTextMuted;

  static Color btnSecondaryColor(BuildContext context) =>
      isDark(context) ? btnSecondary : lightBtnSecondary;

  static String ownerHomeUrl({required bool isVenue}) =>
      isVenue ? venueUrl : profileUrl;
}
