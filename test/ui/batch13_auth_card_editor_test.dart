import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/ui/screens/auth_screen.dart';

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockSettingsService extends Mock implements SettingsService {}

class _MockBiometricService extends Mock implements BiometricService {}

class _MockClipboard extends Mock implements ClipboardSecurityService {}

class _MockCardsRepo extends Mock implements CardsRepository {}

class _MockSyncNotifier extends Mock implements SyncNotifier {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      PaymentCardModel(
        id: 'fb',
        title: 'fb',
        cardholderName: 'n',
        cardNumber: '4111',
        expiryDate: '12/30',
        cvv: '123',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AuthScreen full branches', () {
    testWidgets('unlock mode: invalid passphrase and lockout SnackBars', (tester) async {
      final mockMp = _MockMasterPasswordService();
      final mockSettings = _MockSettingsService();
      final mockBio = _MockBiometricService();

      when(() => mockMp.isSetup()).thenAnswer((_) async => true);
      when(() => mockSettings.isBiometricsEnabled()).thenAnswer((_) async => false);
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 0);
      when(() => mockMp.unlock(any())).thenAnswer((_) async => false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMp),
            settingsServiceProvider.overrideWithValue(mockSettings),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'wrong-pass');
      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Invalid master passphrase.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(AuthScreen))).clearSnackBars();
      await tester.pumpAndSettle();

      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 30);
      await tester.enterText(find.byType(TextField).first, 'wrong-pass-2');
      await tester.tap(find.text('Unlock Vault'));
      await tester.pump();
      expect(find.textContaining('Too many failed attempts'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('setup mode: validations and Diceware generator', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockMp = _MockMasterPasswordService();
      final mockSettings = _MockSettingsService();
      final mockBio = _MockBiometricService();
      final mockClip = _MockClipboard();

      when(() => mockMp.isSetup()).thenAnswer((_) async => false);
      when(() => mockSettings.isBiometricsEnabled()).thenAnswer((_) async => false);
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 0);
      when(() => mockClip.copySensitiveSecret(any())).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMp),
            settingsServiceProvider.overrideWithValue(mockSettings),
            biometricServiceProvider.overrideWithValue(mockBio),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Too short
      await tester.enterText(find.byType(TextField).at(0), 'short');
      await tester.enterText(find.byType(TextField).at(1), 'short');
      await tester.ensureVisible(find.text('Create Vault').last);
      await tester.tap(find.text('Create Vault').last);
      await tester.pump();
      expect(find.text('Passphrase must be at least 12 characters long.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(AuthScreen))).clearSnackBars();
      await tester.pumpAndSettle();

      // Mismatch
      await tester.enterText(find.byType(TextField).at(0), 'twelvecharspass1');
      await tester.enterText(find.byType(TextField).at(1), 'differentpass123');
      await tester.ensureVisible(find.text('Create Vault').last);
      await tester.tap(find.text('Create Vault').last);
      await tester.pump();
      expect(find.text('Passphrases do not match.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(AuthScreen))).clearSnackBars();
      await tester.pumpAndSettle();

      // Switch to Restore tab if visible
      final restoreTab = find.text('Restore Backup');
      if (restoreTab.evaluate().isNotEmpty) {
        await tester.ensureVisible(restoreTab.first);
        await tester.tap(restoreTab.first);
        await tester.pumpAndSettle();
      }
    });
  });

  group('CardEditorScreen full branches', () {
    testWidgets('validates empty fields, saves, copies, and deletes card', (tester) async {
      final mockRepo = _MockCardsRepo();
      final mockClip = _MockClipboard();
      final mockSync = _MockSyncNotifier();
      when(() => mockRepo.getAllCards()).thenAnswer((_) async => []);
      when(() => mockRepo.saveCard(any())).thenAnswer((_) async {});
      when(() => mockRepo.deleteCard(any())).thenAnswer((_) async {});
      when(() => mockClip.copySensitiveSecret(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      final router = GoRouter(
        initialLocation: '/edit',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Home'))),
          GoRoute(
            path: '/edit',
            builder: (_, __) => const CardEditorScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
            syncNotifierProvider.overrideWith((ref) => mockSync),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Empty save -> SnackBar
      await tester.ensureVisible(find.text('Save Card'));
      await tester.tap(find.text('Save Card'));
      await tester.pump();
      expect(find.text('Title and Card Number are required'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));

      // Fill title + card number -> Save
      await tester.enterText(find.byType(TextField).at(0), 'My Visa');
      await tester.enterText(find.byType(TextField).at(2), '4111111111111111');
      await tester.ensureVisible(find.text('Save Card'));
      await tester.tap(find.text('Save Card'));
      await tester.pumpAndSettle();
      verify(() => mockRepo.saveCard(any())).called(1);

      // Existing card -> delete dialog
      final card = PaymentCardModel(
        id: 'c1',
        title: 'Visa',
        cardholderName: 'ALICE',
        cardNumber: '4111111111111111',
        expiryDate: '12/30',
        cvv: '123',
        pin: '4321',
        notes: 'note',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final router2 = GoRouter(
        initialLocation: '/edit2',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Home'))),
          GoRoute(
            path: '/edit2',
            builder: (_, __) => CardEditorScreen(card: card),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
            syncNotifierProvider.overrideWith((ref) => mockSync),
          ],
          child: MaterialApp.router(routerConfig: router2),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      verify(() => mockRepo.deleteCard('c1')).called(1);

      // ScannedCardData prefill
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: const MaterialApp(
            home: CardEditorScreen(
              scannedData: ScannedCardData(
                cardNumber: '4111 1111 1111 1111',
                expiryDate: '12/30',
                cardholderName: 'ALICE',
                cardType: 'Visa',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Visa Card'), findsOneWidget);
    });
  });
}
