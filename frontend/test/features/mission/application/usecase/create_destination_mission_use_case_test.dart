import 'package:flutter_test/flutter_test.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/features/mission/application/interface/location_service.dart';
import 'package:snampo/features/mission/application/interface/mission_repository.dart';
import 'package:snampo/features/mission/application/usecase/create_destination_mission_use_case.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';

class _NoLocation implements ILocationService {
  @override
  Future<Coordinate> getCurrentPosition() async =>
      throw const LocationUnavailableException('disabled');
}

class _UnusedRepository implements IMissionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('現在地がないので呼ばれない');
}

class _Location implements ILocationService {
  @override
  Future<Coordinate> getCurrentPosition() async =>
      Coordinate(latitude: 35, longitude: 139);
}

class _FailingRepository implements IMissionRepository {
  Future<MissionEntity> failInRepository() async => throw StateError('通信できない');

  @override
  dynamic noSuchMethod(Invocation invocation) => failInRepository();
}

void main() {
  test('現在地を取得できなければ、LocationUnavailableException をそのまま投げる', () {
    final useCase = CreateDestinationMissionUseCase(
      _NoLocation(),
      _UnusedRepository(),
    );

    expect(
      () => useCase(Coordinate(latitude: 35.1, longitude: 139.1)),
      throwsA(isA<LocationUnavailableException>()),
    );
  });

  test('取得に失敗したら、失敗した場所が分かるスタックトレースを残す', () async {
    final useCase = CreateDestinationMissionUseCase(
      _Location(),
      _FailingRepository(),
    );

    try {
      await useCase(Coordinate(latitude: 35.1, longitude: 139.1));
      fail('例外になるはず');
    } on Exception catch (e, stackTrace) {
      expect('$e', contains('通信できない'));
      expect('$stackTrace', contains('failInRepository'));
    }
  });
}
