import 'package:geolocator/geolocator.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/features/mission/application/interface/location_service.dart';

/// 位置情報サービス
///
/// Geolocatorのラッパーサービス
class LocationService implements ILocationService {
  /// LocationServiceのコンストラクタ
  LocationService();

  /// 現在位置を取得する
  ///
  /// 高精度で現在位置を取得します
  @override
  Future<Coordinate> getCurrentPosition() async {
    final Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
    } on Exception catch (e) {
      if (!_isUnavailable(e)) rethrow;
      throw LocationUnavailableException(e.toString());
    }
    return _toCoordinate(position);
  }

  @override
  Future<bool> isAvailable() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    final permission = await Geolocator.checkPermission();
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  /// 位置情報の変更を監視するストリームを取得する
  @override
  Stream<Coordinate> getPositionStream() {
    const locationSettings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
    );
    return Geolocator.getPositionStream(locationSettings: locationSettings)
        .handleError(
          (Object e) => throw LocationUnavailableException(e.toString()),
          test: _isUnavailable,
        )
        .map(_toCoordinate);
  }

  /// 位置情報がオフか、権限がないか (Android で「位置情報の精度」の確認を断った場合も含む)
  bool _isUnavailable(Object? error) =>
      error is LocationServiceDisabledException ||
      error is PermissionDeniedException;

  Coordinate _toCoordinate(Position position) =>
      Coordinate(latitude: position.latitude, longitude: position.longitude);
}
