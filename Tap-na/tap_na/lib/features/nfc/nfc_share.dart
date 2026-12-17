import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_android.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';

/// Phone-to-phone / tag NFC helpers for sharing a public card URL.
///
/// On Android, [setAndroidPayload] arms Host Card Emulation so another phone
/// that taps this device opens the URL in a browser.
class NfcShare {
  static const MethodChannel _channel = MethodChannel('com.tapna.app/nfc');

  static Future<bool> androidNfcEnabled() async {
    if (!Platform.isAndroid) return false;
    try {
      final enabled = await _channel.invokeMethod<bool>('nfcEnabled');
      return enabled == true;
    } catch (_) {
      return false;
    }
  }

  /// Arms Android HCE with a public card URL (URI NDEF record).
  static Future<void> setAndroidPayload(String url) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setPayload', {'payload': url.trim()});
    } catch (_) {}
  }

  static Future<void> clearAndroidPayload() async {
    await setAndroidPayload('');
  }

  /// Arms HCE when NFC is on; returns whether broadcasting is active.
  static Future<bool> armUrlShare(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    if (!Platform.isAndroid) return false;
    final enabled = await androidNfcEnabled();
    if (!enabled) return false;
    await setAndroidPayload(trimmed);
    return true;
  }

  /// Writes a URI NDEF record to a physical NFC tag (or writable target).
  static Future<void> writeUrlToTag(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      throw StateError('No public card link to share');
    }
    final availability = await NfcManager.instance.checkAvailability();
    if (availability != NfcAvailability.enabled) {
      throw StateError('NFC is not available');
    }
    final message = NdefMessage(records: [_uriRecord(trimmed)]);
    await NfcManager.instance.startSession(
      pollingOptions: {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
      },
      alertMessageIos: 'Hold your iPhone near an NFC tag to write your card link.',
      onDiscovered: (tag) async {
        try {
          if (Platform.isAndroid) {
            final ndef = NdefAndroid.from(tag);
            if (ndef == null || !ndef.isWritable) {
              throw StateError('This NFC target is not writable');
            }
            await ndef.writeNdefMessage(message);
          } else {
            final ndef = NdefIos.from(tag);
            if (ndef == null) {
              throw StateError('This NFC target is not writable');
            }
            await ndef.writeNdef(message);
          }
          await NfcManager.instance.stopSession(
            alertMessageIos: 'Card link written. Others can tap the tag to open it.',
          );
        } catch (error) {
          await NfcManager.instance.stopSession(
            errorMessageIos: error.toString(),
          );
        }
      },
    );
  }

  /// Back-compat alias used by older call sites.
  static Future<void> writeToTag(String urlOrVcard) => writeUrlToTag(urlOrVcard);

  static Future<void> stop() async {
    try {
      await NfcManager.instance.stopSession();
    } catch (_) {}
    await clearAndroidPayload();
  }

  static NdefRecord _uriRecord(String url) {
    const prefixes = <(String, int)>[
      ('https://www.', 0x02),
      ('http://www.', 0x01),
      ('https://', 0x04),
      ('http://', 0x03),
    ];
    var code = 0x00;
    var rest = url;
    for (final entry in prefixes) {
      if (url.startsWith(entry.$1)) {
        code = entry.$2;
        rest = url.substring(entry.$1.length);
        break;
      }
    }
    return NdefRecord(
      typeNameFormat: TypeNameFormat.wellKnown,
      type: Uint8List.fromList(utf8.encode('U')),
      identifier: Uint8List(0),
      payload: Uint8List.fromList([code, ...utf8.encode(rest)]),
    );
  }
}
