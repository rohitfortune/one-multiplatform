import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/ui/screens/settings_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockNotesRepository extends Mock implements NotesRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsScreen post-rekey sync notice & Recover Vault', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late MockCloudSyncService mockSync;
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'setting_theme_mode': 'system',
        'setting_haptic_level': 'light',
        'setting_telemetry_enabled': false,
        'setting_sync_provider': 'gdrive',
        'setting_auto_sync': false,
        'setting_app_lock': false,
        'setting_biometrics': false,
      });
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      mockSync = MockCloudSyncService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockMaster.unlock('old-pass')).thenAnswer((_) async => true);
      when(() => mockMaster.rekeyMasterPassword(any(), db: any(named: 'db')))
          .thenAnswer((_) async {});
      when(() => mockMaster.storePasswordForBiometrics(any()))
          .thenAnswer((_) async {});
      when(() => mockSecret.getSecretKey())
          .thenAnswer((_) async => 'SECRET-KEY-123');
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockSync.uploadSecretKeyEnvelope(any()))
          .thenAnswer((_) async {});
    });

    tearDown(() async {
      await db.close();
    });

    Widget wrapSettings() {
      return ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          masterPasswordServiceProvider.overrideWithValue(mockMaster),
          secretKeyServiceProvider.overrideWithValue(mockSecret),
          biometricServiceProvider.overrideWithValue(mockBio),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          cloudSyncServiceProvider.overrideWithValue(mockSync),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      );
    }

    testWidgets(
        'post-rekey sync failure opens Cloud Sync Notice and Overwrite Cloud succeeds',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      when(() => mockSync.sync(
            onBeforeRestore: any(named: 'onBeforeRestore'),
            isDatabaseEmpty: any(named: 'isDatabaseEmpty'),
            interactive: any(named: 'interactive'),
          )).thenThrow(Exception('sync failed'));
      when(() => mockSync.forceBackup(interactive: any(named: 'interactive')))
          .thenAnswer((_) async {});

      await tester.pumpWidget(wrapSettings());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Master Passphrase'));
      await tester.pumpAndSettle();

      // Enter old passphrase, new strong passphrase, confirm
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), 'old-pass');
      await tester.enterText(fields.at(1), 'CorrectHorseBattery99!');
      await tester.enterText(fields.at(2), 'CorrectHorseBattery99!');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update Passphrase'));
      await tester.pumpAndSettle();

      // Cloud Sync Notice dialog should appear
      expect(find.text('Cloud Sync Notice'), findsOneWidget);
      await tester.tap(find.text('Overwrite Cloud'));
      await tester.pumpAndSettle();

      expect(
        find.text('Google Drive backup updated with new master passphrase!'),
        findsOneWidget,
      );
    });

    testWidgets('Recover Lost Vault Data dialog handles error and success',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      when(() => mockSync.recoverRecordsWithPreviousPassphrase(
            oldPassphrase: 'wrong',
          )).thenThrow(Exception('Invalid old passphrase'));
      when(() => mockSync.recoverRecordsWithPreviousPassphrase(
            oldPassphrase: 'right',
          )).thenAnswer((_) async => 4);

      await tester.pumpWidget(wrapSettings());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Recover Previous Data'));
      await tester.pumpAndSettle();

      final dialogField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogField, 'wrong');
      await tester.tap(find.text('Recover Data'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Invalid old passphrase'), findsOneWidget);

      await tester.enterText(dialogField, 'right');
      await tester.tap(find.text('Recover Data'));
      await tester.pumpAndSettle();
      expect(find.text('Vault Data Recovered'), findsOneWidget);
    });
  });

  group('NoteEditorScreen image & sketch embeds', () {
    testWidgets('renders missing local image and sketch embed cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockNotesRepo = MockNotesRepository();
      final deltaJson = jsonEncode([
        {'insert': 'Header\n'},
        {
          'insert': {'image': '/tmp/definitely_missing_image_999.png'}
        },
        {'insert': '\n'},
        {
          'insert': {
            'sketch': jsonEncode([
              {
                'color': 4294901760,
                'strokeWidth': 3.0,
                'points': [
                  {'x': 10.0, 'y': 10.0},
                  {'x': 50.0, 'y': 50.0},
                ],
              }
            ]),
          }
        },
        {'insert': '\n'},
      ]);

      final note = NoteModel(
        id: 'n-embed',
        title: 'Embed Note',
        content: deltaJson,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockNotesRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              FlutterQuillLocalizations.delegate,
            ],
            home: NoteEditorScreen(note: note),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Embed Note'), findsOneWidget);
    });
  });
}
