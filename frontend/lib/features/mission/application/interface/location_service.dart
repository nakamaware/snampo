import 'package:snampo/core/domain/coordinate.dart';

/// 現在地を取得できない (端末の位置情報がオフ、または権限がない)
class LocationUnavailableException implements Exception {
  /// [LocationUnavailableException] を作成する
  const LocationUnavailableException([this.message]);

  /// 理由
  final String? message;

  @override
  String toString() => 'LocationUnavailableException($message)';
}

/// 位置情報サービスのインターフェース
abstract class ILocationService {
  /// 現在位置を取得する
  ///
  /// 高精度で現在位置を取得します。
  /// 端末の位置情報がオフ、または権限がなければ [LocationUnavailableException] を投げる。
  Future<Coordinate> getCurrentPosition();

  /// 位置情報を使えるか (端末の位置情報がオンで、権限がある)
  ///
  /// 確かめるだけで、オンにする確認や権限の確認は表示しない。
  Future<bool> isAvailable();

  /// 位置情報の変更を監視するストリーム
  ///
  /// 端末の位置情報がオフ、または権限がなければ [LocationUnavailableException] が流れる。
  Stream<Coordinate> getPositionStream();
}
