import 'package:flutter_test/flutter_test.dart';
import 'package:snampo/features/mission/application/usecase/evaluate_spot_proximity_use_case.dart';
import 'package:snampo/features/mission/domain/entity/spot_proximity_state.dart';

void main() {
  const useCase = EvaluateSpotProximityUseCase();

  /// [distances] を順に測ったときの、最後の結果
  ProximityEvaluationResult walk(List<double> distances) {
    var state = const SpotProximityState(spotIndex: 0);
    late ProximityEvaluationResult result;
    for (final distance in distances) {
      result = useCase.call(currentDistance: distance, currentState: state);
      state = result.state;
    }
    return result;
  }

  group('EvaluateSpotProximityUseCase', () {
    test('100m 以内に入ると接近中になる', () {
      final result = walk([100]);

      expect(result.state.status, SpotProximityStatus.approaching);
      expect(result.action, ProximityAction.none);
    });

    test('100m より遠ければ、近づいていても接近中にならない', () {
      final result = walk([300, 200, 150, 140, 130, 120]);

      expect(result.state.status, SpotProximityStatus.initial);
      expect(result.state.minDistanceMeters, isNull);
    });

    test('100m 以内に入らずに遠ざかっても、タイマーを始めない', () {
      final result = walk([130, 150, 200, 300]);

      expect(result.state.status, SpotProximityStatus.initial);
      expect(result.action, ProximityAction.none);
    });

    test('近づくあいだ、最も近づいた距離を更新する', () {
      final result = walk([90, 90, 90, 90, 90, 40, 40, 40, 40, 40]);

      expect(result.state.minDistanceMeters, 40);
    });

    test('最も近づいたときから 30m 未満しか離れていなければ、タイマーを始めない', () {
      final result = walk([10, 10, 10, 10, 10, 39, 39, 39, 39, 39]);

      expect(result.state.status, SpotProximityStatus.approaching);
      expect(result.action, ProximityAction.none);
    });

    test('最も近づいたときから 30m 以上離れると、離脱中になりタイマーを始める', () {
      final result = walk([10, 10, 10, 10, 10, 40, 40, 40, 40, 40]);

      expect(result.state.status, SpotProximityStatus.departing);
      expect(result.action, ProximityAction.startTimer);
      expect(result.state.minDistanceMeters, 10);
    });

    test('離脱中にさらに離れても、タイマーを始め直さない', () {
      final result = walk([10, 10, 10, 10, 10, 200, 200]);

      expect(result.state.status, SpotProximityStatus.departing);
      expect(result.action, ProximityAction.none);
    });

    test('離脱中に引き返すと、タイマーを取り消して接近中に戻る', () {
      final result = walk([10, 10, 10, 10, 10, 200]);
      expect(result.state.status, SpotProximityStatus.departing);

      final turnedBack = useCase.call(
        currentDistance: 5,
        currentState: result.state,
      );

      expect(turnedBack.state.status, SpotProximityStatus.approaching);
      expect(turnedBack.action, ProximityAction.cancelTimer);
    });

    test('引き返したあとにまた離れると、タイマーを始め直す', () {
      final result = walk([10, 10, 10, 10, 10, 200, 0, 0, 300]);

      expect(result.state.status, SpotProximityStatus.departing);
      expect(result.action, ProximityAction.startTimer);
    });
  });
}
