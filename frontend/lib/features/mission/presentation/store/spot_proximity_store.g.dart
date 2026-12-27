// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'spot_proximity_store.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 撮らずにスポットから離れたことを見つけて、この端末に通知するストア
///
/// スポットは番号の順に回る想定で、未クリアのうち番号が一番小さいスポットだけを監視する。
/// 通知したあとも、クリアするまで次のスポットへは進まない。通知を受けて戻る人に、次のスポットから
/// 離れたと通知しないため。
/// 見るのはこの端末の位置だけで、協力プレイでも位置は共有しない。そのため、通知は離れた本人にだけ届く。
/// 他の人のクリアも進捗に入るので、クリア済みとして扱う。

@ProviderFor(SpotProximityStoreNotifier)
final spotProximityStoreProvider = SpotProximityStoreNotifierFamily._();

/// 撮らずにスポットから離れたことを見つけて、この端末に通知するストア
///
/// スポットは番号の順に回る想定で、未クリアのうち番号が一番小さいスポットだけを監視する。
/// 通知したあとも、クリアするまで次のスポットへは進まない。通知を受けて戻る人に、次のスポットから
/// 離れたと通知しないため。
/// 見るのはこの端末の位置だけで、協力プレイでも位置は共有しない。そのため、通知は離れた本人にだけ届く。
/// 他の人のクリアも進捗に入るので、クリア済みとして扱う。
final class SpotProximityStoreNotifierProvider
    extends $NotifierProvider<SpotProximityStoreNotifier, SpotProximityState?> {
  /// 撮らずにスポットから離れたことを見つけて、この端末に通知するストア
  ///
  /// スポットは番号の順に回る想定で、未クリアのうち番号が一番小さいスポットだけを監視する。
  /// 通知したあとも、クリアするまで次のスポットへは進まない。通知を受けて戻る人に、次のスポットから
  /// 離れたと通知しないため。
  /// 見るのはこの端末の位置だけで、協力プレイでも位置は共有しない。そのため、通知は離れた本人にだけ届く。
  /// 他の人のクリアも進捗に入るので、クリア済みとして扱う。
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
    r'0f1bff2a672308e02afb64a67229ca0a923bafa3';

/// 撮らずにスポットから離れたことを見つけて、この端末に通知するストア
///
/// スポットは番号の順に回る想定で、未クリアのうち番号が一番小さいスポットだけを監視する。
/// 通知したあとも、クリアするまで次のスポットへは進まない。通知を受けて戻る人に、次のスポットから
/// 離れたと通知しないため。
/// 見るのはこの端末の位置だけで、協力プレイでも位置は共有しない。そのため、通知は離れた本人にだけ届く。
/// 他の人のクリアも進捗に入るので、クリア済みとして扱う。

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

  /// 撮らずにスポットから離れたことを見つけて、この端末に通知するストア
  ///
  /// スポットは番号の順に回る想定で、未クリアのうち番号が一番小さいスポットだけを監視する。
  /// 通知したあとも、クリアするまで次のスポットへは進まない。通知を受けて戻る人に、次のスポットから
  /// 離れたと通知しないため。
  /// 見るのはこの端末の位置だけで、協力プレイでも位置は共有しない。そのため、通知は離れた本人にだけ届く。
  /// 他の人のクリアも進捗に入るので、クリア済みとして扱う。

  SpotProximityStoreNotifierProvider call(MissionSessionKind kind) =>
      SpotProximityStoreNotifierProvider._(argument: kind, from: this);

  @override
  String toString() => r'spotProximityStoreProvider';
}

/// 撮らずにスポットから離れたことを見つけて、この端末に通知するストア
///
/// スポットは番号の順に回る想定で、未クリアのうち番号が一番小さいスポットだけを監視する。
/// 通知したあとも、クリアするまで次のスポットへは進まない。通知を受けて戻る人に、次のスポットから
/// 離れたと通知しないため。
/// 見るのはこの端末の位置だけで、協力プレイでも位置は共有しない。そのため、通知は離れた本人にだけ届く。
/// 他の人のクリアも進捗に入るので、クリア済みとして扱う。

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
