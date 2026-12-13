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
    required this.onPreview,
    this.elevated = true,
  });

  final ProfileData profile;
  final BusinessCardFace face;
  final VoidCallback onPreview;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    final banner = profileBannerUrl(profile);
    final qrData = face.publicUrl.trim().isNotEmpty
        ? face.publicUrl.trim()
        : profile.publicProfileUrl.trim();

    return Material(
      color: Colors.transparent,
      elevation: elevated ? 10 : 2,
      shadowColor: Colors.black54,
      borderRadius: BorderRadius.circular(22),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: AppConstants.cardColor(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 96,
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
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xCC121212)],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          face.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  children: [
                    Transform.translate(
                      offset: const Offset(0, -28),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _CardAvatar(profile: profile),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    profile.safeName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: text,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (profile.title.trim().isNotEmpty)
                                    Text(
                                      profile.title.trim(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: muted,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  if (profile.company.trim().isNotEmpty)
                                    Text(
                                      profile.safeCompany,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                              minimumSize: const Size.fromHeight(44),
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed: onPreview,
                            child: const Text('Preview'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          width: 84,
                          height: 84,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: qrData.isEmpty
                              ? Icon(Icons.qr_code_2, color: muted, size: 40)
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
                      ],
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

class _CardAvatar extends StatelessWidget {
  const _CardAvatar({required this.profile});

  final ProfileData profile;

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
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppConstants.elevatedColor(context),
        border: Border.all(color: Colors.white, width: 2.5),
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
                fontSize: 22,
              ),
            )
          : null,
    );
  }
}
