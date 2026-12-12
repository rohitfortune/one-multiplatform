import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/ui/screens/settings_screen.dart';

class _MockGDrive extends Mock implements GDriveService {}

class _MockOneDrive extends Mock implements OneDriveService {}

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockBiometricService extends Mock implements BiometricService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DrawingScreen widget tests', () {
    testWidgets('draws, switches tools, undoes, redoes, clears, and saves', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    ctx,
                    MaterialPageRoute(builder: (_) => const DrawingScreen()),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Draw a stroke on the canvas
      await tester.drag(find.byType(InteractiveViewer), const Offset(80, 60));
      await tester.pump();

      // Switch to highlighter, draw, switch to eraser, draw, back to pen
      await tester.tap(find.byIcon(Icons.brush));
      await tester.pump();
      await tester.drag(find.byType(InteractiveViewer), const Offset(50, 30));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.cleaning_services_rounded));
      await tester.pump();
      await tester.drag(find.byType(InteractiveViewer), const Offset(30, 30));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();

      // Toggle size slider
      await tester.tap(find.byIcon(Icons.line_weight));
      await tester.pump();

      // Undo & Redo
      await tester.tap(find.byIcon(Icons.undo));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.redo));
      await tester.pump();

      // Clear & Redo
      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.redo));
      await tester.pump();

      // Save
      await tester.tap(find.byIcon(Icons.check));
      await tester.pumpAndSettle();
    });

    testWidgets('renders with initialStrokes', (tester) async {
      final initial = [
        Stroke(
          points: const [Offset(50000, 50000), Offset(50050, 50050)],
          color: Colors.blue,
          strokeWidth: 4.0,
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(home: DrawingScreen(initialStrokes: initial)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DrawingScreen), findsOneWidget);
    });
  });

  group('SettingsScreen widget tests', () {
    testWidgets('renders settings sections and interacts with toggles & dialogs', (tester) async {
      final mockGDrive = _MockGDrive();
      final mockOneDrive = _MockOneDrive();
      final mockMp = _MockMasterPasswordService();
      final mockBio = _MockBiometricService();

      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockMp.activeKey).thenReturn(null);
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            masterPasswordServiceProvider.overrideWithValue(mockMp),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);

      // Toggle App Lock switch if visible
      final appLockFinder = find.text('App Lock');
      if (appLockFinder.evaluate().isNotEmpty) {
        await tester.ensureVisible(appLockFinder);
        await tester.tap(appLockFinder);
        await tester.pumpAndSettle();
      }

      // Toggle Theme Mode if visible
      final darkFinder = find.text('Dark');
      if (darkFinder.evaluate().isNotEmpty) {
        await tester.ensureVisible(darkFinder);
        await tester.tap(darkFinder);
        await tester.pumpAndSettle();
      }
    });
  });
}
