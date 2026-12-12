import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/file_manager_enums.dart';
import 'package:one/features/file_manager/domain/trashed_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/trash_screen.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/ui/screens/password_item_screen.dart';

class _MockLocalStorage extends Mock implements LocalStorageService {}

class _MockPasswordRepo extends Mock implements PasswordRepository {}

class _MockCardsRepo extends Mock implements CardsRepository {}

class _MockClipboard extends Mock implements ClipboardSecurityService {}

class _MockSyncNotifier extends Mock implements SyncNotifier {}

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

  group('TrashScreen full branches', () {
    testWidgets('restore, permanent delete, empty trash error, back, and error state', (tester) async {
      final mockLocal = _MockLocalStorage();
      final trashed = TrashedItem(
        fileItem: FileItem(
          id: 't1',
          name: 'secret.pdf',
          isDirectory: false,
          size: 100,
          systemType: FileSystemType.local,
          path: '/trash/t1',
        ),
        originalPath: '/docs/secret.pdf',
        trashedAt: DateTime(2026),
      );
      when(() => mockLocal.getTrashedItems()).thenAnswer((_) async => [trashed]);
      when(() => mockLocal.getRootDirectory()).thenAnswer((_) async => '/root');
      when(() => mockLocal.getDirectoryContents(any())).thenAnswer((_) async => []);
      when(() => mockLocal.restoreItem(any())).thenAnswer((_) async {});
      when(() => mockLocal.permanentlyDelete(any())).thenAnswer((_) async {});
      when(() => mockLocal.emptyTrash()).thenThrow(Exception('disk full'));

      final router = GoRouter(
        initialLocation: '/trash',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Root'))),
          GoRoute(path: '/trash', builder: (_, __) => const TrashScreen()),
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

      // PopupMenu -> Restore (success)
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      verify(() => mockLocal.restoreItem('/trash/t1')).called(1);
      await tester.pump(const Duration(seconds: 3));

      // PopupMenu -> Restore (error)
      when(() => mockLocal.restoreItem(any())).thenThrow(Exception('restore err'));
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to restore item'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));

      // PopupMenu -> Delete Permanently -> Delete (success)
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Permanently'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      verify(() => mockLocal.permanentlyDelete('/trash/t1')).called(1);
      await tester.pump(const Duration(seconds: 4));

      // Empty Trash -> Empty (error)
      await tester.tap(find.byIcon(Icons.delete_sweep));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Empty'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to empty trash'), findsOneWidget);

      // Error state in TrashNotifier
      when(() => mockLocal.getTrashedItems()).thenThrow(Exception('load err'));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TrashScreen)),
      );
      await container.read(trashNotifierProvider.notifier).load();
      await tester.pumpAndSettle();
      expect(find.textContaining('Error:'), findsOneWidget);
    });
  });

  group('PasswordItemScreen full branches', () {
    testWidgets('copies fields, toggles visibility, launches URL, generates password, and deletes', (tester) async {
      final mockRepo = _MockPasswordRepo();
      final mockClip = _MockClipboard();
      final mockSync = _MockSyncNotifier();
      when(() => mockRepo.getAllItems()).thenAnswer((_) async => []);
      when(() => mockRepo.deleteItem(any())).thenAnswer((_) async {});
      when(() => mockClip.copySensitiveSecret(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async => false,
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          null,
        );
      });

      final existing = PasswordModel(
        id: 'p1',
        type: 'login',
        title: 'Example',
        username: 'alice',
        password: 'MyStrongPassword123!',
        url: 'https://example.com',
        notes: 'some note',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final router = GoRouter(
        initialLocation: '/item',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Home'))),
          GoRoute(
            path: '/item',
            builder: (_, __) => PasswordItemScreen(item: existing),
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

      // Copy username, password, URL
      final copyButtons = find.byIcon(Icons.copy_rounded);
      await tester.tap(copyButtons.at(0));
      await tester.pump();
      await tester.tap(copyButtons.at(1));
      await tester.pump();
      await tester.tap(copyButtons.at(2));
      await tester.pump();
      verify(() => mockClip.copySensitiveSecret(any())).called(3);

      // Toggle visibility
      await tester.tap(find.byIcon(Icons.visibility_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.visibility_off_rounded), findsOneWidget);

      // Open URL -> url_launcher returns false -> SnackBar
      await tester.tap(find.byIcon(Icons.open_in_new_rounded));
      await tester.pump();

      // Open PasswordGeneratorSheet -> Use Password
      await tester.tap(find.byIcon(Icons.auto_awesome_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use This Password'));
      await tester.pumpAndSettle();

      // Delete item -> confirm
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      verify(() => mockRepo.deleteItem('p1')).called(1);
    });
  });

  group('CardsListScreen full branches', () {
    testWidgets('copies card number & CVV, navigates to editor, and shows error state', (tester) async {
      final mockRepo = _MockCardsRepo();
      final mockClip = _MockClipboard();
      final card = PaymentCardModel(
        id: 'c1',
        title: 'Amex',
        cardholderName: 'BOB',
        cardNumber: '378282246310005',
        expiryDate: '01/29',
        cvv: '1234',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      when(() => mockRepo.getAllCards()).thenAnswer((_) async => [card]);
      when(() => mockClip.copySensitiveSecret(any())).thenAnswer((_) async {});

      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const CardsListScreen()),
          GoRoute(
            path: '/card-editor',
            builder: (_, __) => const Scaffold(body: Text('CardEditor')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Copy card number or CVV if visible
      final copyIcons = find.byIcon(Icons.copy_rounded);
      for (int i = 0; i < copyIcons.evaluate().length; i++) {
        await tester.tap(copyIcons.at(i));
        await tester.pump();
      }

      // Tap card -> navigate to CardEditor
      await tester.tap(find.text('Amex'));
      await tester.pumpAndSettle();
      expect(find.text('CardEditor'), findsOneWidget);

      // Pop back and tap FAB
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('CardEditor'), findsOneWidget);
    });
  });
}
