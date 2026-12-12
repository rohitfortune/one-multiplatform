import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/router.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/notes_list_screen.dart';
import 'package:one/ui/screens/password_list_screen.dart';

class _FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> data;
  _FakeSecureStorage([Map<String, String>? initial]) : data = initial ?? {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => data[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => data.remove(key);
}

class _MockPasswordRepo extends Mock implements PasswordRepository {}

class _MockNotesRepo extends Mock implements NotesRepository {}

class _MockCrash extends Mock implements CrashReportingService {}

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(StackTrace.empty);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Batch 11 100% wins', () {
    test('MasterPasswordService 10+ attempts lockout and missing secret key on rekey', () async {
      final storage = _FakeSecureStorage();
      final crypto = CryptoService();
      final sk = SecretKeyService(storage: storage);
      final mp = MasterPasswordService(crypto, sk, storage: storage);

      // Missing secret key throws StateError on rekey
      await expectLater(() => mp.rekeyMasterPassword('newpass'), throwsStateError);

      // Setup vault, then simulate 9 failed attempts -> 10th triggers 5-min lockout
      await sk.generateAndSaveSecretKey();
      await mp.setupMasterPassword('correct-pass');
      mp.lock();
      storage.data['master_password_failed_attempts'] = '9';
      expect(await mp.unlock('wrong-pass'), isFalse);
      expect(await mp.getRemainingLockoutSeconds(), greaterThan(60));
    });

    test('PasswordModel.copyWith without title & NfcCardReaderService unsupported readCard', () async {
      final m = PasswordModel(
        id: '1',
        type: 'login',
        title: 'Title',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(m.copyWith(username: 'bob').title, 'Title');

      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final nfc = NfcCardReaderService();
      expect(await nfc.readCard(), isNull);
    });

    testWidgets('PasswordListScreen tap, empty password copy, FAB, and error state', (tester) async {
      final mockRepo = _MockPasswordRepo();
      final mockCrash = _MockCrash();
      when(() => mockCrash.logError(any(), any())).thenAnswer((_) async {});
      final item = PasswordModel(
        id: 'p1',
        type: 'login',
        title: 'NoPass',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      when(() => mockRepo.getAllItems()).thenAnswer((_) async => [item]);

      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const PasswordListScreen()),
          GoRoute(
            path: '/password-item/:id',
            builder: (_, s) => Scaffold(body: Text('Item ${s.pathParameters['id']}')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            passwordRepositoryProvider.overrideWithValue(mockRepo),
            crashReportingProvider.overrideWithValue(mockCrash),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Copy when password is null
      await tester.tap(find.byIcon(Icons.copy_rounded));
      await tester.pump();
      expect(find.text('No password to copy'), findsOneWidget);

      // Tap item -> navigate
      await tester.tap(find.text('NoPass'));
      await tester.pumpAndSettle();
      expect(find.text('Item p1'), findsOneWidget);

      // Pop back and tap FAB
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('Item new'), findsOneWidget);

      // Error state
      router.pop();
      await tester.pumpAndSettle();
      when(() => mockRepo.getAllItems()).thenThrow(Exception('fail'));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PasswordListScreen)),
      );
      await container.read(passwordsProvider.notifier).loadItems();
      await tester.pumpAndSettle();
      expect(find.text('Failed to load data'), findsOneWidget);
    });

    testWidgets('NotesListScreen tap, cancel delete, FAB, and error state', (tester) async {
      final mockRepo = _MockNotesRepo();
      final mockCrash = _MockCrash();
      when(() => mockCrash.logError(any(), any())).thenAnswer((_) async {});
      final note = NoteModel(
        id: 'n1',
        title: 'My Note',
        content: '[{"insert":"hi\\n"}]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => [note]);

      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const NotesListScreen()),
          GoRoute(
            path: '/note-editor',
            builder: (_, s) => Scaffold(body: Text('Editor ${s.extra != null}')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockRepo),
            crashReportingProvider.overrideWithValue(mockCrash),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Cancel delete dialog
      await tester.longPress(find.text('My Note'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Tap note -> navigate
      await tester.tap(find.text('My Note'));
      await tester.pumpAndSettle();
      expect(find.text('Editor true'), findsOneWidget);

      // Pop back and tap FAB
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('Editor false'), findsOneWidget);

      // Error state
      router.pop();
      await tester.pumpAndSettle();
      when(() => mockRepo.getAllNotes()).thenThrow(Exception('fail'));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NotesListScreen)),
      );
      await container.read(notesProvider.notifier).loadNotes();
      await tester.pumpAndSettle();
      expect(find.text('Failed to load data'), findsOneWidget);
    });

    testWidgets('routerProvider errorBuilder Return to Dashboard button', (tester) async {
      final mockMp = _MockMasterPasswordService();
      when(() => mockMp.isSetup()).thenAnswer((_) async => true);
      when(() => mockMp.activeKey).thenReturn(null);
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 0);

      final container = ProviderContainer(
        overrides: [
          masterPasswordServiceProvider.overrideWithValue(mockMp),
          authStateProvider.overrideWith((ref) => AuthState.authenticated),
        ],
      );
      addTearDown(container.dispose);

      final router = container.read(routerProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();

      router.go('/unknown-route-123');
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Return to Dashboard'));
      await tester.pump();
      expect(router.routerDelegate.currentConfiguration.uri.path, '/dashboard');
    });
  });
}
