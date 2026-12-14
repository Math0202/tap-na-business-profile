import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import 'owner_home.dart';

/// Compact digital business-card face for the Cards stack.
class DigitalBusinessCard extends StatelessWidget {
  const DigitalBusinessCard({
    super.key,
    required this.profile,
    required this.face,
    this.elevated = true,
  });

  final ProfileData profile;
  final BusinessCardFace face;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    final card = AppConstants.cardColor(context);
    final border = AppConstants.borderColor(context);
    final banner = profileBannerUrl(profile);
    final location = _profileLocation(profile);
    final qrData = face.publicUrl.trim().isNotEmpty
        ? face.publicUrl.trim()
        : profile.publicProfileUrl.trim();

    return Container(
      constraints: const BoxConstraints(maxWidth: 300),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 28,
                  spreadRadius: -4,
                  offset: const Offset(0, 14),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ColoredBox(
          color: card,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 78,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (banner != null)
                      Image.network(
                        banner,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _bannerFallback(context),
                      )
                    else
                      _bannerFallback(context),
                    // Soft fade into the card body (same idea as profile preview).
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            card.withValues(alpha: 0.08),
                            card.withValues(alpha: 0.18),
                            card.withValues(alpha: 0.42),
                            card.withValues(alpha: 0.72),
                            card.withValues(alpha: 0.92),
                            card,
                          ],
                          stops: const [0, 0.28, 0.5, 0.7, 0.88, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          face.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                child: Column(
                  children: [
                    Transform.translate(
                      offset: const Offset(0, -36),
                      child: Column(
                        children: [
                          _CardAvatar(profile: profile, size: 88),
                          const SizedBox(height: 10),
                          Text(
                            profile.safeName,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: text,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                          if (profile.title.trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              profile.title.trim(),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          if (profile.company.trim().isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              profile.safeCompany,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (location != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              location,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(0, -20),
                      child: Container(
                        width: 132,
                        height: 132,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: border, width: 1.4),
                        ),
                        child: qrData.isEmpty
                            ? Icon(Icons.qr_code_2, color: muted, size: 56)
                            : QrImageView(
                                data: qrData,
                                version: QrVersions.auto,
                                backgroundColor: Colors.white,
                                eyeStyle: const QrEyeStyle(
                                  eyeShape: QrEyeShape.square,
                                  color: Colors.black,
                                ),
                                dataModuleStyle: const QrDataModuleStyle(
                                  dataModuleShape: QrDataModuleShape.square,
                                  color: Colors.black,
                                ),
                              ),
                      ),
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

  Widget _bannerFallback(BuildContext context) {
    return ColoredBox(
      color: AppConstants.isDark(context)
          ? const Color(0xFF27272A)
          : const Color(0xFFD4D4D8),
      child: const SizedBox.expand(),
    );
  }
}

String? _profileLocation(ProfileData profile) {
  String pick(String key) {
    final raw = profile.raw[key];
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    final nested = profile.raw['profile'];
    if (nested is Map) {
      final value = nested[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }

  final address = pick('address');
  if (address.isNotEmpty) return address;
  final location = pick('location');
  return location.isEmpty ? null : location;
}

class _CardAvatar extends StatelessWidget {
  const _CardAvatar({required this.profile, this.size = 88});

  final ProfileData profile;
  final double size;

  @override
  Widget build(BuildContext context) {
    final path = profile.localImagePath;
    final url = profile.profileImageUrl;
    ImageProvider? image;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      image = FileImage(File(path));
    } else if (url != null && url.trim().isNotEmpty) {
      image = NetworkImage(url.trim());
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppConstants.elevatedColor(context),
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
        image: image == null
            ? null
            : DecorationImage(image: image, fit: BoxFit.cover),
      ),
      alignment: Alignment.center,
      child: image == null
          ? Text(
              profile.safeName.isEmpty
                  ? '?'
                  : profile.safeName.substring(0, 1).toUpperCase(),
              style: TextStyle(
                color: AppConstants.textColor(context),
                fontWeight: FontWeight.w800,
                fontSize: size * 0.34,
              ),
            )
          : null,
    );
  }
}
