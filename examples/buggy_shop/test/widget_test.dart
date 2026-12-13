import 'package:buggy_shop/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CatalogScreen renders seeded products', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(BuggyShopApp());
    await tester.pumpAndSettle();

    expect(find.text('Buggy Shop'), findsOneWidget);
    expect(find.text('Kestrel Windhover Hoodie'), findsOneWidget);
    expect(find.text('Null-Safe Coffee Mug'), findsOneWidget);
  });
}
