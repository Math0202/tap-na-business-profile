import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import 'owner_home.dart';

/// Compact digital business-card face for the Cards stack.
///
/// Physical proportion is a portrait **2 × 3.5** card (width : height).
class DigitalBusinessCard extends StatelessWidget {
  const DigitalBusinessCard({
    super.key,
    required this.profile,
    required this.face,
    this.elevated = true,
    this.onAddToWallet,
    this.onDuplicate,
    this.onEdit,
    this.onDelete,
  });

  final ProfileData profile;
  final BusinessCardFace face;
  final bool elevated;
  final VoidCallback? onAddToWallet;
  final VoidCallback? onDuplicate;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  static const double _radius = 12;
  static const double aspectRatio = 2 / 3.5;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    final card = AppConstants.cardColor(context);
    final border = AppConstants.borderColor(context);
    final banner = _faceBanner(face) ?? profileBannerUrl(profile);
    final country = (face.country?.trim().isNotEmpty ?? false)
        ? face.country!.trim()
        : _profileCountry(profile);
    final displayName = (face.name?.trim().isNotEmpty ?? false)
        ? face.name!.trim()
        : profile.safeName;
    final displayTitle = (face.title?.trim().isNotEmpty ?? false)
        ? face.title!.trim()
        : profile.title.trim();
    final displayCompany = (face.company?.trim().isNotEmpty ?? false)
        ? face.company!.trim()
        : profile.company.trim().isNotEmpty
            ? profile.safeCompany
            : '';
    final qrData = face.publicUrl.trim().isNotEmpty
        ? face.publicUrl.trim()
        : profile.publicProfileUrl.trim();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_radius),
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
            borderRadius: BorderRadius.circular(_radius),
            child: ColoredBox(
              color: card,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final h = constraints.maxHeight;
                  final bannerH = h * 0.28;
                  final avatar = (h * 0.17).clamp(64.0, 88.0);
                  final qrSize = (h * 0.32).clamp(120.0, 168.0);

                  return Stack(
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: bannerH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (banner != null)
                              banner.startsWith('http')
                                  ? Image.network(
                                      banner,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          _bannerFallback(context),
                                    )
                                  : Image.file(
                                      File(banner),
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          _bannerFallback(context),
                                    )
                            else
                              _bannerFallback(context),
                            Positioned(
                              left: 10,
                              right: 10,
                              top: 8,
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black45,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          face.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (elevated)
                                    PopupMenuButton<_CardMenuAction>(
                                      tooltip: 'Card options',
                                      padding: EdgeInsets.zero,
                                      offset: const Offset(0, 32),
                                      color: card,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        side: BorderSide(color: border),
                                      ),
                                      onSelected: (action) {
                                        switch (action) {
                                          case _CardMenuAction.addToWallet:
                                            onAddToWallet?.call();
                                          case _CardMenuAction.duplicate:
                                            onDuplicate?.call();
                                          case _CardMenuAction.edit:
                                            onEdit?.call();
                                          case _CardMenuAction.delete:
                                            onDelete?.call();
                                        }
                                      },
                                      itemBuilder: (context) => [
                                        PopupMenuItem(
                                          value: _CardMenuAction.addToWallet,
                                          child: _MenuRow(
                                            icon: Icons
                                                .account_balance_wallet_outlined,
                                            label: 'Add to wallet',
                                            color: text,
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: _CardMenuAction.duplicate,
                                          child: _MenuRow(
                                            icon: Icons.copy_outlined,
                                            label: 'Duplicate',
                                            color: text,
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: _CardMenuAction.edit,
                                          child: _MenuRow(
                                            icon: Icons.edit_outlined,
                                            label: 'Edit',
                                            color: text,
                                          ),
                                        ),
                                        if (face.isLocal && onDelete != null)
                                          PopupMenuItem(
                                            value: _CardMenuAction.delete,
                                            child: _MenuRow(
                                              icon: Icons.delete_outline,
                                              label: 'Delete card',
                                              color: const Color(0xFFEF4444),
                                            ),
                                          ),
                                      ],
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: Colors.black45,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: const Icon(
                                          Icons.more_horiz,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: bannerH - avatar * 0.42,
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _CardAvatar(
                                profile: profile,
                                face: face,
                                size: avatar,
                              ),
                              SizedBox(height: h * 0.02),
                              Text(
                                displayName,
                                textAlign: TextAlign.start,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: text,
                                  fontSize: (h * 0.038).clamp(15.0, 18.0),
                                  fontWeight: FontWeight.w800,
                                  height: 1.15,
                                ),
                              ),
                              if (displayTitle.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  displayTitle,
                                  textAlign: TextAlign.start,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: (h * 0.028).clamp(11.0, 13.0),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                              if (displayCompany.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  displayCompany,
                                  textAlign: TextAlign.start,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: (h * 0.026).clamp(11.0, 12.0),
                                  ),
                                ),
                              ],
                              if (country != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  country,
                                  textAlign: TextAlign.start,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: (h * 0.026).clamp(11.0, 12.0),
                                  ),
                                ),
                              ],
                              const Spacer(flex: 2),
                              Flexible(
                                child: Align(
                                  alignment: Alignment.center,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Transform.translate(
                                      offset: Offset(0, -(h * 0.035)),
                                      child: Container(
                                        width: qrSize + 24,
                                        padding: const EdgeInsets.fromLTRB(
                                          10,
                                          10,
                                          10,
                                          8,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: border,
                                            width: 1.4,
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            SizedBox(
                                              width: qrSize,
                                              height: qrSize,
                                              child: qrData.isEmpty
                                                  ? Icon(
                                                      Icons.qr_code_2,
                                                      color: muted,
                                                      size: qrSize * 0.45,
                                                    )
                                                  : Builder(
                                                      builder: (context) {
                                                        final ink =
                                                            AppConstants
                                                                    .isDark(
                                                          context,
                                                        )
                                                                ? Colors.white
                                                                : Colors.black;
                                                        return QrImageView(
                                                          data: qrData,
                                                          version:
                                                              QrVersions.auto,
                                                          backgroundColor:
                                                              Colors
                                                                  .transparent,
                                                          eyeStyle: QrEyeStyle(
                                                            eyeShape: QrEyeShape
                                                                .circle,
                                                            color: ink,
                                                          ),
                                                          dataModuleStyle:
                                                              QrDataModuleStyle(
                                                            dataModuleShape:
                                                                QrDataModuleShape
                                                                    .circle,
                                                            color: ink,
                                                          ),
                                                        );
                                                      },
                                                    ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              'Scan to share card',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: muted,
                                                fontSize: (h * 0.022).clamp(
                                                  10.0,
                                                  11.5,
                                                ),
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const Spacer(flex: 1),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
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

enum _CardMenuAction { addToWallet, duplicate, edit, delete }

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}

String? _absoluteMediaUrl(String? raw) {
  if (raw == null) return null;
  var value = raw.trim();
  if (value.isEmpty || value.startsWith('data:')) return null;
  if (value.startsWith('//')) return 'https:$value';
  if (value.startsWith('http://') || value.startsWith('https://')) return value;
  if (value.startsWith('/')) return '${AppConstants.baseUrl}$value';
  return '${AppConstants.baseUrl}/$value';
}

String? _faceBanner(BusinessCardFace face) {
  final local = face.localBannerPath?.trim();
  if (local != null && local.isNotEmpty && File(local).existsSync()) {
    return local;
  }
  return _absoluteMediaUrl(face.bannerUrl);
}

String? _profileCountry(ProfileData profile) {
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

  final country = pick('country');
  if (country.isNotEmpty) {
    if (country.length == 2) {
      const labels = {
        'NA': 'Namibia',
        'ZA': 'South Africa',
        'BW': 'Botswana',
        'ZW': 'Zimbabwe',
        'AO': 'Angola',
        'ZM': 'Zambia',
        'US': 'United States',
        'GB': 'United Kingdom',
      };
      return labels[country.toUpperCase()] ?? country.toUpperCase();
    }
    return country;
  }

  final location = pick('location');
  if (location.isEmpty) return null;
  final parts = location
      .split(RegExp(r'[,/|]'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return null;
  final last = parts.last;
  if (RegExp(r'\d').hasMatch(last) && last.length > 24) return null;
  return last;
}

class _CardAvatar extends StatelessWidget {
  const _CardAvatar({
    required this.profile,
    required this.face,
    this.size = 88,
  });

  final ProfileData profile;
  final BusinessCardFace face;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Prefer this face's own photo (local, then URL) before the shared profile
    // cache — same order as banner. Otherwise a primary localImagePath shadows
    // card 2+'s uploaded avatarUrl and the photo only appears in the editor.
    ImageProvider? image;
    final faceLocal = face.localAvatarPath?.trim();
    if (faceLocal != null &&
        faceLocal.isNotEmpty &&
        File(faceLocal).existsSync()) {
      image = FileImage(File(faceLocal));
    } else {
      final faceUrl = _absoluteMediaUrl(face.avatarUrl);
      if (faceUrl != null) {
        image = NetworkImage(faceUrl);
      } else {
        final profileLocal = profile.localImagePath?.trim();
        if (profileLocal != null &&
            profileLocal.isNotEmpty &&
            File(profileLocal).existsSync()) {
          image = FileImage(File(profileLocal));
        } else {
          final profileUrl = _absoluteMediaUrl(profile.profileImageUrl);
          if (profileUrl != null) {
            image = NetworkImage(profileUrl);
          }
        }
      }
    }

    final name = (face.name?.trim().isNotEmpty ?? false)
        ? face.name!.trim()
        : profile.safeName;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppConstants.elevatedColor(context),
        border: Border.all(color: Colors.white, width: 1.5),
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
              name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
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
