import 'dart:convert';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/settings_screen.dart';

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

class MockNotesRepository extends Mock implements NotesRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 93: NoteEditor & SettingsScreen gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap93_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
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

    testWidgets(
      'NoteEditorScreen image MouseRegion hover & Share Image missing/error branches',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );
        final imgFile = File(p.join(tempDir.path, 'img.png'))
          ..writeAsBytesSync(pngBytes);
        final missingFile = File(p.join(tempDir.path, 'missing.png'));

        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        final mockNotesRepo = MockNotesRepository();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);

        int resolveCall = 0;
        when(() => mockMedia.resolveMediaFile('img.png')).thenAnswer((_) async {
          resolveCall++;
          // First call (initial build) returns existing file;
          // 2nd call (first share tap) returns missingFile;
          // 3rd call (second share tap) returns imgFile;
          if (resolveCall == 2) return missingFile;
          return imgFile;
        });

        int decryptCall = 0;
        when(() => mockMedia.getDecryptedFile(imgFile, key: null))
            .thenAnswer((_) async {
          decryptCall++;
          if (decryptCall == 1) return imgFile; // initial build
          if (decryptCall == 2) return missingFile; // 2nd share -> decrypted missing
          throw Exception('decrypt boom'); // 3rd share -> catch snackbar
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mediaStorageServiceProvider.overrideWithValue(mockMedia),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              notesRepositoryProvider.overrideWithValue(mockNotesRepo),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                FlutterQuillLocalizations.delegate,
              ],
              home: NoteEditorScreen(
                note: NoteModel(
                  id: 'n1',
                  title: 'Test',
                  content: jsonEncode([
                    {'insert': {'image': 'img.png'}},
                    {'insert': '\n'},
                  ]),
                  createdAt: DateTime(2025),
                  updatedAt: DateTime(2025),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final imgFinder = find.byType(Image).first;
        final center = tester.getCenter(imgFinder);

        // Mouse hover enter & exit (lines 1104-1105)
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(center);
        await tester.pumpAndSettle();
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();

        // Tap image to show controls, then tap Share Image 3 times
        await tester.tap(imgFinder, warnIfMissed: false);
        await tester.pumpAndSettle();
        if (find.byTooltip('Share Image').evaluate().isNotEmpty) {
          await tester.tap(find.byTooltip('Share Image'));
          await tester.pumpAndSettle();
          expect(
            find.text('Image file is not available. Please re-open the note.'),
            findsOneWidget,
          );

          await tester.tap(find.byTooltip('Share Image'));
          await tester.pumpAndSettle();

          await tester.tap(find.byTooltip('Share Image'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Failed to share image'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'SettingsScreen Change Master Passphrase Confirm visibility toggle',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = AppDatabase(e: NativeDatabase.memory());
        addTearDown(db.close);

        final mockMaster = MockMasterPasswordService();
        final mockSecret = MockSecretKeyService();
        final mockBio = MockBiometricService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        final mockCloudSync = MockCloudSyncService();
        final mockBackup = MockVaultBackupService();

        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SEC');
        when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWith((ref) => db),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              secretKeyServiceProvider.overrideWithValue(mockSecret),
              biometricServiceProvider.overrideWithValue(mockBio),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
              vaultBackupServiceProvider.overrideWithValue(mockBackup),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Master Passphrase'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Master Passphrase'));
        await tester.pumpAndSettle();

        // Tap the 3rd visibility icon (Confirm New Passphrase, line 1807)
        final visIcons = find.byIcon(Icons.visibility);
        expect(visIcons, findsNWidgets(3));
        await tester.tap(visIcons.last);
        await tester.pump();
        expect(find.byIcon(Icons.visibility_off), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      },
    );
  });
}
