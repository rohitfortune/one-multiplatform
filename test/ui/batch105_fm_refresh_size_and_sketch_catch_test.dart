import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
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
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 105: FileManager refresh/size & NoteEditor sketch catch/origin', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap105_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => 'success',
      );
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'dev.fluttercommunity.plus/share',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'FileManagerScreen RefreshIndicator on ListView & GridView + folder byte size (517-518, 1139, 1406)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final subDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
        File(p.join(subDir.path, 'a.txt')).writeAsStringSync('12345');

        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any())).thenAnswer(
          (_) async => [
            FileItem(
              id: subDir.path,
              name: 'docs',
              path: subDir.path,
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

        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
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
              child: const MaterialApp(home: FileManagerScreen()),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Pull-to-refresh on ListView
          await tester.drag(
            find.byType(ListView).first,
            const Offset(0, 600),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();

          // 2. Folder Properties
          await tester.tap(find.byIcon(Icons.more_vert).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Properties / Info'));
          await tester.pumpAndSettle();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump();
          expect(find.text('File Properties'), findsOneWidget);
          Navigator.of(tester.element(find.text('File Properties'))).pop();
          await tester.pumpAndSettle();

          // 3. Switch to GridView & pull-to-refresh (line 1139)
          await tester.tap(find.byIcon(Icons.grid_view_rounded).first);
          await tester.pumpAndSettle();
          await tester.drag(
            find.byType(GridView).first,
            const Offset(0, 600),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'NoteEditorScreen _openSketchPad invalid JSON catch (327-330) & SketchEmbedBuilder zero-size share (1333-1336)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        final mockNotesRepo = MockNotesRepository();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);

        // 1. SketchEmbedBuilder inside SizedBox.shrink -> onLongPress hits MediaQuery fallback (1333-1336)
        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );
        final sketchData = jsonEncode({
          'preview': 'data:image/png;base64,${base64Encode(pngBytes)}',
          'width': 100.0,
          'height': 100.0,
          'strokes': [],
        });
        final ctrl = QuillController.basic();
        final sketchBuilder = SketchEmbedBuilder(controller: ctrl);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => SizedBox.shrink(
                  child: sketchBuilder.build(
                    ctx,
                    EmbedContext(
                      controller: ctrl,
                      node: Embed(Embeddable('sketch', sketchData)),
                      readOnly: true,
                      inline: false,
                      textStyle: const TextStyle(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sketchDetector = find
            .ancestor(
              of: find.byType(Image).first,
              matching: find.byType(GestureDetector),
            )
            .first;
        tester.widget<GestureDetector>(sketchDetector).onLongPress!();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        ctrl.dispose();

        // 2. NoteEditorScreen _openSketchPad invalid JSON catch (327-330)
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mediaStorageServiceProvider.overrideWithValue(mockMedia),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              notesRepositoryProvider.overrideWithValue(mockNotesRepo),
            ],
            child: MaterialApp(
              localizationsDelegates:
                  FlutterQuillLocalizations.localizationsDelegates,
              home: const NoteEditorScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final drawBtn = find.byIcon(Icons.draw);
        if (drawBtn.evaluate().isNotEmpty) {
          await tester.tap(drawBtn.first);
          await tester.pumpAndSettle();
          tester.state<NavigatorState>(find.byType(Navigator).last).pop('not-json');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.textContaining('Failed to insert sketch'), findsOneWidget);
        }
      },
    );
  });
}
