import 'dart:math' as math;

import 'package:snampo/features/mission/domain/entity/spot_proximity_state.dart';

/// スポットへの接近と離脱を、スポットとの距離から評価するユースケース
///
/// [approachMeters] 以内に入ると接近とし、最も近づいたときより [departureMeters] 以上
/// 離れると離脱とする。離脱したまま [departureDuration] たったら、呼び出し側が通知する。
class EvaluateSpotProximityUseCase {
  /// [EvaluateSpotProximityUseCase] を作成する
  const EvaluateSpotProximityUseCase({
    this.approachMeters = 100,
    this.departureMeters = 30,
    this.turnBackMeters = 15,
    this.departureDuration = const Duration(seconds: 60),
    this.maxRecentSamples = 5,
  });

  /// 接近とみなす距離 (メートル)
  ///
  /// 広い施設で、スポットの座標と別の側に着いた場合も接近とみなせるよう、広めにする。
  final double approachMeters;

  /// 離脱とみなす、最も近づいたときとの距離の差 (メートル)
  ///
  /// 撮る角度を探して少し動いただけの場合を除く。
  final double departureMeters;

  /// 引き返したとみなす、離脱中に最も遠ざかったときとの距離の差 (メートル)
  ///
  /// 離れた先で立ち止まっているときの、GPS の誤差による揺れを除く。
  final double turnBackMeters;

  /// 離脱してから通知するまでの時間
  final Duration departureDuration;

  /// 平均に使う距離の数
  final int maxRecentSamples;

  /// [currentState] のスポットまでの距離が [currentDistance] になったときの、接近・離脱を評価する
  ///
  /// 評価したあとの状態を返す。
  SpotProximityState call({
    required double currentDistance,
    required SpotProximityState currentState,
  }) {
    final recent = [...currentState.recentDistances, currentDistance];
    final measured = currentState.copyWith(
      recentDistances:
          recent.length > maxRecentSamples ? recent.sublist(1) : recent,
    );
    final distance = measured.smoothedDistanceMeters!;

    switch (currentState.status) {
      case SpotProximityStatus.initial:
        if (distance > approachMeters) return measured;
        return measured.copyWith(
          status: SpotProximityStatus.approaching,
          minDistanceMeters: distance,
        );
      case SpotProximityStatus.approaching:
        final min = math.min(currentState.minDistanceMeters!, distance);
        final isMovingAway = distance > currentState.smoothedDistanceMeters!;
        final next = measured.copyWith(minDistanceMeters: min);
        if (!isMovingAway || distance - min < departureMeters) return next;
        return next.copyWith(
          status: SpotProximityStatus.departing,
          maxDistanceMeters: distance,
        );
      case SpotProximityStatus.departing:
        final max = math.max(currentState.maxDistanceMeters!, distance);
        if (max - distance < turnBackMeters) {
          return measured.copyWith(maxDistanceMeters: max);
        }
        return measured.copyWith(
          status: SpotProximityStatus.approaching,
          maxDistanceMeters: null,
        );
    }
  }
}
