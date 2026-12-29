import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snampo/features/settings/presentation/store/departure_alert_setting_store.dart';

import '../fake_settings_database.dart';

void main() {
  const key = 'DepartureAlertSettingStore';
  late FakeSettingsDatabase database;

  setUp(() => database = FakeSettingsDatabase()..install());

  /// アプリを開いて、保存した設定を読み込む
  Future<ProviderContainer> openApp() async {
    // 読み込みのエラーは persist が zone に報告するので、テストの失敗にしない。
    // 開けないデータベースの再試行も、待たないよう止める
    final container =
        runZonedGuarded(
          () => ProviderContainer(retry: (_, _) => null),
          (_, _) {},
        )!;
    addTearDown(container.dispose);
    await container.read(departureAlertSettingStoreProvider.future);
    await pumpEventQueue();
    return container;
  }

  bool? enabledIn(ProviderContainer container) =>
      container.read(departureAlertSettingStoreProvider).value;

  test('初期値はオン', () async {
    expect(enabledIn(await openApp()), isTrue);
  });

  test('オフにすると、アプリを開き直してもオフのまま', () async {
    final container = await openApp();
    container
        .read(departureAlertSettingStoreProvider.notifier)
        .save(enabled: false);
    await pumpEventQueue();

    expect(enabledIn(container), isFalse);
    expect(enabledIn(await openApp()), isFalse);
  });

  test('日がたってもオンに戻らないよう、期限を付けずに保存する', () async {
    await openApp();

    expect(database.rows[key], containsPair('expireAt', null));
  });

  test('保存した値が壊れていたら、オンで上書きする', () async {
    for (final broken in ['{', '"off"', 'null']) {
      database.rows[key] = {'key': key, 'json': broken};

      expect(enabledIn(await openApp()), isTrue);
      expect(database.jsonOf(key), 'true');
    }
  });

  test('データベースを開けなければ、オンとして扱う', () async {
    database.failsToOpen = true;

    expect(enabledIn(await openApp()), isTrue);
  });
}
