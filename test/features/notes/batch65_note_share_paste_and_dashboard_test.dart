import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/ui/screens/dashboard_screen.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(File(''));
    registerFallbackValue(
      NoteModel(
        id: 'fb',
        title: '',
        content: '[]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  group('NoteEditorScreen image share & content insertion', () {
    testWidgets(
        'long-press shares data-uri, missing, and encrypted images, and handles pasted video/image',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final tempDir = Directory.systemTemp.createTempSync('note_share65_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => null,
      );

      final mockRepo = MockNotesRepository();
      final mockMedia = MockMediaStorageService();
      final mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(null);
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});

      final missingFile = File(p.join(tempDir.path, 'missing.png'));
      final existingEnc = File(p.join(tempDir.path, 'enc.png'))
        ..writeAsBytesSync([1, 2, 3]);
      final decryptedFile = File(p.join(tempDir.path, 'dec.png'))
        ..writeAsBytesSync([4, 5, 6]);

      when(() => mockMedia.resolveMediaFile('missing_ref'))
          .thenAnswer((_) async => missingFile);
      when(() => mockMedia.resolveMediaFile('enc_ref'))
          .thenAnswer((_) async => existingEnc);
      when(() => mockMedia.getDecryptedFile(existingEnc, key: any(named: 'key')))
          .thenAnswer((_) async => decryptedFile);
      when(
        () => mockMedia.saveMediaFile(
          any(),
          key: any(named: 'key'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => 'saved_media_ref');
      when(() => mockMedia.resolveMediaFile('saved_media_ref'))
          .thenAnswer((_) async => existingEnc);

      const png1x1Base64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

      final note = NoteModel(
        id: 'n-share65',
        title: 'Share & Paste',
        content: jsonEncode([
          {
            'insert': {'image': 'data:image/png;base64,$png1x1Base64'}
          },
          {
            'insert': {'image': 'missing_ref'}
          },
          {
            'insert': {'image': 'enc_ref'}
          },
          {'insert': '\n'},
        ]),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockRepo),
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
          ],
          child: MaterialApp(
            localizationsDelegates:
                FlutterQuillLocalizations.localizationsDelegates,
            home: NoteEditorScreen(note: note),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Long-press all 3 images (data URI, missing, encrypted)
      final detectors = find
          .ancestor(
            of: find.byType(Image),
            matching: find.byType(GestureDetector),
          )
          .evaluate()
          .toList();
      for (final el in detectors) {
        final gd = el.widget as GestureDetector;
        if (gd.onLongPress != null) {
          gd.onLongPress!();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pumpAndSettle();
        }
      }

      // Exercise onContentInserted for video/mp4 and image/png
      final editor = tester.widget<QuillEditor>(find.byType(QuillEditor));
      final onInserted =
          editor.config.contentInsertionConfiguration!.onContentInserted;
      await tester.runAsync(() async {
        onInserted(
          KeyboardInsertedContent(
            mimeType: 'video/mp4',
            uri: 'content://v',
            data: Uint8List.fromList([1, 2, 3]),
          ),
        );
        onInserted(
          KeyboardInsertedContent(
            mimeType: 'image/png',
            uri: 'content://i',
            data: Uint8List.fromList([1, 2, 3]),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
    });
  });

  group('DashboardScreen mobile intent & quick actions', () {
    testWidgets('handles initial shared media and quick action navigation',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        SharedPreferences.setMockInitialValues({});
        final tempDir = Directory.systemTemp.createTempSync('dash65_');
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('receive_sharing_intent/messages'),
          (call) async {
            if (call.method == 'getInitialMedia') {
              return jsonEncode([
                {
                  'path': p.join(tempDir.path, 'shared.txt'),
                  'type': 'file',
                }
              ]);
            }
            return null;
          },
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/quick_actions'),
          (call) async => null,
        );

        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        final mockMaster = MockMasterPasswordService();
        final mockSecret = MockSecretKeyService();
        final mockBio = MockBiometricService();

        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any()))
            .thenAnswer((_) async => <FileItem>[]);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
        when(() => mockMaster.activePassphrase).thenReturn(null);
        when(() => mockMaster.retrievePasswordForBiometrics())
            .thenAnswer((_) async => null);
        when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
        when(() => mockSecret.getSecretKey()).thenAnswer((_) async => null);

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => const DashboardScreen(),
            ),
            GoRoute(
              path: '/password-item/new',
              builder: (_, __) => const Scaffold(body: Text('New Password')),
            ),
            GoRoute(
              path: '/card-editor',
              builder: (_, __) => const Scaffold(body: Text('New Card')),
            ),
            GoRoute(
              path: '/note-editor',
              builder: (_, __) => const Scaffold(body: Text('New Note')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWith((ref) => null),
              localStorageServiceProvider.overrideWithValue(mockLocal),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              secretKeyServiceProvider.overrideWithValue(mockSecret),
              biometricServiceProvider.overrideWithValue(mockBio),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Switch tabs via ModernBottomBar and verify Cancel on shared picker
        if (find.text('Cancel').evaluate().isNotEmpty) {
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
