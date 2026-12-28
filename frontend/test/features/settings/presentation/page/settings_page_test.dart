import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/features/settings/presentation/page/settings_page.dart';

import '../fake_settings_database.dart';

void main() {
  testWidgets('スポット見逃し通知のスイッチを切り替えると、すぐに保存する', (tester) async {
    final database = FakeSettingsDatabase()..install();
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: DepartureAlertSettingTile())),
      ),
    );
    await tester.pumpAndSettle();

    final tile = find.byType(SwitchListTile);
    bool isOn() => tester.widget<SwitchListTile>(tile).value;
    expect(isOn(), isTrue);

    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(isOn(), isFalse);
    expect(database.jsonOf('DepartureAlertSettingStore'), 'false');

    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(isOn(), isTrue);
    expect(database.jsonOf('DepartureAlertSettingStore'), 'true');
  });
}
