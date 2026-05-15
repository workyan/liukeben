import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liukeben/main.dart';

void main() {
  testWidgets('renders onboarding and enters app shell', (tester) async {
    await tester.pumpWidget(const RetainBookApp());

    expect(find.text('留客本'), findsOneWidget);
    expect(find.text('进入留客本'), findsOneWidget);

    final enterButton = find.byKey(const ValueKey('enter-app'));
    await tester.ensureVisible(enterButton);
    await tester.tap(enterButton);
    await tester.pumpAndSettle();

    expect(find.text('今日经营'), findsOneWidget);
    expect(find.text('预约'), findsOneWidget);
  });
}
