import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

class BiometricService {
  final LocalAuthentication _auth;

  BiometricService([LocalAuthentication? auth])
      : _auth = auth ?? LocalAuthentication();

  /// Checks if the device supports biometric authentication
  Future<bool> canCheckBiometrics() async {
    try {
      final bool canAuthenticateWithBiometrics = await _auth.canCheckBiometrics;
      final bool canAuthenticate =
          canAuthenticateWithBiometrics || await _auth.isDeviceSupported();
      return canAuthenticate;
    } catch (e) {
      return false;
    }
  }

  bool _isAuthenticating = false;

  /// Attempts to authenticate the user using biometrics or device PIN/pattern
  Future<bool> authenticate({
    String localizedReason = 'Please authenticate to access your Vault',
  }) async {
    if (_isAuthenticating) {
      debugPrint(
        'BiometricService: Dart lock was stuck! Forcing native stop and resetting...',
      );
      await _auth.stopAuthentication();
      _isAuthenticating = false;
      await Future.delayed(const Duration(milliseconds: 100));
    }

    final canCheck = await canCheckBiometrics();
    debugPrint('BiometricService: canCheckBiometrics = $canCheck');
    if (!canCheck) {
      return false;
    }

    _isAuthenticating = true;
    try {
      debugPrint('BiometricService: attempting authentication...');
      final result = await _auth.authenticate(
        localizedReason: localizedReason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      debugPrint('BiometricService: authentication result = $result');
      return result;
    } on PlatformException catch (e) {
      debugPrint('BiometricService: PlatformException = $e');
      if (e.code == 'authInProgress') {
        debugPrint(
          'BiometricService: Native auth stuck, calling stopAuthentication()...',
        );
        await _auth.stopAuthentication();
      }
      return false;
    } catch (e) {
      debugPrint('BiometricService: authentication error = $e');
      return false;
    } finally {
      _isAuthenticating = false;
    }
  }
}
