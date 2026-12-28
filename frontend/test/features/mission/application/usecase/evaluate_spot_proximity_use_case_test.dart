import 'package:flutter_test/flutter_test.dart';
import 'package:snampo/features/mission/application/usecase/evaluate_spot_proximity_use_case.dart';
import 'package:snampo/features/mission/domain/entity/spot_proximity_state.dart';

void main() {
  const useCase = EvaluateSpotProximityUseCase();

  /// [distances] を順に測ったときの、最後の状態
  SpotProximityState walk(List<double> distances) {
    var state = const SpotProximityState(spotIndex: 0);
    for (final distance in distances) {
      state = useCase.call(currentDistance: distance, currentState: state);
    }
    return state;
  }

  group('EvaluateSpotProximityUseCase', () {
    test('100m 以内に入ると接近中になる', () {
      final state = walk([100]);

      expect(state.status, SpotProximityStatus.approaching);
    });

    test('100m より遠ければ、近づいていても接近中にならない', () {
      final state = walk([300, 200, 150, 140, 130, 120]);

      expect(state.status, SpotProximityStatus.initial);
      expect(state.minDistanceMeters, isNull);
    });

    test('100m 以内に入らずに遠ざかっても、離脱中にならない', () {
      final state = walk([130, 150, 200, 300]);

      expect(state.status, SpotProximityStatus.initial);
    });

    test('近づくあいだ、最も近づいた距離を更新する', () {
      final state = walk([90, 90, 90, 90, 90, 40, 40, 40, 40, 40]);

      expect(state.minDistanceMeters, 40);
    });

    test('最も近づいたときから 30m 未満しか離れていなければ、離脱中にならない', () {
      final state = walk([10, 10, 10, 10, 10, 39, 39, 39, 39, 39]);

      expect(state.status, SpotProximityStatus.approaching);
    });

    test('最も近づいたときから 30m 以上離れると、離脱中になる', () {
      final state = walk([10, 10, 10, 10, 10, 40, 40, 40, 40, 40]);

      expect(state.status, SpotProximityStatus.departing);
      expect(state.minDistanceMeters, 10);
    });

    test('離脱中にさらに離れても、離脱中のまま', () {
      final state = walk([10, 10, 10, 10, 10, 200, 200]);

      expect(state.status, SpotProximityStatus.departing);
    });

    test('離脱中に、最も遠ざかったときから 15m 以上近づくと、接近中に戻る', () {
      final state = walk([
        ...List.filled(5, 10),
        ...List.filled(5, 60),
        ...List.filled(5, 45),
      ]);

      expect(state.status, SpotProximityStatus.approaching);
    });

    test('離脱中に近づいても 15m 未満なら、離脱中のまま', () {
      final state = walk([
        ...List.filled(5, 10),
        ...List.filled(5, 60),
        ...List.filled(5, 46),
      ]);

      expect(state.status, SpotProximityStatus.departing);
    });

    test('少しずつ近づいても、合わせて 15m 以上なら接近中に戻る', () {
      final state = walk([
        ...List.filled(5, 10),
        ...List.filled(5, 100),
        ...List.filled(5, 92),
        ...List.filled(5, 84),
      ]);

      expect(state.status, SpotProximityStatus.approaching);
    });

    test('引き返したあとにまた離れると、離脱中になる', () {
      final state = walk([
        ...List.filled(5, 10),
        ...List.filled(5, 60),
        ...List.filled(5, 10),
        ...List.filled(5, 60),
      ]);

      expect(state.status, SpotProximityStatus.departing);
    });
  });
}
