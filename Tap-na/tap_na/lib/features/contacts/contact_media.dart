import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'saved_contact.dart';

bool isRasterImageUrl(String? url) {
  final value = (url ?? '').trim();
  if (value.isEmpty) return false;
  final lower = value.toLowerCase();
  if (lower.startsWith('r2://')) return false;
  if (lower.contains('.svg') || lower.contains('image/svg')) return false;
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasScheme) return false;
  return uri.scheme == 'http' || uri.scheme == 'https';
}

String? rasterUrl(String? url) {
  return isRasterImageUrl(url) ? url!.trim() : null;
}

String? contactAvatarUrl(SavedContact contact) {
  return rasterUrl(contact.photoUrl) ?? rasterUrl(contact.logoUrl);
}

bool contactHasPhoto(SavedContact contact) {
  final path = contact.photoPath;
  if (path != null && File(path).existsSync()) return true;
  return rasterUrl(contact.photoUrl) != null;
}

bool contactUsesLogoAsAvatar(SavedContact contact) {
  if (contactHasPhoto(contact)) return false;
  return contactLogoProvider(contact) != null;
}

Color contactLogoPlateColor(BuildContext context) {
  return AppConstants.isDark(context)
      ? AppConstants.btnSecondaryColor(context)
      : const Color(0xFFF4F4F5);
}

/// Circle plate with the logo fully fitted inside (square logos stay uncropped).
/// Inset keeps the logo's bounding box inside the circle diameter (~1/√2).
Widget contactLogoCircle({
  required BuildContext context,
  required ImageProvider image,
  required double size,
  double insetFraction = 0.16,
  Color? borderColor,
  double borderWidth = 0,
}) {
  final inset = size * insetFraction;
  final inner = size - inset * 2;
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: contactLogoPlateColor(context),
      border: borderWidth > 0 && borderColor != null
          ? Border.all(color: borderColor, width: borderWidth)
          : null,
    ),
    clipBehavior: Clip.antiAlias,
    alignment: Alignment.center,
    child: Padding(
      padding: EdgeInsets.all(inset),
      child: SizedBox(
        width: inner,
        height: inner,
        child: Image(
          image: image,
          fit: BoxFit.contain,
          alignment: Alignment.center,
          filterQuality: FilterQuality.medium,
        ),
      ),
    ),
  );
}

ImageProvider? contactAvatarProvider(SavedContact contact) {
  final path = contact.photoPath;
  if (path != null && File(path).existsSync()) return FileImage(File(path));
  final photo = rasterUrl(contact.photoUrl);
  if (photo != null) return NetworkImage(photo);
  return contactLogoProvider(contact);
}

ImageProvider? contactBannerProvider(SavedContact contact) {
  final path = contact.bannerPath;
  if (path != null && File(path).existsSync()) return FileImage(File(path));
  final banner = rasterUrl(contact.bannerUrl);
  if (banner != null) return NetworkImage(banner);
  return null;
}

ImageProvider? contactLogoProvider(SavedContact contact) {
  final path = contact.logoPath;
  if (path != null && File(path).existsSync()) return FileImage(File(path));
  final logo = rasterUrl(contact.logoUrl);
  if (logo != null) return NetworkImage(logo);
  return null;
}

Widget networkImageSafe({
  required String? url,
  required BoxFit fit,
  double? width,
  double? height,
  Widget? fallback,
}) {
  final safe = rasterUrl(url);
  if (safe == null) {
    return fallback ?? const SizedBox.shrink();
  }
  return Image.network(
    safe,
    width: width,
    height: height,
    fit: fit,
    errorBuilder: (_, _, _) => fallback ?? const SizedBox.shrink(),
  );
}
