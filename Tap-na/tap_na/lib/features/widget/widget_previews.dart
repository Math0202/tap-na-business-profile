import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/models/profile_data.dart';

class WidgetPreviewOption extends StatelessWidget {
  const WidgetPreviewOption({
    super.key,
    required this.title,
    required this.child,
    this.onTap,
  });

  final String title;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          child,
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class WidgetQrPreview extends StatelessWidget {
  const WidgetQrPreview({super.key, this.size = 72, this.profile});

  final double size;
  final ProfileData? profile;

  @override
  Widget build(BuildContext context) {
    final url = profile?.qrShareUrl.trim() ?? '';
    return _Shell(
      width: size,
      height: size,
      child: _QrPlate(
        data: url,
        iconSize: size * 0.4,
        centerIcon: Icons.wifi,
      ),
    );
  }
}

class WidgetCardPreview extends StatelessWidget {
  const WidgetCardPreview({super.key, this.width, this.height = 140, this.profile});

  final double? width;
  final double height;
  final ProfileData? profile;

  @override
  Widget build(BuildContext context) {
    return _Shell(
      width: width,
      height: height,
      child: _UnifiedPanel(
        child: Row(
          children: [
            Expanded(child: _LandscapeIdentity(profile: profile)),
            const SizedBox(width: 10),
            AspectRatio(
              aspectRatio: 1,
              child: _QrPlate(
                data: profile?.qrShareUrl.trim() ?? '',
                centerIcon: Icons.wifi,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WidgetProfilePreview extends StatelessWidget {
  const WidgetProfilePreview({
    super.key,
    this.width,
    this.height = 180,
    this.profile,
  });

  final double? width;
  final double height;
  final ProfileData? profile;

  @override
  Widget build(BuildContext context) {
    return _Shell(
      width: width,
      height: height,
      child: _UnifiedPanel(
        child: Column(
          children: [
            Expanded(
              flex: 3,
              child: _IdentityBlock(profile: profile, compact: false),
            ),
            const SizedBox(height: 10),
            Expanded(
              flex: 5,
              child: _QrPlate(
                data: profile?.qrShareUrl.trim() ?? '',
                centerIcon: Icons.wifi,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnifiedPanel extends StatelessWidget {
  const _UnifiedPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF2A2A2A),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }
}

class _LandscapeIdentity extends StatelessWidget {
  const _LandscapeIdentity({this.profile});

  final ProfileData? profile;

  @override
  Widget build(BuildContext context) {
    final photo = profile?.localImagePath;
    final hasPhoto = photo != null && File(photo).existsSync();
    final name = profile?.safeName ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: 46,
                height: 46,
                child: hasPhoto
                    ? ClipOval(
                        child: Image.file(File(photo), fit: BoxFit.cover),
                      )
                    : CircleAvatar(
                        backgroundColor: const Color(0xFF3F3F46),
                        child: name.isEmpty
                            ? null
                            : Text(
                                name.substring(0, 1).toUpperCase(),
                                style: const TextStyle(color: Colors.white),
                              ),
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: profile == null
                    ? const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Bar(width: 72),
                          SizedBox(height: 6),
                          _Bar(width: 52, color: Color(0xFF52525B)),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile!.safeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (profile!.title.isNotEmpty)
                            Text(
                              profile!.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFA1A1AA),
                                fontSize: 11,
                              ),
                            ),
                          if (profile!.company.isNotEmpty)
                            Text(
                              profile!.company,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF71717A),
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        const Align(
          alignment: Alignment.centerLeft,
          child: _ActionRow(),
        ),
      ],
    );
  }
}

class _IdentityBlock extends StatelessWidget {
  const _IdentityBlock({this.profile, required this.compact});

  final ProfileData? profile;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final photo = profile?.localImagePath;
    final hasPhoto = photo != null && File(photo).existsSync();
    final name = profile?.safeName ?? '';
    return Column(
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: hasPhoto
                  ? ClipOval(
                      child: Image.file(File(photo), fit: BoxFit.cover),
                    )
                  : CircleAvatar(
                      backgroundColor: const Color(0xFF3F3F46),
                      child: name.isEmpty
                          ? null
                          : Text(
                              name.substring(0, 1).toUpperCase(),
                              style: const TextStyle(color: Colors.white),
                            ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (profile == null) ...[
          const _Bar(width: 56),
          const SizedBox(height: 4),
          const _Bar(width: 40, color: Color(0xFF52525B)),
        ] else ...[
          Text(
            profile!.safeName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: compact ? 11 : 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (profile!.title.isNotEmpty)
            Text(
              profile!.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFFA1A1AA),
                fontSize: compact ? 9 : 11,
              ),
            ),
          if (profile!.company.isNotEmpty)
            Text(
              profile!.company,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFF71717A),
                fontSize: compact ? 9 : 11,
              ),
            ),
        ],
        const SizedBox(height: 6),
        const _ActionRow(),
      ],
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow();

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: const [
          _ActionIcon('public/scan_qr_icon.png', Icons.qr_code_scanner),
          SizedBox(width: 4),
          _ActionIcon('public/backward_arrow_icon.png', Icons.chevron_left),
          SizedBox(width: 4),
          _ActionIcon('public/forward_arrow_icon.png', Icons.chevron_right),
        ],
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon(this.asset, this.fallback);

  final String asset;
  final IconData fallback;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: 18,
      height: 18,
      errorBuilder: (_, __, ___) => Icon(fallback, color: Colors.white, size: 16),
    );
  }
}

class _QrPlate extends StatelessWidget {
  const _QrPlate({
    required this.data,
    this.iconSize = 40,
    this.centerIcon = Icons.wifi,
  });

  final String data;
  final double iconSize;
  final IconData centerIcon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(8),
      child: Stack(
        alignment: Alignment.center,
        children: [
          data.isEmpty
              ? Icon(Icons.qr_code_2, color: Colors.black, size: iconSize)
              : QrImageView(
                  data: data,
                  padding: EdgeInsets.zero,
                  backgroundColor: Colors.white,
                  errorCorrectionLevel: QrErrorCorrectLevel.H,
                  // Match digital business card: circular eyes + dots.
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.circle,
                    color: Colors.black,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.circle,
                    color: Colors.black,
                  ),
                ),
          Container(
            width: iconSize * 0.55,
            height: iconSize * 0.55,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(centerIcon, color: Colors.black, size: iconSize * 0.35),
          ),
        ],
      ),
    );
  }
}

class _Shell extends StatelessWidget {
  const _Shell({required this.child, this.width, this.height});

  final Widget child;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF121212),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF3A3A3A)),
      ),
      child: child,
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.width, this.color = Colors.white70});

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 6,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}
