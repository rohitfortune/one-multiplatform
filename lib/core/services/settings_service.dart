import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  static const String _keyAppLock = 'setting_app_lock';
  static const String _keyAppLockTimeout = 'setting_app_lock_timeout';
  static const String _keyBiometrics = 'setting_biometrics';

  Future<bool> isAppLockEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAppLock) ?? false;
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAppLock, enabled);
  }

  Future<String> getAppLockTimeout() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyAppLockTimeout) ?? 'immediately';
  }

  Future<void> setAppLockTimeout(String timeout) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAppLockTimeout, timeout);
  }

  Future<bool> isBiometricsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyBiometrics) ?? false;
  }

  Future<void> setBiometricsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyBiometrics, enabled);
  }

  Future<String> getThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('setting_theme_mode') ?? 'system';
  }

  Future<void> setThemeMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('setting_theme_mode', mode);
  }

  Future<bool> isAutoSyncEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('setting_auto_sync') ?? false;
  }

  Future<void> setAutoSyncEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('setting_auto_sync', enabled);
  }

  Future<String> getSyncProvider() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('setting_sync_provider') ??
        'none'; // 'gdrive', 'onedrive', 'none'
  }

  Future<void> setSyncProvider(String provider) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('setting_sync_provider', provider);
  }

  Future<DateTime?> getLastSyncTime() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString('setting_last_sync_time');
    if (str != null && str.isNotEmpty) {
      return DateTime.tryParse(str);
    }
    return null;
  }

  Future<void> setLastSyncTime(DateTime time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('setting_last_sync_time', time.toIso8601String());
  }

  Future<String> getHapticFeedbackLevel() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('setting_haptic_feedback_level') ??
        'light'; // 'light', 'heavy', 'off'
  }

  Future<void> setHapticFeedbackLevel(String level) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('setting_haptic_feedback_level', level);
  }

  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  }

  Future<bool> isGoogleDriveConnected() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('setting_gdrive_connected') ?? false;
  }

  Future<void> setGoogleDriveConnected(bool connected) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('setting_gdrive_connected', connected);
  }

  Future<bool> isTelemetryEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('setting_telemetry_enabled') ?? true;
  }

  Future<void> setTelemetryEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('setting_telemetry_enabled', enabled);
  }

  Future<double> getDashboardTransparency() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getDouble('setting_dashboard_transparency') ?? 1.0)
        .clamp(0.0, 1.0);
  }

  Future<void> setDashboardTransparency(double transparency) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(
      'setting_dashboard_transparency',
      transparency.clamp(0.0, 1.0),
    );
  }
}
