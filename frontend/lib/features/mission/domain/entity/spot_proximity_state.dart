import 'package:freezed_annotation/freezed_annotation.dart';

part 'spot_proximity_state.freezed.dart';

/// 監視しているスポットへの接近・離脱の段階
enum SpotProximityStatus {
  /// まだ接近していない
  initial,

  /// 接近した (最も近づいた距離を更新している)
  approaching,

  /// 接近したあと離れた (通知までの時間を計っている)
  departing,
}

/// 監視しているスポットへの接近・離脱の状態
@freezed
abstract class SpotProximityState with _$SpotProximityState {
  /// [SpotProximityState] を作成する
  const factory SpotProximityState({
    /// 監視しているスポットの番号 (0 始まり)
    required int spotIndex,

    /// 接近・離脱の段階
    @Default(SpotProximityStatus.initial) SpotProximityStatus status,

    /// 接近してから最も近づいた距離 (メートル。まだ接近していなければ null)
    double? minDistanceMeters,

    /// 離脱中に最も遠ざかった距離 (メートル。離脱中でなければ null)
    double? maxDistanceMeters,

    /// 直近の距離 (GPS の誤差をならすための平均に使う)
    @Default([]) List<double> recentDistances,
  }) = _SpotProximityState;

  const SpotProximityState._();

  /// 直近の距離の平均 (測っていなければ null)
  double? get smoothedDistanceMeters =>
      recentDistances.isEmpty
          ? null
          : recentDistances.reduce((a, b) => a + b) / recentDistances.length;
}
