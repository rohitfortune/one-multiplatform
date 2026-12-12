import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/dashboard_screen.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 89: Dashboard & FileManagerScreen gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap89_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/messages'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/events-media'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/quick_actions'),
        (call) async => null,
      );
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'receive_sharing_intent/messages',
        'receive_sharing_intent/events-media',
        'plugins.flutter.io/quick_actions',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'DashboardScreen QuickActions launch & bottom bar onTapCancel',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          final mockLocal = MockLocalStorageService();
          final mockGDrive = MockGDriveService();
          final mockOneDrive = MockOneDriveService();
          when(() => mockLocal.getRootDirectory())
              .thenAnswer((_) async => tempDir.path);
          when(() => mockLocal.getDirectoryContents(any()))
              .thenAnswer((_) async => []);
          when(() => mockGDrive.onCurrentUserChanged)
              .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
          when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
              .thenAnswer((_) async => false);
          when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

          final pushed = <String>[];
          final router = GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, __) => const DashboardScreen()),
              GoRoute(
                path: '/password-item/:id',
                builder: (_, __) {
                  pushed.add('pwd');
                  return const Scaffold(body: Text('Pwd'));
                },
              ),
              GoRoute(
                path: '/card-editor',
                builder: (_, __) {
                  pushed.add('card');
                  return const Scaffold(body: Text('Card'));
                },
              ),
              GoRoute(
                path: '/note-editor',
                builder: (_, __) {
                  pushed.add('note');
                  return const Scaffold(body: Text('Note'));
                },
              ),
            ],
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                localStorageServiceProvider.overrideWithValue(mockLocal),
                gDriveServiceProvider.overrideWithValue(mockGDrive),
                oneDriveServiceProvider.overrideWithValue(mockOneDrive),
                offlineFilesProvider.overrideWith(
                  (ref) => FakeOfflineFilesNotifier(null, ref),
                ),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );
          await tester.pumpAndSettle();

          // Trigger QuickActions launch callbacks
          const codec = StandardMethodCodec();
          for (final action in [
            'action_create_password',
            'action_create_card',
            'action_create_note',
          ]) {
            await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
              'plugins.flutter.io/quick_actions',
              codec.encodeMethodCall(MethodCall('launch', action)),
              (_) {},
            );
            await tester.pumpAndSettle();
            if (router.canPop()) {
              router.pop();
              await tester.pumpAndSettle();
            }
          }
          expect(pushed, containsAll(['pwd', 'card', 'note']));

          // Trigger onTapCancel on bottom bar item
          final passwordsTab = find.text('Passwords');
          if (passwordsTab.evaluate().isNotEmpty) {
            final center = tester.getCenter(passwordsTab.first);
            final g = await tester.startGesture(center);
            await g.moveBy(const Offset(0, -100));
            await g.cancel();
            await tester.pumpAndSettle();
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'FileManagerScreen narrow width toolbar & picker Cancel pop',
      (tester) async {
        tester.view.physicalSize = const Size(420, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any())).thenAnswer(
          (_) async => [
            FileItem(
              id: p.join(tempDir.path, 'sub'),
              name: 'sub',
              path: p.join(tempDir.path, 'sub'),
              isDirectory: true,
              size: 0,
              systemType: FileSystemType.local,
            ),
          ],
        );
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        final srcFile = File(p.join(tempDir.path, 'share.txt'))
          ..writeAsStringSync('hi');

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (ctx, __) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => ctx.push('/picker'),
                  child: const Text('Go Picker'),
                ),
              ),
            ),
            GoRoute(
              path: '/picker',
              builder: (_, __) => FileManagerScreen(
                isPickerMode: true,
                sharedFiles: [
                  SharedMediaFile(
                    path: srcFile.path,
                    type: SharedMediaType.file,
                  ),
                ],
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWithValue(mockLocal),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              offlineFilesProvider.overrideWith(
                (ref) => FakeOfflineFilesNotifier(null, ref),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Go Picker'));
        await tester.pumpAndSettle();

        // Tap Cancel -> calls context.pop() (line 1970)
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Go Picker'), findsOneWidget);
      },
    );
  });
}
