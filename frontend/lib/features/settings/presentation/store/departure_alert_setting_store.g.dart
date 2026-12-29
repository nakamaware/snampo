// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'departure_alert_setting_store.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// スポット見逃し通知を出すか

@ProviderFor(DepartureAlertSettingStore)
final departureAlertSettingStoreProvider =
    DepartureAlertSettingStoreProvider._();

/// スポット見逃し通知を出すか
final class DepartureAlertSettingStoreProvider
    extends $AsyncNotifierProvider<DepartureAlertSettingStore, bool> {
  /// スポット見逃し通知を出すか
  DepartureAlertSettingStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'departureAlertSettingStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$departureAlertSettingStoreHash();

  @$internal
  @override
  DepartureAlertSettingStore create() => DepartureAlertSettingStore();
}

String _$departureAlertSettingStoreHash() =>
    r'9e2ee1996e2d9628b6a857a1108d039a4f6061d6';

/// スポット見逃し通知を出すか

abstract class _$DepartureAlertSettingStore extends $AsyncNotifier<bool> {
  FutureOr<bool> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<bool>, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<bool>, bool>,
              AsyncValue<bool>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
