import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'nfc_share.dart';

/// Explains and runs phone-to-phone (Android HCE) or tag-write (iOS) share.
Future<void> showTapShareSheet(
  BuildContext context, {
  required String url,
  String title = 'Tap phones to share',
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => TapShareSheet(url: url, title: title),
  );
}

class TapShareSheet extends StatefulWidget {
  const TapShareSheet({
    super.key,
    required this.url,
    this.title = 'Tap phones to share',
  });

  final String url;
  final String title;

  @override
  State<TapShareSheet> createState() => _TapShareSheetState();
}

class _TapShareSheetState extends State<TapShareSheet> {
  bool _arming = true;
  bool _broadcasting = false;
  bool _nfcOff = false;
  String? _error;
  bool _writing = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    final url = widget.url.trim();
    if (url.isEmpty) {
      if (!mounted) return;
      setState(() {
        _arming = false;
        _error = 'This card does not have a public link yet.';
      });
      return;
    }

    if (Platform.isAndroid) {
      final enabled = await NfcShare.androidNfcEnabled();
      if (!mounted) return;
      if (!enabled) {
        setState(() {
          _arming = false;
          _nfcOff = true;
        });
        return;
      }
      final ok = await NfcShare.armUrlShare(url);
      if (!mounted) return;
      setState(() {
        _arming = false;
        _broadcasting = ok;
      });
      return;
    }

    if (!mounted) return;
    setState(() => _arming = false);
  }

  Future<void> _writeTag() async {
    setState(() {
      _writing = true;
      _error = null;
    });
    try {
      await NfcShare.writeUrlToTag(widget.url);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    final border = AppConstants.borderColor(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final isAndroid = Platform.isAndroid;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + bottom),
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
                    widget.title,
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
            if (_arming)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: AppConstants.cardColor(context),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: border),
                  ),
                  child: Icon(
                    Icons.nfc,
                    size: 40,
                    color: text,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isAndroid
                    ? (_nfcOff
                        ? 'Turn on NFC in your phone settings, then try again.'
                        : _broadcasting
                            ? 'Hold the back of your phone against theirs. Their browser will open your digital business card.'
                            : 'Could not start NFC sharing. Keep this screen open and try again.')
                    : 'iPhone cannot broadcast a card to another phone over NFC. You can write your card link to an NFC tag, or use the QR code on the previous screen.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 14, height: 1.4),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.redAccent.shade100,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (isAndroid && _nfcOff)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () async {
                    setState(() => _arming = true);
                    await _prepare();
                  },
                  child: const Text('Try again'),
                )
              else if (!isAndroid)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _writing ? null : _writeTag,
                  child: Text(_writing ? 'Ready for tag…' : 'Write link to NFC tag'),
                )
              else if (_broadcasting)
                Text(
                  'Keep this screen open until they open your card.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
