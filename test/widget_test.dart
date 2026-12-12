import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one/main.dart';

void main() {
  testWidgets('VaultApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: VaultApp()));
    expect(find.byType(VaultApp), findsOneWidget);
  });
}
