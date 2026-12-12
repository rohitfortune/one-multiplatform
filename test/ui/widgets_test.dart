import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one/core/theme.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/ui/screens/user_manual_screen.dart';
import 'package:one/ui/widgets/cloud_icons.dart';
import 'package:one/ui/widgets/password_generator_sheet.dart';

void main() {
  group('UserManualScreen Widget Tests', () {
    testWidgets('UserManualScreen displays all documentation sections', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const UserManualScreen(),
        ),
      );

      expect(find.text('User Manual'), findsOneWidget);
      expect(find.text('Master Password'), findsOneWidget);
      expect(find.text('Cloud Synchronization'), findsOneWidget);
      expect(find.text('Password Vault'), findsOneWidget);
      expect(find.text('Secure Notes & Drawings'), findsOneWidget);
      expect(find.text('Payment Cards Vault'), findsOneWidget);
      expect(find.text('Media & File Manager'), findsOneWidget);
      expect(find.text('Wi-Fi File Transfer'), findsOneWidget);
      expect(find.text('Biometric Authentication'), findsOneWidget);
    });
  });

  group('CloudIcons Widget Tests', () {
    testWidgets('GDriveIcon and OneDriveIcon render correctly with custom sizes', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                GDriveIcon(size: 32),
                OneDriveIcon(size: 40),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(GDriveIcon), findsOneWidget);
      expect(find.byType(OneDriveIcon), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);

      final customPaints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      for (final cp in customPaints) {
        if (cp.painter != null) {
          expect(cp.painter!.shouldRepaint(cp.painter!), isFalse);
        }
      }
    });
  });

  group('PasswordGeneratorSheet Widget Tests', () {
    testWidgets('PasswordGeneratorSheet interacts with controls, filters, sliders and selects password', (tester) async {
      String? selectedPassword;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  final pwd = await PasswordGeneratorSheet.show(ctx);
                  selectedPassword = pwd;
                },
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      );

      // Open sheet and test close button
      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Password Generator'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Password Generator'), findsNothing);

      // Re-open sheet
      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      // Test sliders in Password mode
      final lengthSlider = find.byType(Slider);
      expect(lengthSlider, findsOneWidget);
      await tester.tap(lengthSlider);
      await tester.pumpAndSettle();

      // Toggle FilterChips: turn off uppercase, numbers, symbols
      await tester.tap(find.text('0-9'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('!@#\$%'));
      await tester.pumpAndSettle();

      // Toggle a-z off and on while A-Z is still selected
      await tester.tap(find.text('a-z'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('a-z'));
      await tester.pumpAndSettle();

      // Now turn off A-Z as well
      await tester.tap(find.text('A-Z'));
      await tester.pumpAndSettle();

      // Attempt to uncheck the last remaining active category (a-z) - should be prevented
      await tester.tap(find.text('a-z'));
      await tester.pumpAndSettle();

      // Turn A-Z back on
      await tester.tap(find.text('A-Z'));
      await tester.pumpAndSettle();

      // Tap regenerate button
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();

      // Switch to Diceware Passphrase segment
      await tester.tap(find.text('Diceware Passphrase'));
      await tester.pumpAndSettle();
      expect(find.text('Words: 6'), findsOneWidget);

      // Drag word count slider to change value
      final wordSlider = find.byType(Slider);
      await tester.drag(wordSlider, const Offset(-100, 0));
      await tester.pumpAndSettle();

      // Change separator dropdown
      final dropdown = find.byType(DropdownButton<String>);
      expect(dropdown, findsOneWidget);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Period (.)').last);
      await tester.pumpAndSettle();

      // Tap "Use This Password" button
      await tester.tap(find.text('Use This Password'));
      await tester.pumpAndSettle();

      expect(selectedPassword, isNotNull);
      expect(selectedPassword!.isNotEmpty, isTrue);
    });
  });

  group('NoteEditorScreen Widget Tests', () {
    testWidgets('shows sketch icon outside 3-dot, removes save button, and groups delete under 3-dot', (tester) async {
      final existingNote = NoteModel(
        id: 'note-1',
        title: 'My Note',
        content: '[{"insert":"Hello\\n"}]',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: const [FlutterQuillLocalizations.delegate],
            home: NoteEditorScreen(note: existingNote),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Save button is NOT in the AppBar
      expect(find.byIcon(Icons.save), findsNothing);

      // Verify Standalone Delete button is NOT in the AppBar
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);

      // Verify Sketch icon is directly visible in the AppBar
      expect(find.byIcon(Icons.draw_outlined), findsOneWidget);

      // Verify 3-dot menu icon is present
      expect(find.byIcon(Icons.more_vert), findsOneWidget);

      // Inspect PopupMenuButton items
      final popupFinder = find.byType(PopupMenuButton<String>);
      expect(popupFinder, findsOneWidget);
      final popup = tester.widget<PopupMenuButton<String>>(popupFinder);
      final items = popup.itemBuilder(tester.element(popupFinder));

      final values = items.whereType<PopupMenuItem<String>>().map((e) => e.value).toList();
      expect(values, containsAll(['image', 'video', 'pdf', 'delete']));
    });

    testWidgets('new note does not show Delete Note in 3-dot menu', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: const [FlutterQuillLocalizations.delegate],
            home: const NoteEditorScreen(note: null),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final popupFinder = find.byType(PopupMenuButton<String>);
      final popup = tester.widget<PopupMenuButton<String>>(popupFinder);
      final items = popup.itemBuilder(tester.element(popupFinder));
      final values = items.whereType<PopupMenuItem<String>>().map((e) => e.value).toList();

      expect(values, containsAll(['image', 'video', 'pdf']));
      expect(values, isNot(contains('delete')));
    });
  });
}
