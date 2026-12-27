// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'spot_proximity_store.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// スポット離脱監視と通知制御を行うストア

@ProviderFor(SpotProximityStoreNotifier)
final spotProximityStoreProvider = SpotProximityStoreNotifierFamily._();

/// スポット離脱監視と通知制御を行うストア
final class SpotProximityStoreNotifierProvider
    extends $NotifierProvider<SpotProximityStoreNotifier, SpotProximityState?> {
  /// スポット離脱監視と通知制御を行うストア
  SpotProximityStoreNotifierProvider._({
    required SpotProximityStoreNotifierFamily super.from,
    required MissionSessionKind super.argument,
  }) : super(
         retry: null,
         name: r'spotProximityStoreProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$spotProximityStoreNotifierHash();

  @override
  String toString() {
    return r'spotProximityStoreProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  SpotProximityStoreNotifier create() => SpotProximityStoreNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SpotProximityState? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SpotProximityState?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SpotProximityStoreNotifierProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$spotProximityStoreNotifierHash() =>
    r'66cb59bd10baf0643cfc26bddc84972aebc6fff8';

/// スポット離脱監視と通知制御を行うストア

final class SpotProximityStoreNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          SpotProximityStoreNotifier,
          SpotProximityState?,
          SpotProximityState?,
          SpotProximityState?,
          MissionSessionKind
        > {
  SpotProximityStoreNotifierFamily._()
    : super(
        retry: null,
        name: r'spotProximityStoreProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// スポット離脱監視と通知制御を行うストア

  SpotProximityStoreNotifierProvider call(MissionSessionKind kind) =>
      SpotProximityStoreNotifierProvider._(argument: kind, from: this);

  @override
  String toString() => r'spotProximityStoreProvider';
}

/// スポット離脱監視と通知制御を行うストア

abstract class _$SpotProximityStoreNotifier
    extends $Notifier<SpotProximityState?> {
  late final _$args = ref.$arg as MissionSessionKind;
  MissionSessionKind get kind => _$args;

  SpotProximityState? build(MissionSessionKind kind);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<SpotProximityState?, SpotProximityState?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SpotProximityState?, SpotProximityState?>,
              SpotProximityState?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
