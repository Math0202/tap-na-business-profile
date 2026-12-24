import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

class BiometricGate {
  BiometricGate({LocalAuthentication? auth})
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  Future<String?> confirm({required String reason}) async {
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) {
        return 'Set up a screen lock or biometrics to continue.';
      }
      final ok = await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
          useErrorDialogs: true,
        ),
      );
      if (!ok) return 'Confirmation cancelled';
      return null;
    } on PlatformException catch (err) {
      return err.message?.trim().isNotEmpty == true
          ? err.message
          : 'Could not confirm with biometrics';
    } catch (_) {
      return 'Could not confirm with biometrics';
    }
  }
}
