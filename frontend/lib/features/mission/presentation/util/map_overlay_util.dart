import 'dart:math' as math;
import 'dart:ui';

import 'package:google_maps_flutter/google_maps_flutter.dart';

/// 撮影方向の視野角コーンを構成する [LatLng] リストを生成する
///
/// 扇形の頂点を [origin]、中心方位を [headingDegrees]、
/// 開き角を [fovDegrees]、半径を [radiusMeters] として
/// 閉じた多角形の座標列を返す。
List<LatLng> buildHeadingCone(
  LatLng origin,
  double headingDegrees, {
  double fovDegrees = 60.0,
  double radiusMeters = 80.0,
}) {
  const steps = 20;
  final halfFov = fovDegrees / 2;
  final points = <LatLng>[origin];
  for (var i = 0; i <= steps; i++) {
    final bearing = headingDegrees - halfFov + fovDegrees * i / steps;
    points.add(_destinationPoint(origin, bearing, radiusMeters));
  }
  points.add(origin);
  return points;
}

/// [points] がすべて収まるカメラの位置を求める
///
/// [size] は地図の大きさ、[padding] は端からあける幅 (どちらも論理ピクセル)。
/// 点が近すぎて拡大しすぎないよう、緯度・経度とも [minSpanDegrees] 以上の範囲を収める。
CameraPosition cameraPositionFitting(
  List<LatLng> points, {
  required Size size,
  double padding = 60,
  double minSpanDegrees = 0.001,
}) {
  final latitudes = points.map((p) => p.latitude);
  final longitudes = points.map((p) => p.longitude);
  final (south, north) = _span(latitudes, minSpanDegrees);
  final (west, east) = _span(longitudes, minSpanDegrees);

  final top = _mercatorY(north);
  final bottom = _mercatorY(south);
  double zoomToFit(double length, double worldFraction) =>
      math.log(
        math.max(length - padding * 2, 1) / (_tileSize * worldFraction),
      ) /
      math.ln2;
  final zoom = math.min(
    zoomToFit(size.width, (east - west) / 360),
    zoomToFit(size.height, bottom - top),
  );
  return CameraPosition(
    target: LatLng(_latitudeOf((top + bottom) / 2), (west + east) / 2),
    zoom: zoom.clamp(0, 21).toDouble(),
  );
}

/// 拡大率 0 のときの世界地図の 1 辺 (論理ピクセル)
const _tileSize = 256;

/// [values] の範囲 (狭ければ、中心を保って [minSpan] まで広げる)
(double, double) _span(Iterable<double> values, double minSpan) {
  final min = values.reduce(math.min);
  final max = values.reduce(math.max);
  final center = (min + max) / 2;
  final half = math.max(max - min, minSpan) / 2;
  return (center - half, center + half);
}

/// メルカトル図法での縦の位置 (世界地図の上端が 0、下端が 1)
double _mercatorY(double latitude) {
  final sin = math.sin(latitude * math.pi / 180);
  return 0.5 - math.log((1 + sin) / (1 - sin)) / (4 * math.pi);
}

/// [_mercatorY] の逆
double _latitudeOf(double mercatorY) =>
    90 - 360 * math.atan(math.exp((mercatorY - 0.5) * 2 * math.pi)) / math.pi;

/// 球面三角法に基づき、[origin] から [bearingDeg] 方位に [distMeters] 進んだ座標を返す
LatLng _destinationPoint(LatLng origin, double bearingDeg, double distMeters) {
  const earthRadius = 6371000.0;
  final lat1 = origin.latitude * math.pi / 180;
  final lon1 = origin.longitude * math.pi / 180;
  final brng = bearingDeg * math.pi / 180;
  final d = distMeters / earthRadius;

  final lat2 = math.asin(
    math.sin(lat1) * math.cos(d) +
        math.cos(lat1) * math.sin(d) * math.cos(brng),
  );
  final lon2 =
      lon1 +
      math.atan2(
        math.sin(brng) * math.sin(d) * math.cos(lat1),
        math.cos(d) - math.sin(lat1) * math.sin(lat2),
      );
  return LatLng(lat2 * 180 / math.pi, lon2 * 180 / math.pi);
}
