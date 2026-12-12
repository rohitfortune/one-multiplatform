import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/wifi_transfer_screen.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';

class MockWifiTransferService extends Mock implements WifiTransferService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OneDriveService unit coverage', () {
    const storageChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final Map<String, String> storageMap = {};

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      storageMap.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, (call) async {
        final args = call.arguments as Map<dynamic, dynamic>?;
        final key = args?['key'] as String?;
        if (call.method == 'read' && key != null) {
          return storageMap[key];
        } else if (call.method == 'write' && key != null) {
          storageMap[key] = args?['value'] as String? ?? '';
        } else if (call.method == 'delete' && key != null) {
          storageMap.remove(key);
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, null);
    });

    test('encodePathSegment, isLoggedIn, logout, and missing clientId', () async {
      expect(OneDriveService.encodePathSegment('a b/c'), 'a%20b%2Fc');

      final service = OneDriveService();
      expect(await service.isLoggedIn(), isFalse);

      // Valid non-expired credentials
      final validCreds = oauth2.Credentials(
        'access-tok',
        refreshToken: 'ref-tok',
        tokenEndpoint: Uri.parse('https://example.com/token'),
        expiration: DateTime.now().add(const Duration(hours: 1)),
      );
      storageMap['onedrive_credentials'] = validCreds.toJson();
      expect(await service.isLoggedIn(), isTrue);

      // Expired without refresh token -> false
      final expiredCreds = oauth2.Credentials(
        'old-tok',
        expiration: DateTime.now().subtract(const Duration(hours: 1)),
      );
      storageMap['onedrive_credentials'] = expiredCreds.toJson();
      expect(await service.isLoggedIn(), isFalse);

      await service.logout();
      expect(storageMap.containsKey('onedrive_credentials'), isFalse);

      // Without ONEDRIVE_CLIENT_ID dart-define, authenticate throws
      await expectLater(service.authenticate(), throwsException);
    });
  });

  group('WifiTransferScreen widget coverage', () {
    late Directory tempDir;
    late MockWifiTransferService mockWifi;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('wifi_screen_');
      mockWifi = MockWifiTransferService();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      when(() => mockWifi.stopServer()).thenAnswer((_) async {});
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('shows mobile-only notice on desktop platforms', (tester) async {
      when(() => mockWifi.stopServer()).thenAnswer((_) async {});
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('Home')),
          ),
          GoRoute(
            path: '/wifi',
            builder: (_, _) => const WifiTransferScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            wifiTransferServiceProvider.overrideWithValue(mockWifi),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      router.push('/wifi');
      await tester.pumpAndSettle();

      expect(find.text('Mobile Only Feature'), findsOneWidget);
      expect(
        find.text('Wi-Fi File Transfer is only supported on Android and iOS devices.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
