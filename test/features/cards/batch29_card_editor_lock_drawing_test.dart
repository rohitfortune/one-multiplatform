import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class MockCardsRepository extends Mock implements CardsRepository {}

class MockCrashReportingService extends Mock implements CrashReportingService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockBiometricService extends Mock implements BiometricService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(StackTrace.empty);
  });

  group('CardEditorScreen & CardsListScreen gaps', () {
    late MockCardsRepository mockRepo;
    late MockCrashReportingService mockCrash;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockRepo = MockCardsRepository();
      mockCrash = MockCrashReportingService();
      when(() => mockCrash.logError(any(), any())).thenAnswer((_) async {});
    });

    testWidgets('CardEditorScreen expiry formatter and onEditingComplete actions',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: const MaterialApp(home: CardEditorScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Enter 2 digits into Expiry Date -> triggers _ExpiryDateFormatter auto-slash
      final expiryFinder = find.widgetWithText(TextField, 'Expiry (MM/YY)');
      await tester.enterText(expiryFinder, '12');
      await tester.pump();
      expect(find.text('12/'), findsOneWidget);

      await tester.enterText(expiryFinder, '12289');
      await tester.pump();
      expect(find.text('12/28'), findsOneWidget);

      // Trigger TextInputAction.next & done
      final titleFinder = find.byType(TextField).first;
      await tester.tap(titleFinder);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();

      final cvvFinder = find.widgetWithText(TextField, 'CVV');
      await tester.tap(cvvFinder);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    });

    testWidgets('CardsListScreen error state and auto-flip timer',
        (tester) async {
      when(() => mockRepo.getAllCards())
          .thenAnswer((_) async => throw Exception('db error'));

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            crashReportingProvider.overrideWithValue(mockCrash),
          ],
          child: const MaterialApp(home: CardsListScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed to load data'), findsOneWidget);

      // Now return a card and test auto-flip timer
      final card = PaymentCardModel(
        id: 'c1',
        title: 'My Visa',
        cardholderName: 'Alice',
        cardNumber: '4111111111111234',
        expiryDate: '12/29',
        cvv: '999',
        pin: '1234',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      when(() => mockRepo.getAllCards()).thenAnswer((_) async => [card]);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            crashReportingProvider.overrideWithValue(mockCrash),
          ],
          child: const MaterialApp(home: CardsListScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Tap card icon to flip card, then advance 5 seconds for auto-flip back
      await tester.tap(
        find.descendant(
          of: find.byType(Card),
          matching: find.byType(GestureDetector),
        ).last,
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  });

  group('AppLockOverlay biometric & reset flows', () {
    late MockMasterPasswordService mockMaster;
    late MockBiometricService mockBio;
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'setting_app_lock': true,
        'setting_biometrics': true,
      });
      mockMaster = MockMasterPasswordService();
      mockBio = MockBiometricService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenAnswer((_) async => 'secret-pass');
      when(() => mockBio.authenticate()).thenAnswer((_) async => false);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('Use Password switch and Reset Vault dialog cancel & confirm',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            databaseProvider.overrideWith((ref) => db),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const MaterialApp(
                home: AppLockOverlay(child: SizedBox()),
              );
            },
          ),
        ),
      );
      await tester.pump();
      container.read(authStateProvider.notifier).state = AuthState.authenticated;
      container.read(appLockedProvider.notifier).state = true;
      await tester.pumpAndSettle();

      // Biometric failed -> 'Use Password' button visible
      expect(find.text('Use Password'), findsOneWidget);
      await tester.tap(find.text('Use Password'));
      await tester.pumpAndSettle();

      // Open Reset Vault dialog and cancel
      await tester.tap(find.byIcon(Icons.logout_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Reset Vault?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Reset Vault?'), findsNothing);

      // Open Reset Vault dialog again and confirm Reset
      await tester.tap(find.byIcon(Icons.logout_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(container.read(databaseProvider), isNull);
    });
  });

  group('DrawingScreen gaps', () {
    testWidgets('handles empty-point strokes and eraser/highlighter/pen modes',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: DrawingScreen(
              initialStrokes: [
                Stroke(points: const [], color: Colors.red, strokeWidth: 4.0),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Highlighter, draw, then Eraser, draw, then Pen
      await tester.tap(find.byTooltip('Highlighter'));
      await tester.pump();
      await tester.dragFrom(const Offset(300, 300), const Offset(50, 50));
      await tester.pump();

      await tester.tap(find.byTooltip('Eraser'));
      await tester.pump();
      await tester.dragFrom(const Offset(320, 320), const Offset(40, 40));
      await tester.pump();

      await tester.tap(find.byTooltip('Pen'));
      await tester.pump();
    });
  });
}
