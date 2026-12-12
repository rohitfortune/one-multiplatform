import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockBiometricService extends Mock implements BiometricService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppLockOverlay unlock & lifecycle coverage', () {
    late MockMasterPasswordService mockMaster;
    late MockBiometricService mockBio;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'setting_app_lock': true,
        'setting_app_lock_timeout': '1min',
        'setting_biometrics': false,
      });
      mockMaster = MockMasterPasswordService();
      mockBio = MockBiometricService();
      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockMaster.activeHexKey).thenReturn('00' * 32);
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockMaster.unlock('wrong')).thenAnswer((_) async => false);
      when(() => mockMaster.unlock('correct-pwd')).thenAnswer((_) async => true);
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenAnswer((_) async => 'correct-pwd');
      when(() => mockBio.authenticate()).thenAnswer((_) async => true);
    });

    testWidgets('unlocks via password input and handles 1min lifecycle lock',
        (tester) async {
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const MaterialApp(
                home: AppLockOverlay(
                  child: Scaffold(body: Text('UnlockedHome')),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();

      container.read(authStateProvider.notifier).state = AuthState.authenticated;
      container.read(appLockedProvider.notifier).state = true;
      await tester.pumpAndSettle();

      // Tap Unlock -> shows password field since biometrics is disabled
      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      // Submit wrong password
      await tester.enterText(find.byType(TextField), 'wrong');
      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();

      // Submit right password
      await tester.enterText(find.byType(TextField), 'correct-pwd');
      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();
      expect(container.read(appLockedProvider), isFalse);

      // Trigger 1min paused lifecycle lock
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump(const Duration(minutes: 1, seconds: 1));
      expect(container.read(appLockedProvider), isTrue);
    });

    testWidgets('unlocks directly via biometrics when enabled', (tester) async {
      SharedPreferences.setMockInitialValues({
        'setting_app_lock': true,
        'setting_biometrics': true,
      });

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const MaterialApp(
                home: AppLockOverlay(
                  child: Scaffold(body: Text('UnlockedHome')),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();

      container.read(authStateProvider.notifier).state = AuthState.authenticated;
      container.read(appLockedProvider.notifier).state = true;
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();
      expect(container.read(appLockedProvider), isFalse);
    });
  });

  group('DrawingScreen color picker, painting, and save pop', () {
    testWidgets('draws stroke, picks color, and saves sketch result',
        (tester) async {
      String? poppedResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  poppedResult = await Navigator.of(ctx).push<String>(
                    MaterialPageRoute(builder: (_) => const DrawingScreen()),
                  );
                },
                child: const Text('OpenDraw'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenDraw'));
      await tester.pumpAndSettle();

      // Draw a stroke on canvas
      final gesture = await tester.startGesture(const Offset(400, 300));
      await gesture.moveBy(const Offset(50, 40));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      // Switch to Eraser then open color picker (auto-switches back to pen)
      await tester.tap(find.byTooltip('Eraser'));
      await tester.pump();
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).shape == BoxShape.circle,
        ).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Select Color'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Tap Save (check icon) -> pops back to OpenDraw
      await tester.tap(find.byIcon(Icons.check));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.text('OpenDraw'), findsOneWidget);
      expect(poppedResult, isNotNull);
    });
  });
}
