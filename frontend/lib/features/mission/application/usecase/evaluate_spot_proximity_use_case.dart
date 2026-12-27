import 'dart:math' as math;

import 'package:snampo/features/mission/domain/entity/spot_proximity_state.dart';

/// 評価の結果、通知までのタイマーにすること
enum ProximityAction {
  /// 何もしない
  none,

  /// タイマーを始める
  startTimer,

  /// タイマーを取り消す
  cancelTimer,
}

/// スポットへの接近・離脱を評価した結果
class ProximityEvaluationResult {
  /// [ProximityEvaluationResult] を作成する
  const ProximityEvaluationResult({required this.state, required this.action});

  /// 評価したあとの状態
  final SpotProximityState state;

  /// タイマーにすること
  final ProximityAction action;
}

/// スポットへの接近と離脱を、スポットとの距離から評価するユースケース
///
/// [approachMeters] 以内に入ると接近とし、最も近づいたときより [departureMeters] 以上
/// 離れると離脱とする。離脱したまま [departureDuration] たったら、呼び出し側が通知する。
class EvaluateSpotProximityUseCase {
  /// [EvaluateSpotProximityUseCase] を作成する
  const EvaluateSpotProximityUseCase({
    this.approachMeters = 100,
    this.departureMeters = 30,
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

  /// 離脱してから通知するまでの時間
  final Duration departureDuration;

  /// 平均に使う距離の数
  final int maxRecentSamples;

  /// [currentState] のスポットまでの距離が [currentDistance] になったときの、接近・離脱を評価する
  ProximityEvaluationResult call({
    required double currentDistance,
    required SpotProximityState currentState,
  }) {
    final previous = currentState.smoothedDistanceMeters;
    final recent = [...currentState.recentDistances, currentDistance];
    final measured = currentState.copyWith(
      recentDistances:
          recent.length > maxRecentSamples ? recent.sublist(1) : recent,
    );
    final distance = measured.smoothedDistanceMeters!;

    switch (currentState.status) {
      case SpotProximityStatus.initial:
        if (distance > approachMeters) return _keep(measured);
        return _keep(
          measured.copyWith(
            status: SpotProximityStatus.approaching,
            minDistanceMeters: distance,
          ),
        );
      case SpotProximityStatus.approaching:
        final min = math.min(
          currentState.minDistanceMeters ?? distance,
          distance,
        );
        final next = measured.copyWith(minDistanceMeters: min);
        final isMovingAway = previous != null && distance > previous;
        if (!isMovingAway || distance - min < departureMeters) {
          return _keep(next);
        }
        return ProximityEvaluationResult(
          state: next.copyWith(status: SpotProximityStatus.departing),
          action: ProximityAction.startTimer,
        );
      case SpotProximityStatus.departing:
        final isTurningBack = previous != null && distance < previous;
        if (!isTurningBack) return _keep(measured);
        return ProximityEvaluationResult(
          state: measured.copyWith(status: SpotProximityStatus.approaching),
          action: ProximityAction.cancelTimer,
        );
    }
  }

  ProximityEvaluationResult _keep(SpotProximityState state) =>
      ProximityEvaluationResult(state: state, action: ProximityAction.none);
}
