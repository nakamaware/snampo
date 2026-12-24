import 'package:snampo/core/domain/radius.dart';
import 'package:snampo/features/mission/application/interface/location_service.dart';
import 'package:snampo/features/mission/application/interface/mission_repository.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';

/// ランダムモードでミッション情報を取得するユースケース
class CreateRandomMissionUseCase {
  /// CreateRandomMissionUseCaseのコンストラクタ
  ///
  /// [_locationService] は位置情報サービス
  /// [_repository] はミッションリポジトリ
  CreateRandomMissionUseCase(this._locationService, this._repository);

  final ILocationService _locationService;
  final IMissionRepository _repository;

  /// ランダムモードでミッション情報を取得する
  ///
  /// [radius] はミッションの検索半径
  Future<MissionEntity> call(Radius radius) async {
    // 現在位置を取得 (取れなければ、画面で位置情報の案内を出せるよう
    // LocationUnavailableException をそのまま投げる)
    final currentLocation = await _locationService.getCurrentPosition();

    try {
      // ミッション情報を取得
      final missionInfo = await _repository.createRandomMission(
        currentLocation: currentLocation,
        radius: radius,
      );

      return missionInfo;
    } catch (e, st) {
      Error.throwWithStackTrace(Exception('ミッション情報の取得に失敗しました: $e'), st);
    }
  }
}
