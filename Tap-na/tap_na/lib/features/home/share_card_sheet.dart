import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../../core/models/vcard.dart';
import '../../core/services/lock_screen_qr_service.dart';
import '../../core/services/wallet_card_service.dart';
import '../../core/services/widget_sync_service.dart';
import '../nfc/nfc_share.dart';
import '../nfc/tap_share_sheet.dart';
import '../widget/pin_widget.dart';

Future<void> showShareCardSheet(
  BuildContext context, {
  required ProfileData profile,
  required BusinessCardFace face,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    enableDrag: true,
    showDragHandle: false,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) {
      final height = MediaQuery.sizeOf(context).height * 0.88;
      return SizedBox(
        height: height,
        child: ShareCardSheet(profile: profile, face: face),
      );
    },
  );
}

class ShareCardSheet extends StatefulWidget {
  const ShareCardSheet({
    super.key,
    required this.profile,
    required this.face,
  });

  final ProfileData profile;
  final BusinessCardFace face;

  @override
  State<ShareCardSheet> createState() => _ShareCardSheetState();
}

class _ShareCardSheetState extends State<ShareCardSheet> {
  bool _asVcard = false;

  String get _url {
    final appUrl = widget.profile.qrShareUrl.trim();
    if (appUrl.isNotEmpty) return appUrl;
    final faceUrl = widget.face.publicUrl.trim();
    if (faceUrl.isNotEmpty) return faceUrl;
    return widget.profile.publicProfileUrl.trim();
  }

  String get _vcard {
    final withUrl = widget.profile.copyWith(publicProfileUrl: _url);
    return buildShareVcard(withUrl);
  }

  String get _qrData => _asVcard ? _vcard : _url;

  String get _message => _url.isEmpty
      ? 'Check out my digital business card on tap-na.'
      : 'Check out my digital business card: $_url';

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid && _url.isNotEmpty) {
      NfcShare.armUrlShare(_url);
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) {
      NfcShare.clearAndroidPayload();
    }
    super.dispose();
  }

  Future<void> _tapPhones() async {
    await showTapShareSheet(context, url: _url);
    if (!mounted) return;
    // Re-arm after the tap sheet closes so sharing stays live here.
    if (Platform.isAndroid && _url.isNotEmpty) {
      await NfcShare.armUrlShare(_url);
    }
  }

  Future<void> _shareSystem() async {
    await SharePlus.instance.share(
      ShareParams(
        text: _message,
        subject: '${widget.profile.safeName} — Digital Business Card',
      ),
    );
  }

  Future<void> _copyLink() async {
    if (_url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Link copied')),
    );
  }

  Future<void> _showLockScreenQr(BuildContext context) async {
    if (!Platform.isAndroid) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The lock-screen QR appears on Android when the phone is locked.',
          ),
        ),
      );
      return;
    }
    await WidgetSyncService().sync(widget.profile);
    final allowed = await LockScreenQrService.instance.ensurePermission();
    if (!allowed) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Allow notifications to show your QR on the lock screen.'),
        ),
      );
      return;
    }
    await LockScreenQrService.instance.setEnabled(true, profile: widget.profile);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Your QR appears on the lock screen when the phone is locked.'),
      ),
    );
  }

  Future<void> _email() async {
    final uri = Uri(
      scheme: 'mailto',
      queryParameters: {
        'subject': '${widget.profile.safeName} — Digital Business Card',
        'body': _message,
      },
    );
    await launchUrl(uri);
  }

  Future<void> _sms() async {
    final uri = Uri(
      scheme: 'sms',
      queryParameters: {'body': _message},
    );
    await launchUrl(uri);
  }

  Future<void> _linkedin() async {
    final href = _url.isEmpty
        ? 'https://www.linkedin.com/'
        : 'https://www.linkedin.com/sharing/share-offsite/?url=${Uri.encodeComponent(_url)}';
    await launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    final border = AppConstants.borderColor(context);
    final bottom = MediaQuery.paddingOf(context).bottom;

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
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, color: text),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Center(
                child: Container(
                  width: 188,
                  height: 188,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: border),
                  ),
                  child: _qrData.trim().isEmpty
                      ? Icon(Icons.qr_code_2, size: 120, color: muted)
                      : QrImageView(
                          data: _qrData,
                          version: QrVersions.auto,
                          backgroundColor: Colors.transparent,
                          eyeStyle: QrEyeStyle(
                            eyeShape: QrEyeShape.circle,
                            color: AppConstants.isDark(context)
                                ? Colors.white
                                : Colors.black,
                          ),
                          dataModuleStyle: QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.circle,
                            color: AppConstants.isDark(context)
                                ? Colors.white
                                : Colors.black,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'QR as vCard',
                    style: TextStyle(
                      color: text,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Text(
                    _asVcard
                        ? 'Scan saves contact details'
                        : 'Scan opens your public card link',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                  value: _asVcard,
                  onChanged: (v) => setState(() => _asVcard = v),
                ),
              ),
              const SizedBox(height: 16),
              _ShareActionTile(
                icon: Icons.nfc,
                label: 'Tap phones to share',
                onTap: _tapPhones,
              ),
              _ShareActionTile(
                icon: Icons.ios_share,
                label: 'Share Your Card',
                onTap: _shareSystem,
              ),
              _ShareActionTile(
                icon: Icons.link,
                label: 'Copy link',
                onTap: _copyLink,
              ),
              _ShareActionTile(
                icon: Icons.email_outlined,
                label: 'Share via email',
                onTap: _email,
              ),
              _ShareActionTile(
                icon: Icons.sms_outlined,
                label: 'Share Via sms',
                onTap: _sms,
              ),
              _ShareActionTile(
                icon: Icons.account_balance_wallet_outlined,
                label: 'Add to wallet',
                onTap: () => WalletCardService.instance.addToWallet(
                  context,
                  profile: widget.profile,
                  face: widget.face,
                ),
              ),
              _ShareActionTile(
                icon: Icons.home_outlined,
                label: 'Add QR to home screen',
                onTap: () => pinHomeWidget(context, AppConstants.widgetQrName),
              ),
              _ShareActionTile(
                icon: Icons.lock_outline,
                label: 'Add QR to lock screen',
                onTap: () => _showLockScreenQr(context),
              ),
              _ShareActionTile(
                icon: Icons.work_outline,
                label: 'Post card on linkedin',
                onTap: _linkedin,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareActionTile extends StatelessWidget {
  const _ShareActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    final border = AppConstants.borderColor(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppConstants.cardColor(context),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                Icon(icon, color: text, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: text,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: muted, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
