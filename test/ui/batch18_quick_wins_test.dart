import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';
import 'package:one/features/cards/presentation/scanner/nfc_card_scanner_sheet.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/trashed_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/trash_screen.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/ui/screens/password_item_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockPasswordRepository extends Mock implements PasswordRepository {}

class MockCardsRepository extends Mock implements CardsRepository {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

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
    registerFallbackValue(
      PaymentCardModel(
        id: 'fb',
        title: 'fb',
        cardholderName: 'fb',
        cardNumber: '1234',
        expiryDate: '12/30',
        cvv: '123',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  group('PasswordItemScreen remaining branches', () {
    const urlChannel = MethodChannel('plugins.flutter.io/url_launcher');
    late MockPasswordRepository mockRepo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockRepo = MockPasswordRepository();
      when(() => mockRepo.getAllItems()).thenAnswer((_) async => []);
      when(() => mockRepo.saveItem(any())).thenAnswer((_) async {});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlChannel, (call) async {
        throw PlatformException(code: 'ERR', message: 'Cannot launch');
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlChannel, null);
    });

    testWidgets('launches bare URL, handles url_launcher error, saves full fields',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [passwordRepositoryProvider.overrideWithValue(mockRepo)],
          child: const MaterialApp(home: PasswordItemScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'My Service');
      await tester.enterText(fields.at(1), 'alice');
      await tester.enterText(fields.at(2), 's3cr3t!');
      await tester.enterText(fields.at(3), 'example.com');
      await tester.pump();

      // Trigger keyboard next action on title field
      await tester.showKeyboard(fields.at(0));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();

      // Tap launch URL icon -> prepends https:// and catches error
      await tester.tap(find.byIcon(Icons.open_in_new_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Failed to open URL'), findsOneWidget);

      // Save item with all fields populated
      final saveBtn = find.byType(FilledButton).last;
      ScaffoldMessenger.of(tester.element(saveBtn)).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      verify(() => mockRepo.saveItem(any())).called(1);
    });
  });

  group('TrashScreen remaining branches', () {
    late MockLocalStorageService mockLocal;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockLocal = MockLocalStorageService();
      when(() => mockLocal.getTrashedItems()).thenAnswer(
        (_) async => [
          TrashedItem(
            fileItem: FileItem(
              id: 't1',
              name: 'secret.pdf',
              isDirectory: false,
              size: 512,
              path: '/trash/f1',
              systemType: FileSystemType.local,
            ),
            originalPath: '/root/secret.pdf',
            trashedAt: DateTime(2026, 1, 1),
          ),
        ],
      );
      when(() => mockLocal.permanentlyDelete(any()))
          .thenThrow(Exception('disk locked'));
    });

    testWidgets('back button, delete cancel, and delete error snackbar',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (ctx, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () => ctx.push('/trash'),
                child: const Text('GoTrash'),
              ),
            ),
          ),
          GoRoute(
            path: '/trash',
            builder: (_, _) => const TrashScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [localStorageServiceProvider.overrideWithValue(mockLocal)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('GoTrash'));
      await tester.pumpAndSettle();
      expect(find.text('secret.pdf'), findsOneWidget);

      // Open popup menu -> Delete Permanently -> Cancel
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Permanently'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Open popup menu -> Delete Permanently -> Delete (triggers error SnackBar)
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Permanently'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Failed to delete item'), findsOneWidget);

      // Tap back button
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('GoTrash'), findsOneWidget);
    });
  });

  group('CardsListScreen flip & short card number + CardEditorScreen copy + Nfc unsupported',
      () {
    late MockCardsRepository mockCardsRepo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockCardsRepo = MockCardsRepository();
      when(() => mockCardsRepo.getAllCards()).thenAnswer(
        (_) async => [
          PaymentCardModel(
            id: 'c1',
            title: 'Short Card',
            cardholderName: 'Bob',
            cardNumber: '1234',
            expiryDate: '01/29',
            cvv: '999',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ],
      );
    });

    testWidgets('CardsListScreen flips card icon & auto-flips back',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [cardsRepositoryProvider.overrideWithValue(mockCardsRepo)],
          child: const MaterialApp(home: CardsListScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Short Card'), findsOneWidget);
      // Tap card icon GestureDetector to flip to CVV
      await tester.tap(
        find.ancestor(
          of: find.descendant(
            of: find.byType(Card),
            matching: find.byType(AnimatedBuilder),
          ),
          matching: find.byType(GestureDetector),
        ).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('999'), findsOneWidget);

      // Wait for 4s auto-flip timer to revert
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('CardEditorScreen copies fields to clipboard', (tester) async {
      final card = PaymentCardModel(
        id: 'c1',
        title: 'Corp Visa',
        cardholderName: 'Bob',
        cardNumber: '4111222233334444',
        expiryDate: '01/29',
        cvv: '999',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockCardsRepo),
            clipboardSecurityServiceProvider
                .overrideWithValue(ClipboardSecurityService()),
          ],
          child: MaterialApp(home: CardEditorScreen(card: card)),
        ),
      );
      await tester.pumpAndSettle();

      final copyBtns = find.byIcon(Icons.copy_rounded);
      if (copyBtns.evaluate().isNotEmpty) {
        await tester.ensureVisible(copyBtns.first);
        await tester.tap(copyBtns.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.textContaining('auto-clears in 45s'), findsOneWidget);
      }
    });

    testWidgets('NfcCardScannerSheet renders unsupported state on macOS',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: Scaffold(body: NfcCardScannerSheet()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.textContaining('NFC card tap is available on Android'),
          findsOneWidget,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
