import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'saved_contact.dart';

bool isJunkPhotoUrl(String? url) {
  final lower = (url ?? '').trim().toLowerCase();
  if (lower.isEmpty) return true;
  if (lower.contains('static.licdn.com')) return true;
  if (lower.contains('media.licdn.com')) return true;
  if (lower.contains('imgs.search.brave.com')) return true;
  if (lower.contains('/aero-v1/')) return true;
  if (lower.contains('licdn.com/aero')) return true;
  if (lower.contains('ghost') || lower.contains('default-photo')) return true;
  if (lower.contains('placeholder') || lower.contains('1x1')) return true;
  return false;
}

bool isRasterImageUrl(String? url) {
  final value = (url ?? '').trim();
  if (value.isEmpty) return false;
  if (isJunkPhotoUrl(value)) return false;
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

bool _isCardFile(SavedContact contact, String? path) {
  final card = contact.cardImagePath?.trim();
  final value = path?.trim();
  if (value == null || value.isEmpty) return false;
  if (card != null && card.isNotEmpty && card == value) return true;
  return false;
}

bool contactHasCardImage(SavedContact contact) {
  final path = contact.cardImagePath;
  return path != null && path.trim().isNotEmpty && File(path).existsSync();
}

bool contactHasPhoto(SavedContact contact) {
  final path = contact.photoPath;
  if (path != null &&
      !_isCardFile(contact, path) &&
      File(path).existsSync()) {
    return true;
  }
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

/// Circular image that always fills the avatar (any source aspect ratio).
Widget contactFilledCircleImage({
  required BuildContext context,
  required ImageProvider image,
  required double size,
  required Widget fallback,
  Color? backgroundColor,
  Color? borderColor,
  double? borderWidth,
}) {
  final ring = borderColor ?? AppConstants.avatarBorderColor(context);
  final ringWidth = borderWidth ?? (size >= 100 ? 3.0 : 1.5);
  final bg = backgroundColor ?? AppConstants.btnSecondaryColor(context);
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: bg,
      border: Border.all(color: ring, width: ringWidth),
    ),
    clipBehavior: Clip.antiAlias,
    child: ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: Image(
          image: image,
          width: size,
          height: size,
          // Scale so the shorter side matches the circle; crop the rest.
          fit: BoxFit.cover,
          alignment: Alignment.center,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    ),
  );
}

/// Circular logo avatar: fills the circle via [contactFilledCircleImage].
Widget contactLogoCircle({
  required BuildContext context,
  required ImageProvider image,
  required double size,
  Color? borderColor,
  double? borderWidth,
}) {
  return contactFilledCircleImage(
    context: context,
    image: image,
    size: size,
    backgroundColor: contactLogoPlateColor(context),
    borderColor: borderColor,
    borderWidth: borderWidth,
    fallback: const SizedBox.shrink(),
  );
}

ImageProvider? contactHeadshotProvider(SavedContact contact) {
  final path = contact.photoPath;
  if (path != null &&
      !_isCardFile(contact, path) &&
      File(path).existsSync()) {
    return FileImage(File(path));
  }
  final photo = rasterUrl(contact.photoUrl);
  if (photo != null) return NetworkImage(photo);
  return null;
}

ImageProvider? contactAvatarProvider(SavedContact contact) {
  return contactHeadshotProvider(contact) ?? contactLogoProvider(contact);
}

/// Header background uses logo only (never headshot / brand banner assets).
ImageProvider? contactBannerProvider(SavedContact contact) {
  return contactLogoProvider(contact);
}

/// Prefer logo for header compatibility field `bannerUrl`; never use photo.
String resolvedContactBannerUrl({
  required String logoUrl,
  required String photoUrl,
  String fallback = '',
}) {
  if (logoUrl.trim().isNotEmpty) return logoUrl.trim();
  return '';
}

ImageProvider? contactLogoProvider(SavedContact contact) {
  final path = contact.logoPath;
  if (path != null && File(path).existsSync()) return FileImage(File(path));
  final logo = rasterUrl(contact.logoUrl);
  if (logo != null) return NetworkImage(logo);
  return null;
}

/// Adjust img.logo.dev display URLs: retina, format, fallback=404, theme for dark UI.
String logoDevDisplayUrl(String? url, {required bool dark}) {
  final raw = (url ?? '').trim();
  if (raw.isEmpty) return '';
  final uri = Uri.tryParse(raw);
  if (uri == null || !uri.host.contains('img.logo.dev')) return raw;
  final params = Map<String, String>.from(uri.queryParameters);
  params['format'] = params['format']?.isNotEmpty == true
      ? params['format']!
      : 'png';
  params['retina'] = 'true';
  params['fallback'] = '404';
  if (dark) {
    params['theme'] = 'dark';
  } else {
    params.remove('theme');
  }
  return uri.replace(queryParameters: params).toString();
}

/// Shared circular contact avatar used by contacts + AI Notetaker.
class ContactCircleAvatar extends StatelessWidget {
  const ContactCircleAvatar({
    super.key,
    required this.contact,
    this.size = 40,
    this.borderColor,
    this.borderWidth,
  });

  final SavedContact contact;
  final double size;
  final Color? borderColor;
  final double? borderWidth;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final dark = AppConstants.isDark(context);
    final logoAsAvatar = contactUsesLogoAsAvatar(contact);
    ImageProvider? image = contactAvatarProvider(contact);
    if (logoAsAvatar && image is NetworkImage) {
      final tuned = logoDevDisplayUrl(image.url, dark: dark);
      if (tuned.isNotEmpty) image = NetworkImage(tuned);
    } else if (!contactHasPhoto(contact) && image is NetworkImage) {
      final tuned = logoDevDisplayUrl(image.url, dark: dark);
      if (tuned.isNotEmpty) image = NetworkImage(tuned);
    }

    if (image == null) {
      return CircleAvatar(
        radius: size / 2,
        backgroundColor: AppConstants.btnSecondaryColor(context),
        child: Text(
          contact.initials,
          style: TextStyle(
            color: text,
            fontWeight: FontWeight.w700,
            fontSize: size * 0.32,
          ),
        ),
      );
    }
    final initials = Center(
      child: Text(
        contact.initials,
        style: TextStyle(
          color: text,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.32,
        ),
      ),
    );
    if (logoAsAvatar) {
      return contactLogoCircle(
        context: context,
        image: image,
        size: size,
        borderColor: borderColor ?? AppConstants.avatarBorderColor(context),
        borderWidth: borderWidth ?? (size >= 100 ? 3.0 : 1.5),
      );
    }
    return contactFilledCircleImage(
      context: context,
      image: image,
      size: size,
      borderColor: borderColor ?? AppConstants.avatarBorderColor(context),
      borderWidth: borderWidth ?? (size >= 100 ? 3.0 : 1.5),
      fallback: initials,
    );
  }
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
