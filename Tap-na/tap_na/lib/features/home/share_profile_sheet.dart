import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../nfc/nfc_share.dart';
import '../nfc/tap_share_sheet.dart';

Future<void> showShareProfileSheet(
  BuildContext context, {
  required String url,
  required String name,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => ShareProfileSheet(url: url, name: name),
  );
}

class ShareProfileSheet extends StatefulWidget {
  const ShareProfileSheet({super.key, required this.url, required this.name});

  final String url;
  final String name;

  @override
  State<ShareProfileSheet> createState() => _ShareProfileSheetState();
}

class _ShareProfileSheetState extends State<ShareProfileSheet> {
  String get _message => widget.url.isEmpty
      ? 'Check out this digital business card on tap-na.'
      : 'Check out this digital business card: ${widget.url}';

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid && widget.url.trim().isNotEmpty) {
      NfcShare.armUrlShare(widget.url);
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) {
      NfcShare.clearAndroidPayload();
    }
    super.dispose();
  }

  Future<void> _open(String href) async {
    final uri = Uri.parse(href);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _nativeShare() async {
    await SharePlus.instance.share(
      ShareParams(
        text: _message,
        subject: '${widget.name} \u2014 Digital Business Card',
      ),
    );
  }

  Future<void> _tapPhones() async {
    await showTapShareSheet(context, url: widget.url);
    if (!mounted) return;
    if (Platform.isAndroid && widget.url.trim().isNotEmpty) {
      await NfcShare.armUrlShare(widget.url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    final border = AppConstants.borderColor(context);
    final ink = AppConstants.isDark(context) ? Colors.white : Colors.black;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final url = widget.url;
    final name = widget.name;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Share card',
                      style: TextStyle(
                        color: text,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, color: text),
                  ),
                ],
              ),
              Text(
                'Scan to open this profile, or tap phones to open it in their browser.',
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: border),
                  ),
                  child: url.isEmpty
                      ? Icon(Icons.qr_code_2, size: 160, color: muted)
                      : QrImageView(
                          data: url,
                          size: 180,
                          padding: EdgeInsets.zero,
                          backgroundColor: Colors.transparent,
                          eyeStyle: QrEyeStyle(
                            eyeShape: QrEyeShape.circle,
                            color: ink,
                          ),
                          dataModuleStyle: QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.circle,
                            color: ink,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Share via',
                  style: TextStyle(
                    color: text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 8,
                childAspectRatio: 0.78,
                children: [
                  _Channel(
                    label: 'Tap',
                    color: const Color(0xFF111111),
                    icon: Icons.nfc,
                    onTap: _tapPhones,
                  ),
                  _Channel(
                    label: 'WhatsApp',
                    color: const Color(0xFF25D366),
                    icon: Icons.chat,
                    onTap: () => _open(
                      'https://wa.me/?text=${Uri.encodeComponent(_message)}',
                    ),
                  ),
                  _Channel(
                    label: 'SMS',
                    color: const Color(0xFF34C759),
                    icon: Icons.sms_outlined,
                    onTap: () => _open(
                      'sms:?&body=${Uri.encodeComponent(_message)}',
                    ),
                  ),
                  _Channel(
                    label: 'Email',
                    color: const Color(0xFF0A84FF),
                    icon: Icons.email_outlined,
                    onTap: () => _open(
                      'mailto:?subject=${Uri.encodeComponent('$name digital card')}&body=${Uri.encodeComponent(_message)}',
                    ),
                  ),
                  _Channel(
                    label: 'Telegram',
                    color: const Color(0xFF229ED9),
                    icon: Icons.send,
                    onTap: () => _open(
                      'https://t.me/share/url?url=${Uri.encodeComponent(url)}&text=${Uri.encodeComponent(_message)}',
                    ),
                  ),
                  _Channel(
                    label: 'LinkedIn',
                    color: const Color(0xFF0A66C2),
                    icon: Icons.work_outline,
                    onTap: () => _open(
                      'https://www.linkedin.com/sharing/share-offsite/?url=${Uri.encodeComponent(url)}',
                    ),
                  ),
                  _Channel(
                    label: 'X',
                    color: const Color(0xFF111111),
                    icon: Icons.alternate_email,
                    onTap: () => _open(
                      'https://twitter.com/intent/tweet?text=${Uri.encodeComponent(_message)}&url=${Uri.encodeComponent(url)}',
                    ),
                  ),
                  _Channel(
                    label: 'More',
                    color: const Color(0xFF3F3F46),
                    icon: Icons.more_horiz,
                    onTap: _nativeShare,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: url));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Profile link copied')),
                    );
                  },
                  child: const Text('Copy profile link'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Channel extends StatelessWidget {
  const _Channel({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Column(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: color,
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 10),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
