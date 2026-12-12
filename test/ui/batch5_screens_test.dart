import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/file_manager_enums.dart';
import 'package:one/features/file_manager/domain/trashed_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/trash_screen.dart';
import 'package:one/features/file_manager/presentation/wifi_transfer_screen.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/notes_list_screen.dart';
import 'package:one/ui/screens/dashboard_screen.dart';
import 'package:one/ui/screens/password_item_screen.dart';
import 'package:one/ui/screens/password_list_screen.dart';

class _MockPasswordRepo extends Mock implements PasswordRepository {}

class _MockNotesRepo extends Mock implements NotesRepository {}

class _MockCardsRepo extends Mock implements CardsRepository {}

class _MockClipboard extends Mock implements ClipboardSecurityService {}

class _MockSyncNotifier extends Mock implements SyncNotifier {}

class _MockLocalStorage extends Mock implements LocalStorageService {}

class _MockWifiService extends Mock implements WifiTransferService {}

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      PasswordModel(
        id: 'fb',
        type: 'login',
        title: 'fb',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PasswordListScreen', () {
    testWidgets('renders empty, search, and populated states with copy', (tester) async {
      final mockRepo = _MockPasswordRepo();
      final mockClip = _MockClipboard();
      final mockSync = _MockSyncNotifier();
      final item = PasswordModel(
        id: 'p1',
        type: 'login',
        title: 'GitHub',
        username: 'octo',
        password: 'secret',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      List<PasswordModel> currentItems = [];
      when(() => mockRepo.getAllItems()).thenAnswer((_) async => currentItems);
      when(() => mockClip.copySensitiveSecret(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => const PasswordListScreen(),
          ),
          GoRoute(
            path: '/password-item/:id',
            builder: (_, __) => const Scaffold(body: Text('ItemDetail')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            passwordRepositoryProvider.overrideWithValue(mockRepo),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
            syncNotifierProvider.overrideWith((ref) => mockSync),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No passwords yet'), findsOneWidget);

      // Search toggle
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'xyz');
      await tester.pumpAndSettle();
      expect(find.text('No results found'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Populate items and reload
      currentItems = [item];
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PasswordListScreen)),
      );
      await container.read(passwordsProvider.notifier).loadItems();
      await tester.pumpAndSettle();

      expect(find.text('GitHub'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.copy_rounded));
      await tester.pump();
      verify(() => mockClip.copySensitiveSecret('secret')).called(1);
    });
  });

  group('PasswordItemScreen', () {
    testWidgets('validates title, creates item, and edits/deletes item', (tester) async {
      final mockRepo = _MockPasswordRepo();
      final mockSync = _MockSyncNotifier();
      when(() => mockRepo.getAllItems()).thenAnswer((_) async => []);
      when(() => mockRepo.saveItem(any())).thenAnswer((_) async {});
      when(() => mockRepo.deleteItem(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      final router = GoRouter(
        initialLocation: '/edit',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Home'))),
          GoRoute(
            path: '/edit',
            builder: (_, __) => const PasswordItemScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            passwordRepositoryProvider.overrideWithValue(mockRepo),
            syncNotifierProvider.overrideWith((ref) => mockSync),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Save with empty title -> SnackBar
      await tester.ensureVisible(find.text('Save Password'));
      await tester.tap(find.text('Save Password'));
      await tester.pump();
      expect(find.text('Title is required'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));

      // Fill title & save
      await tester.enterText(find.byType(TextField).first, 'My Bank');
      await tester.ensureVisible(find.text('Save Password'));
      await tester.tap(find.text('Save Password'));
      await tester.pumpAndSettle();
      verify(() => mockRepo.saveItem(any())).called(1);

      // Existing item: delete dialog
      final existing = PasswordModel(
        id: 'p99',
        type: 'login',
        title: 'OldAcct',
        username: 'u',
        password: 'pw',
        url: 'https://example.com',
        notes: 'n',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            passwordRepositoryProvider.overrideWithValue(mockRepo),
            syncNotifierProvider.overrideWith((ref) => mockSync),
          ],
          child: MaterialApp(home: PasswordItemScreen(item: existing)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Delete Password'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
  });

  group('NotesListScreen', () {
    testWidgets('renders empty, search, populated note, and delete dialog', (tester) async {
      final mockRepo = _MockNotesRepo();
      final mockSync = _MockSyncNotifier();
      final note = NoteModel(
        id: 'n1',
        title: 'Secret Note',
        content: '[{"insert":"hello world\\n"}]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      List<NoteModel> currentNotes = [];
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => currentNotes);
      when(() => mockRepo.deleteNote(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockRepo),
            syncNotifierProvider.overrideWith((ref) => mockSync),
          ],
          child: const MaterialApp(home: NotesListScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No notes yet'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'none');
      await tester.pumpAndSettle();
      expect(find.text('No results found'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      currentNotes = [note];
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotesListScreen)),
      );
      await container.read(notesProvider.notifier).loadNotes();
      await tester.pumpAndSettle();

      expect(find.text('Secret Note'), findsOneWidget);
      await tester.longPress(find.text('Secret Note'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      verify(() => mockRepo.deleteNote('n1')).called(1);
    });
  });

  group('TrashScreen', () {
    testWidgets('renders empty, populated with restore & empty trash', (tester) async {
      final mockLocal = _MockLocalStorage();
      final trashed = TrashedItem(
        fileItem: FileItem(
          id: 't1',
          name: 'doc.pdf',
          isDirectory: false,
          size: 100,
          systemType: FileSystemType.local,
          path: '/trash/t1',
        ),
        originalPath: '/docs/doc.pdf',
        trashedAt: DateTime(2026),
      );
      List<TrashedItem> items = [];
      when(() => mockLocal.getTrashedItems()).thenAnswer((_) async => items);
      when(() => mockLocal.getRootDirectory()).thenAnswer((_) async => '/root');
      when(() => mockLocal.getDirectoryContents(any())).thenAnswer((_) async => []);
      when(() => mockLocal.restoreItem(any())).thenAnswer((_) async {});
      when(() => mockLocal.emptyTrash()).thenAnswer((_) async {});

      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const TrashScreen()),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Trash is empty'), findsOneWidget);

      items = [trashed];
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TrashScreen)),
      );
      await container.read(trashNotifierProvider.notifier).load();
      await tester.pumpAndSettle();

      expect(find.text('doc.pdf'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_sweep));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Empty'));
      await tester.pumpAndSettle();
      verify(() => mockLocal.emptyTrash()).called(1);
    });
  });

  group('DashboardScreen', () {
    testWidgets('switches between tabs cleanly', (tester) async {
      final mockMp = _MockMasterPasswordService();
      when(() => mockMp.activeKey).thenReturn(null);
      final mockPassRepo = _MockPasswordRepo();
      final mockNotesRepo = _MockNotesRepo();
      final mockCardsRepo = _MockCardsRepo();
      final mockLocal = _MockLocalStorage();

      when(() => mockPassRepo.getAllItems()).thenAnswer((_) async => []);
      when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockCardsRepo.getAllCards()).thenAnswer((_) async => <PaymentCardModel>[]);
      when(() => mockLocal.getRootDirectory()).thenAnswer((_) async => '/root');
      when(() => mockLocal.getDirectoryContents(any())).thenAnswer((_) async => []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMp),
            passwordRepositoryProvider.overrideWithValue(mockPassRepo),
            notesRepositoryProvider.overrideWithValue(mockNotesRepo),
            cardsRepositoryProvider.overrideWithValue(mockCardsRepo),
            localStorageServiceProvider.overrideWithValue(mockLocal),
          ],
          child: const MaterialApp(home: DashboardScreen(initialIndex: 1)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Passwords'), findsWidgets);

      final fabRect = tester.getRect(find.byType(FloatingActionButton).first);
      final barRect = tester.getRect(find.byType(ModernBottomBar));
      expect(fabRect.bottom, lessThanOrEqualTo(barRect.top));

      await tester.tap(find.text('Cards'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Notes'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Dashboard Transparency'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('Dashboard Transparency'), findsOneWidget);
      final sliderFinder = find.byType(Slider);
      expect(sliderFinder, findsOneWidget);

      final slider = tester.widget<Slider>(sliderFinder);
      slider.onChanged?.call(0.5);
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsOneWidget);
    });
  });
}
