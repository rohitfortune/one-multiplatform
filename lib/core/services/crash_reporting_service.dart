import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'settings_service.dart';

abstract class CrashReportingService {
  Future<void> initialize();
  Future<void> logError(dynamic exception, [StackTrace? stackTrace]);
  Future<void> logMessage(String message);
  Future<void> setUserId(String userId);
}

class ConsoleCrashReporter implements CrashReportingService {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> logError(dynamic exception, [StackTrace? stackTrace]) async {
    debugPrint('🚨 ERROR RECORDED: $exception');
    if (stackTrace != null) debugPrint(stackTrace.toString());
  }

  @override
  Future<void> logMessage(String message) async {
    debugPrint('ℹ️ LOG: $message');
  }

  @override
  Future<void> setUserId(String userId) async {}
}

class SentryCrashReporter implements CrashReportingService {
  final SettingsService? _settingsService;

  SentryCrashReporter([this._settingsService]);

  @override
  Future<void> initialize() async {
    // Sentry initialization is handled in main.dart via SentryFlutter.init
  }

  @override
  Future<void> logError(dynamic exception, [StackTrace? stackTrace]) async {
    if (_settingsService != null) {
      final enabled = await _settingsService.isTelemetryEnabled();
      if (!enabled) return;
    }
    await Sentry.captureException(exception, stackTrace: stackTrace);
  }

  @override
  Future<void> logMessage(String message) async {
    if (_settingsService != null) {
      final enabled = await _settingsService.isTelemetryEnabled();
      if (!enabled) return;
    }
    await Sentry.captureMessage(message);
  }

  @override
  Future<void> setUserId(String userId) async {
    if (_settingsService != null) {
      final enabled = await _settingsService.isTelemetryEnabled();
      if (!enabled) return;
    }
    await Sentry.configureScope((scope) {
      scope.setUser(SentryUser(id: userId));
    });
  }
}
