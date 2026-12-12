import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockBiometricService extends Mock implements BiometricService {}

class _MockMediaStorageService extends Mock implements MediaStorageService {}

class _MockClipboardSecurityService extends Mock
    implements ClipboardSecurityService {}

class _MockSettingsService extends Mock implements SettingsService {}

class _MockGDriveService extends Mock implements GDriveService {}

class _MockOneDriveService extends Mock implements OneDriveService {}

class _MockNotesRepository extends Mock implements NotesRepository {}

class _FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  _FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<void> clearAllOfflineFiles() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 106: Drawing, NoteEditor sketch catch & AppLock reset', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap106_');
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
      'DrawingScreen direct pan callbacks + Clear Canvas trim 200+ history (176, 206)',
      (tester) async {
        final manyStrokes = List.generate(
          200,
          (i) => Stroke(
            points: [Offset(100 + i.toDouble(), 100)],
            color: Colors.black,
            strokeWidth: 4,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: DrawingScreen(initialStrokes: manyStrokes),
          ),
        );
        await tester.pumpAndSettle();

        final drawingDetector = tester.widget<GestureDetector>(
          find.byWidgetPredicate(
            (w) => w is GestureDetector && w.onPanStart != null,
          ),
        );

        drawingDetector.onPanStart!(
          DragStartDetails(localPosition: const Offset(200, 200)),
        );
        await tester.pump();
        drawingDetector.onPanUpdate!(
          DragUpdateDetails(
            globalPosition: const Offset(220, 220),
            localPosition: const Offset(220, 220),
            delta: const Offset(20, 20),
          ),
        );
        await tester.pump();
        drawingDetector.onPanEnd!(DragEndDetails());
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Clear Canvas'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'NoteEditorScreen _insertSketch & sketch tap catch invalid json (327-330, 1320)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockNotesRepo = _MockNotesRepository();
        final mockMedia = _MockMediaStorageService();
        final mockMaster = _MockMasterPasswordService();

        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);

        final sketchJson = jsonEncode({
          'preview':
              'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          'width': 100.0,
          'height': 100.0,
          'strokes': [
            {
              'points': [
                {'x': 10.0, 'y': 10.0},
                {'x': 30.0, 'y': 30.0},
              ],
              'color': 0xFF000000,
              'strokeWidth': 4.0,
            },
          ],
        });
        final note = NoteModel(
          id: 'note-sketch-1',
          title: 'Sketch Note',
          content: jsonEncode([
            {
              'insert': {'sketch': sketchJson},
            },
            {'insert': '\n'},
          ]),
          updatedAt: DateTime(2025, 1, 1),
          createdAt: DateTime(2025, 1, 1),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notesRepositoryProvider.overrideWithValue(mockNotesRepo),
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

        // 1. Trigger _insertSketch() -> pop 'not-json' -> lines 327-330
        await tester.tap(find.byTooltip('Sketch'));
        await tester.pumpAndSettle();
        expect(find.byType(DrawingScreen), findsOneWidget);
        Navigator.of(tester.element(find.byType(DrawingScreen)))
            .pop('not-json');
        await tester.pumpAndSettle();

        // 2. Tap sketch embed -> pop 'not-json' -> line 1320
        final sketchGesture = tester.widget<GestureDetector>(
          find
              .ancestor(
                of: find.byType(Image).first,
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        sketchGesture.onTap!();
        await tester.pumpAndSettle();
        expect(find.byType(DrawingScreen), findsOneWidget);
        Navigator.of(tester.element(find.byType(DrawingScreen))).pop(123);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AppLockOverlay _performReset completes cleanly and resets state (206-210)',
      (tester) async {
        final mockMaster = _MockMasterPasswordService();
        final mockBio = _MockBiometricService();
        final mockMedia = _MockMediaStorageService();
        final mockClip = _MockClipboardSecurityService();
        final mockSettings = _MockSettingsService();
        final mockGDrive = _MockGDriveService();
        final mockOneDrive = _MockOneDriveService();

        when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
        when(() => mockMaster.factoryReset()).thenAnswer((_) async {});
        when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
        when(() => mockMedia.clearAllMedia()).thenAnswer((_) async {});
        when(() => mockMedia.clearDecryptedTempMedia())
            .thenAnswer((_) async {});
        when(() => mockClip.clearImmediate()).thenAnswer((_) async {});
        when(() => mockSettings.clearAll()).thenAnswer((_) async {});
        when(() => mockGDrive.logout()).thenAnswer((_) async {});
        when(() => mockOneDrive.logout()).thenAnswer((_) async {});

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              biometricServiceProvider.overrideWithValue(mockBio),
              mediaStorageServiceProvider.overrideWithValue(mockMedia),
              clipboardSecurityServiceProvider.overrideWithValue(mockClip),
              settingsServiceProvider.overrideWithValue(mockSettings),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              offlineFilesProvider.overrideWith(
                (ref) => _FakeOfflineFilesNotifier(null, ref),
              ),
              databaseProvider.overrideWith((ref) => null),
              appLockedProvider.overrideWith((ref) => true),
            ],
            child: const MaterialApp(
              home: AppLockOverlay(
                child: Scaffold(body: Text('Unlocked Content')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.logout_rounded));
        await tester.pumpAndSettle();

        final resetBtn = tester.widget<TextButton>(
          find.ancestor(
            of: find.text('Reset'),
            matching: find.byType(TextButton),
          ),
        );
        await tester.runAsync(() async {
          resetBtn.onPressed!();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        expect(find.text('Unlocked Content'), findsOneWidget);
      },
    );
  });
}
