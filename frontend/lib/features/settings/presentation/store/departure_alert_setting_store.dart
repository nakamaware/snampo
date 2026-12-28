import 'dart:convert';

import 'package:flutter_riverpod/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:snampo/core/di/storage_provider.dart';

part 'departure_alert_setting_store.g.dart';

/// スポット見逃し通知を出すか
@Riverpod(keepAlive: true)
class DepartureAlertSettingStore extends _$DepartureAlertSettingStore {
  @override
  Future<bool> build() async {
    await persist<String, String>(
      ref.watch(storageProvider.future),
      key: 'DepartureAlertSettingStore',
      encode: jsonEncode,
      decode: (encoded) => jsonDecode(encoded) as bool,
      // 既定では 2 日で消えてオンに戻るので、期限を付けない
      options: const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    ).future;
    return state.value ?? true;
  }

  /// 通知を出すかを保存する
  void save({required bool enabled}) => state = AsyncValue.data(enabled);
}
