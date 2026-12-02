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
    final url = profile?.publicProfileUrl.trim() ?? '';
    return _Shell(
      width: size,
      height: size,
      child: _QrPlate(data: url, iconSize: size * 0.4, online: true),
    );
  }
}

class WidgetCardPreview extends StatelessWidget {
  const WidgetCardPreview({
    super.key,
    this.width,
    this.height = 110,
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
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: _QrPlate(
                data: profile?.publicProfileUrl.trim() ?? '',
                online: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: _CardIdentity(profile: profile),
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
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF2A2A2A),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }
}

class _CardIdentity extends StatelessWidget {
  const _CardIdentity({this.profile});

  final ProfileData? profile;

  @override
  Widget build(BuildContext context) {
    final photo = profile?.localImagePath;
    final hasPhoto = photo != null && File(photo).existsSync();
    final name = profile?.safeName ?? '';
    final title = profile?.title.trim() ?? '';
    final company = profile?.company.trim() ?? '';
    final titleCompany = [
      if (title.isNotEmpty) title,
      if (company.isNotEmpty) company,
    ].join(' | ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: ClipOval(
                child: hasPhoto
                    ? Image.file(File(photo), fit: BoxFit.cover)
                    : ColoredBox(
                        color: const Color(0xFF3F3F46),
                        child: name.isEmpty
                            ? null
                            : Center(
                                child: Text(
                                  name.substring(0, 1).toUpperCase(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                      ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 28,
              height: 28,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(Icons.business, color: Colors.black54, size: 14),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (profile == null) ...[
          const _Bar(width: 56),
          const SizedBox(height: 4),
          const _Bar(width: 72, color: Color(0xFF52525B)),
        ] else ...[
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (titleCompany.isNotEmpty)
            Text(
              titleCompany,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFA1A1AA),
                fontSize: 9,
              ),
            ),
        ],
        const Spacer(),
        Row(
          children: [
            _Chevron(label: '<'),
            const SizedBox(width: 4),
            _Chevron(label: '>'),
            const SizedBox(width: 6),
            Image.asset(
              'public/scan_qr_icon.jpg',
              width: 22,
              height: 22,
              errorBuilder: (context, error, stackTrace) => const Icon(
                Icons.qr_code_scanner,
                color: Colors.white,
                size: 18,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF3F3F46),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _QrPlate extends StatelessWidget {
  const _QrPlate({
    required this.data,
    this.iconSize = 40,
    this.online = true,
  });

  final String data;
  final double iconSize;
  final bool online;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(8),
      child: data.isEmpty
          ? Icon(Icons.qr_code_2, color: Colors.black, size: iconSize)
          : Stack(
              alignment: Alignment.center,
              children: [
                QrImageView(
                  data: data,
                  padding: EdgeInsets.zero,
                  backgroundColor: Colors.white,
                  errorCorrectionLevel: QrErrorCorrectLevel.H,
                ),
                Container(
                  width: iconSize * 0.7,
                  height: iconSize * 0.7,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    online ? Icons.wifi : Icons.wifi_off,
                    color: Colors.black,
                    size: iconSize * 0.4,
                  ),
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
