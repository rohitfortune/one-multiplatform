import 'dart:async';
import 'package:flutter/services.dart';

class ClipboardSecurityService {
  String? _lastCopiedSecret;
  Timer? _clearTimer;

  static const Duration defaultClearTimeout = Duration(seconds: 45);

  /// Copies sensitive secret to clipboard with a 45-second auto-clear timer.
  /// Checks whether clipboard content still matches the copied secret before clearing,
  /// preventing overwriting unrelated text the user copied afterwards.
  Future<void> copySensitiveSecret(
    String secret, {
    Duration timeout = defaultClearTimeout,
  }) async {
    if (secret.isEmpty) return;
    _clearTimer?.cancel();
    _lastCopiedSecret = secret;

    await Clipboard.setData(ClipboardData(text: secret));

    _clearTimer = Timer(timeout, () async {
      await clearIfMatches(secret);
    });
  }

  /// Clears clipboard only if it still contains the specified secret.
  Future<void> clearIfMatches(String expectedSecret) async {
    try {
      final clipData = await Clipboard.getData(Clipboard.kTextPlain);
      if (clipData?.text == expectedSecret) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {
      // Ignore clipboard read errors on background or unsupported platforms
    } finally {
      if (_lastCopiedSecret == expectedSecret) {
        _lastCopiedSecret = null;
      }
    }
  }

  /// Immediately clear the last copied secret if present.
  Future<void> clearImmediate() async {
    if (_lastCopiedSecret != null) {
      await clearIfMatches(_lastCopiedSecret!);
    }
  }

  /// Cancels any pending clear timer.
  void dispose() {
    _clearTimer?.cancel();
    _clearTimer = null;
    _lastCopiedSecret = null;
  }
}

