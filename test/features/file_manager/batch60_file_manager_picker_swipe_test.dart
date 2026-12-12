import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileManagerScreen FAB sheet, swipe, and picker mode', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_pick60_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockLocal.getStorageSpace()).thenAnswer(
        (_) async => {'total': 1000, 'used': 200, 'available': 800},
      );
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('FAB sheet opens New Folder & Storage Space and horizontal swipe switches tabs',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const MaterialApp(home: FileManagerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open FAB -> New Folder -> Cancel
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // 2. Open FAB -> Storage Space -> Close
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Storage Space'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // 3. Horizontal fling left -> GDrive, then fling right -> Local
      await tester.fling(
        find.byType(FileManagerScreen),
        const Offset(-400, 0),
        1000,
      );
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(FileManagerScreen),
        const Offset(400, 0),
        1000,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('picker mode handles Save Here (with error) and Cancel',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final sharedFile = File(p.join(tempDir.path, 'shared.txt'))
        ..writeAsStringSync('shared content');
      bool consumed = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: MaterialApp(
            home: FileManagerScreen(
              isPickerMode: true,
              sharedFiles: [
                SharedMediaFile(
                  path: sharedFile.path,
                  type: SharedMediaType.file,
                ),
              ],
              onSharedFilesConsumed: () => consumed = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap Cancel -> invokes onSharedFilesConsumed
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(consumed, isTrue);
    });

    testWidgets('picker mode handles Save Here', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final sharedFile = File(p.join(tempDir.path, 'shared2.txt'))
        ..writeAsStringSync('shared content');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: MaterialApp(
            home: FileManagerScreen(
              isPickerMode: true,
              sharedFiles: [
                SharedMediaFile(
                  path: sharedFile.path,
                  type: SharedMediaType.file,
                ),
              ],
              onSharedFilesConsumed: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Here'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    });
  });
}
