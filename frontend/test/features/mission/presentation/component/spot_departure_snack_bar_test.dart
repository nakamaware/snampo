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
    expect(find.text('Spot 1 を見逃していませんか？\n少し戻ると見つかるかもしれません。'), findsOneWidget);
  }

  testWidgets('撮影ボタンを隠し続けないよう、8 秒たつと自動で閉じる', (tester) async {
    await show(tester);

    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('ほかのお知らせが出ていたら、消さずに、そのあとに出す', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('発見!')));
                    showSpotDepartureSnackBar(context, spotName: 'Spot 1');
                  },
                  child: const Text('離れる'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('離れる'));
    await tester.pumpAndSettle();
    expect(find.text('発見!'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('発見!'), findsNothing);
    expect(find.text('Spot 1 を見逃していませんか？\n少し戻ると見つかるかもしれません。'), findsOneWidget);
  });

  testWidgets('「閉じる」を押すと、すぐに閉じる', (tester) async {
    await show(tester);

    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
  });
}
