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

/// Circular plate that always contains the logo — including square marks.
/// Logo is scaled into the circle's inscribed square, then hard-clipped oval.
Widget contactLogoCircle({
  required BuildContext context,
  required ImageProvider image,
  required double size,
  Color? borderColor,
  double borderWidth = 0,
}) {
  final plate = contactLogoPlateColor(context);
  // Side of the largest square that fits inside a circle of diameter [size].
  final inscribed = size / 1.41421356237;
  return SizedBox(
    width: size,
    height: size,
    child: Material(
      color: plate,
      shape: CircleBorder(
        side: borderWidth > 0 && borderColor != null
            ? BorderSide(color: borderColor, width: borderWidth)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: ClipOval(
        child: ColoredBox(
          color: plate,
          child: Center(
            child: SizedBox(
              width: inscribed,
              height: inscribed,
              child: Image(
                image: image,
                fit: BoxFit.contain,
                alignment: Alignment.center,
                filterQuality: FilterQuality.medium,
                width: inscribed,
                height: inscribed,
              ),
            ),
          ),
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
