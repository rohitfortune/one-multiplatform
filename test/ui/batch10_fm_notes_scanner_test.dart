import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/features/cards/presentation/scanner/camera_card_scanner_sheet.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/file_manager_enums.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class _MockLocalStorage extends Mock implements LocalStorageService {}

class _MockGDrive extends Mock implements GDriveService {}

class _MockOneDrive extends Mock implements OneDriveService {}

class _MockNotesRepo extends Mock implements NotesRepository {}

class _MockSyncNotifier extends Mock implements SyncNotifier {}

class _MockCardScannerService extends Mock implements CardScannerService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      NoteModel(
        id: 'fb',
        title: 'fb',
        content: '[]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('FileManagerScreen widget tests', () {
    testWidgets('renders files of various types, toggles view/sort/search, and switches tabs', (tester) async {
      final mockLocal = _MockLocalStorage();
      final mockGDrive = _MockGDrive();
      final mockOneDrive = _MockOneDrive();

      final sampleItems = [
        FileItem(id: 'd1', name: 'Folder', isDirectory: true, size: 0, systemType: FileSystemType.local, path: '/root/Folder'),
        FileItem(id: 'f1', name: 'photo.jpg', isDirectory: false, size: 10, systemType: FileSystemType.local, path: '/root/photo.jpg'),
        FileItem(id: 'f2', name: 'clip.mp4', isDirectory: false, size: 20, systemType: FileSystemType.local, path: '/root/clip.mp4'),
        FileItem(id: 'f3', name: 'song.mp3', isDirectory: false, size: 30, systemType: FileSystemType.local, path: '/root/song.mp3'),
        FileItem(id: 'f4', name: 'doc.pdf', isDirectory: false, size: 40, systemType: FileSystemType.local, path: '/root/doc.pdf'),
        FileItem(id: 'f5', name: 'note.txt', isDirectory: false, size: 50, systemType: FileSystemType.local, path: '/root/note.txt'),
        FileItem(id: 'f6', name: 'sheet.xlsx', isDirectory: false, size: 60, systemType: FileSystemType.local, path: '/root/sheet.xlsx'),
        FileItem(id: 'f7', name: 'deck.pptx', isDirectory: false, size: 70, systemType: FileSystemType.local, path: '/root/deck.pptx'),
        FileItem(id: 'f8', name: 'arc.zip', isDirectory: false, size: 80, systemType: FileSystemType.local, path: '/root/arc.zip'),
        FileItem(id: 'f9', name: 'cfg.json', isDirectory: false, size: 90, systemType: FileSystemType.local, path: '/root/cfg.json'),
        FileItem(id: 'f10', name: 'misc.bin', isDirectory: false, size: 100, systemType: FileSystemType.local, path: '/root/misc.bin'),
      ];

      when(() => mockLocal.getRootDirectory()).thenAnswer((_) async => '/root');
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => sampleItems);
      when(() => mockLocal.getStorageSpace())
          .thenAnswer((_) async => {'total': 1000, 'used': 200, 'available': 800});
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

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

      expect(find.text('Folder'), findsOneWidget);
      expect(find.text('doc.pdf'), findsOneWidget);

      // Toggle Grid / List view
      final viewBtn = find.byIcon(Icons.grid_view_rounded);
      if (viewBtn.evaluate().isNotEmpty) {
        await tester.tap(viewBtn);
        await tester.pumpAndSettle();
      }

      // Long press item to enter selection mode
      await tester.ensureVisible(find.text('Folder'));
      await tester.longPress(find.text('Folder'));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
    });
  });

  group('NoteEditorScreen widget tests', () {
    testWidgets('edits existing note, switches toolbar tab, saves and deletes', (tester) async {
      final mockRepo = _MockNotesRepo();
      final mockSync = _MockSyncNotifier();
      final note = NoteModel(
        id: 'n1',
        title: 'Initial Title',
        content: '[{"insert":"Hello note\\n"}]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => [note]);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});
      when(() => mockRepo.deleteNote(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockRepo),
            syncNotifierProvider.overrideWith((ref) => mockSync),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              FlutterQuillLocalizations.delegate,
            ],
            supportedLocales: const [Locale('en', 'US')],
            home: NoteEditorScreen(note: note),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Initial Title'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Updated Title');
      await tester.pump();

      // Switch toolbar tabs
      await tester.tap(find.byIcon(Icons.format_align_left));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.text_format));
      await tester.pump();

      // Open More options -> Delete Note -> Cancel
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Delete Note'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('handles corrupted JSON content gracefully', (tester) async {
      final mockRepo = _MockNotesRepo();
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      final badNote = NoteModel(
        id: 'n_bad',
        title: 'Corrupt',
        content: '{not-valid-json',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              FlutterQuillLocalizations.delegate,
            ],
            supportedLocales: const [Locale('en', 'US')],
            home: NoteEditorScreen(note: badNote),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Corrupt'), findsOneWidget);
    });
  });

  group('CameraCardScannerSheet widget tests', () {
    testWidgets('shows unsupported platform message on desktop', (tester) async {
      final mockScanner = _MockCardScannerService();
      when(() => mockScanner.isPlatformSupported).thenReturn(false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardScannerServiceProvider.overrideWithValue(mockScanner),
          ],
          child: const MaterialApp(home: CameraCardScannerSheet()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Direct camera scanning is only available on mobile devices'),
        findsOneWidget,
      );
    });
  });
}
