import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/file_manager_enums.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCryptoService extends Mock implements CryptoService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;

  @override
  Future<void> makeOffline(FileItem item) async {}

  @override
  Future<void> removeOffline(FileItem item) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      FileItem(
        id: 'fb',
        name: 'fb',
        isDirectory: false,
        size: 0,
        systemType: FileSystemType.local,
      ),
    );
    registerFallbackValue(File(''));
    registerFallbackValue(SecretKey(List.filled(32, 1)));
  });

  group('FileManagerScreen & Provider remaining gaps', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late FakeOfflineFilesNotifier fakeOffline;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_gap75_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => 'success',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );

      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(
        () => mockGDrive.getDirectoryContents(
          any(),
          interactive: any(named: 'interactive'),
          isRetry: any(named: 'isRetry'),
          spaces: any(named: 'spaces'),
        ),
      ).thenAnswer((_) async => []);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockOneDrive.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'FileManagerScreen covers grid/list/selection, dialogs, swipe/pop, breadcrumbs, share & error retry',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final badImg = File(p.join(tempDir.path, 'broken.png'))
          ..writeAsStringSync('not-a-valid-png');
        final txtFile = File(p.join(tempDir.path, 'notes.txt'))
          ..writeAsStringSync('hello');

        final rootDir = FileItem(
          id: tempDir.path,
          path: tempDir.path,
          name: 'Internal Storage',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.local,
        );
        final subDir = FileItem(
          id: p.join(tempDir.path, 'sub'),
          path: p.join(tempDir.path, 'sub'),
          name: 'SubFolder',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.local,
        );
        final imgItem = FileItem(
          id: badImg.path,
          path: badImg.path,
          name: 'broken.png',
          isDirectory: false,
          size: 15,
          systemType: FileSystemType.local,
          isAvailableOffline: true,
          localOfflinePath: '/offline/broken.png',
        );
        final txtItem = FileItem(
          id: txtFile.path,
          path: txtFile.path,
          name: 'notes.txt',
          isDirectory: false,
          size: 5,
          systemType: FileSystemType.local,
        );
        final gFolder = FileItem(
          id: 'gf1',
          name: 'CloudFolder',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.gdrive,
        );

        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(tempDir.path))
            .thenAnswer((_) async => [subDir, imgItem, txtItem]);
        when(() => mockLocal.getDirectoryContents(subDir.path!))
            .thenAnswer((_) async => [txtItem]);

        int spaceCall = 0;
        when(() => mockLocal.getStorageSpace()).thenAnswer((_) async {
          spaceCall++;
          if (spaceCall == 1) throw Exception('disk err');
          if (spaceCall == 2) {
            return {
              'total': 5 * 1024 * 1024,
              'used': 2 * 1024 * 1024,
              'available': 3 * 1024 * 1024,
            };
          }
          return {
            'total': 5 * 1024 * 1024 * 1024,
            'used': 2 * 1024 * 1024 * 1024,
            'available': 3 * 1024 * 1024 * 1024,
          };
        });

        when(
          () => mockGDrive.getDirectoryContents(
            'root',
            interactive: any(named: 'interactive'),
            isRetry: any(named: 'isRetry'),
            spaces: any(named: 'spaces'),
          ),
        ).thenAnswer((_) async => [gFolder]);
        when(() => mockGDrive.shareItems(['gf1']))
            .thenAnswer((_) async => ['https://drive.google.com/file/gf1']);

        final router = GoRouter(
          initialLocation: '/',
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => context.push('/fm'),
                  child: const Text('Open FM'),
                ),
              ),
            ),
            GoRoute(
              path: '/fm',
              builder: (context, state) => const FileManagerScreen(),
            ),
            GoRoute(
              path: '/file-manager/trash',
              builder: (context, state) =>
                  const Scaffold(body: Text('Trash Page')),
            ),
            GoRoute(
              path: '/file-manager/wifi-transfer',
              builder: (context, state) =>
                  const Scaffold(body: Text('Wifi Page')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWithValue(mockLocal),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              offlineFilesProvider.overrideWith((ref) {
                fakeOffline = FakeOfflineFilesNotifier(null, ref);
                return fakeOffline;
              }),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open FM'));
        await tester.pumpAndSettle();

        // Storage space error, MB, GB
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Storage Space'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Failed to load storage space'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Storage Space'));
        await tester.pumpAndSettle();
        expect(find.textContaining('MB'), findsWidgets);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Storage Space'));
        await tester.pumpAndSettle();
        expect(find.textContaining('GB'), findsWidgets);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        // Recycle Bin icon tap
        await tester.tap(find.byTooltip('Recycle Bin'));
        await tester.pumpAndSettle();
        expect(find.text('Trash Page'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();

        // Back button in FileManagerScreen top bar
        expect(find.byTooltip('Back'), findsOneWidget);

        // Properties on offline local file (shows Offline Path + size)
        await tester.tap(find.byIcon(Icons.more_vert).at(1));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Properties / Info'));
        await tester.pumpAndSettle();
        expect(find.text('Offline Path'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        // Toggle selection twice + Checkbox in list mode
        await tester.longPress(find.text('notes.txt'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Checkbox).last);
        await tester.pumpAndSettle();
        // Now back to normal mode
        expect(find.byIcon(Icons.close), findsNothing);

        // RefreshIndicator in list mode
        await tester.drag(find.byType(ListView).last, const Offset(0, 300));
        await tester.pumpAndSettle();

        // Open SubFolder -> breadcrumb & PopScope
        await tester.tap(find.text('SubFolder'));
        await tester.pumpAndSettle();
        expect(find.text('SubFolder'), findsOneWidget);

        // PopScope when currentPath.length > 1
        final navState = tester.state<NavigatorState>(find.byType(Navigator).first);
        await navState.maybePop();
        await tester.pumpAndSettle();

        // Enter SubFolder again and tap root breadcrumb ('Internal Storage')
        await tester.tap(find.text('SubFolder'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Internal Storage'));
        await tester.pumpAndSettle();

        // Test processing state + move clipboard in action sheet
        final element = tester.element(find.byType(FileManagerScreen));
        final container = ProviderScope.containerOf(element);
        final notifier = container.read(fileManagerProvider.notifier);

        notifier.setClipboard([txtItem], isMove: true);
        await tester.pump();
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.text('Move Here (1)'), findsOneWidget);
        Navigator.of(tester.element(find.text('Move Here (1)'))).pop();
        await tester.pumpAndSettle();

        // New Folder dialog onSubmitted
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New Folder'));
        await tester.pumpAndSettle();
        when(() => mockLocal.createFolder(tempDir.path, 'EnteredFolder'))
            .thenAnswer((_) async => p.join(tempDir.path, 'EnteredFolder'));
        await tester.enterText(find.byType(TextField).last, 'EnteredFolder');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        // Switch to grid view
        await tester.tap(find.byTooltip('Switch to Grid View'));
        await tester.pumpAndSettle();

        // Mark txtItem as processing in grid view to render spinner
        notifier.state = notifier.state.copyWith(
          processingPaths: {txtItem.path!},
        );
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsWidgets);
        notifier.state = notifier.state.copyWith(processingPaths: {});
        await tester.pump();

        // Tap item in grid selection mode & tap directory in grid normal mode
        await tester.longPress(find.text('notes.txt'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('notes.txt'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('SubFolder'));
        await tester.pumpAndSettle();

        // Pull-to-refresh in grid view
        await tester.drag(find.byType(GridView), const Offset(0, 300));
        await tester.pumpAndSettle();

        // Switch to GDrive tab to test cloud folder properties (-1) and Share Link
        await tester.tap(find.byTooltip('Google Drive'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Switch to List View'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Properties / Info'));
        await tester.pumpAndSettle();
        expect(find.text('Not available for cloud folders'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Share'));
        await tester.pumpAndSettle();
        if (find.text('Share Web Link').evaluate().isNotEmpty) {
          await tester.tap(find.text('Share Web Link'));
          await tester.pumpAndSettle();
        }

        // Share cloud folder as Actual File -> 'No files to share.'
        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Share'));
        await tester.pumpAndSettle();
        if (find.text('Share Actual File').evaluate().isNotEmpty) {
          await tester.tap(find.text('Share Actual File'));
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();
        }

        // Error state + Retry button
        when(
          () => mockGDrive.getDirectoryContents(
            'root',
            interactive: any(named: 'interactive'),
            isRetry: any(named: 'isRetry'),
            spaces: any(named: 'spaces'),
          ),
        ).thenThrow(Exception('gdrive fail'));
        await notifier.refresh();
        await tester.pumpAndSettle();
        expect(find.text('Failed to load data'), findsOneWidget);
        when(
          () => mockGDrive.getDirectoryContents(
            'root',
            interactive: any(named: 'interactive'),
            isRetry: any(named: 'isRetry'),
            spaces: any(named: 'spaces'),
          ),
        ).thenAnswer((_) async => [gFolder]);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        // Swipe right from GDrive back to Local, then swipe right on Local to pop
        await tester.fling(
          find.byType(FileManagerScreen),
          const Offset(400, 0),
          1000,
        );
        await tester.pumpAndSettle();
        await tester.fling(
          find.byType(FileManagerScreen),
          const Offset(400, 0),
          1000,
        );
        await tester.pumpAndSettle();
        expect(find.text('Open FM'), findsOneWidget);

        // Open FM again and tap Back IconButton
        await tester.tap(find.text('Open FM'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Open FM'), findsOneWidget);
      },
    );

    test('FileManagerNotifier & OfflineFilesNotifier remaining branches', () async {
      final rootDir = FileItem(
        id: tempDir.path,
        path: tempDir.path,
        name: 'Internal Storage',
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.local,
      );
      final subA = FileItem(
        id: 'subA',
        path: p.join(tempDir.path, 'subA'),
        name: 'subA',
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.local,
      );
      final fileB = FileItem(
        id: 'fB',
        path: p.join(tempDir.path, 'b.txt'),
        name: 'b.txt',
        isDirectory: false,
        size: 10,
        systemType: FileSystemType.local,
      );
      final fileA = FileItem(
        id: 'fA',
        path: p.join(tempDir.path, 'a.txt'),
        name: 'a.txt',
        isDirectory: false,
        size: 10,
        systemType: FileSystemType.local,
      );

      // 1) _initLocalRoot error branch
      when(() => mockLocal.getRootDirectory())
          .thenThrow(Exception('root failed'));
      final errContainer = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
      );
      errContainer.read(fileManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        errContainer
            .read(fileManagerProvider)
            .tabStates[FileManagerTab.local]!
            .items
            .hasError,
        isTrue,
      );
      errContainer.dispose();

      // 2) Sort tie-breaker + loadDirectory cache hit not in currentPath
      when(() => mockLocal.getRootDirectory()).thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getDirectoryContents(tempDir.path))
          .thenAnswer((_) async => [fileB, fileA, subA]);
      when(() => mockLocal.getDirectoryContents(subA.path!))
          .thenAnswer((_) async => [fileA]);

      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
      );
      final notifier = container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Sort by type -> .txt tie-breaker compares 'a.txt' vs 'b.txt'
      notifier.setSortOption(FileManagerSortOption.type);
      final sorted = container.read(fileManagerProvider).processedItems.value!;
      expect(sorted.map((e) => e.name).toList(), ['subA', 'a.txt', 'b.txt']);

      // Populate cache for subA, navigate back to root, then load subA with forceRefresh: false
      await notifier.loadDirectory(subA);
      await notifier.navigateUp(rootDir);
      await notifier.loadDirectory(subA, forceRefresh: false);
      expect(
        container
            .read(fileManagerProvider)
            .tabStates[FileManagerTab.local]!
            .currentPath
            .last
            .id,
        'subA',
      );
      container.dispose();

      // 3) OfflineFilesNotifier prepareOfflineFileForOpening deletes existing decrypted file
      final encFile = File(p.join(tempDir.path, 'doc.txt.enc'))
        ..writeAsStringSync('encrypted');
      final decDir = Directory(p.join(tempDir.path, 'OneDecryptedFiles'))
        ..createSync(recursive: true);
      final existingDec = File(p.join(decDir.path, 'doc.txt'))
        ..writeAsStringSync('old');

      final mockCrypto = MockCryptoService();
      final mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockCrypto.decryptFileStream(any(), any(), any()))
          .thenAnswer((inv) async {
        final out = inv.positionalArguments[1] as File;
        out.writeAsStringSync('new-decrypted');
      });

      // OfflineFilesNotifier(null, ref) with activeKey mocked:
      final offlineContainer = ProviderContainer(
        overrides: [
          cryptoServiceProvider.overrideWithValue(mockCrypto),
          masterPasswordServiceProvider.overrideWithValue(mockMaster),
          offlineFilesProvider.overrideWith(
            (ref) => OfflineFilesNotifier(null, ref),
          ),
        ],
      );
      final prepared = await offlineContainer
          .read(offlineFilesProvider.notifier)
          .prepareOfflineFileForOpening(encFile.path);
      expect(prepared, existingDec.path);
      expect(File(prepared).readAsStringSync(), 'new-decrypted');
      offlineContainer.dispose();
    });
  });
}
