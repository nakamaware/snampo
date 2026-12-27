import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snampo/features/mission/presentation/component/spot_departure_snack_bar.dart';

void main() {
  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => showSpotDepartureSnackBar(
                        context,
                        spotName: 'Spot 1',
                      ),
                  child: const Text('離れる'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('離れる'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Spot 1 から離れています'), findsOneWidget);
  }

  testWidgets('撮影ボタンを隠し続けないよう、8 秒たつと自動で閉じる', (tester) async {
    await show(tester);

    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('「閉じる」を押すと、すぐに閉じる', (tester) async {
    await show(tester);

    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
  });
}
