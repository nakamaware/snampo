import 'dart:developer';

import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// ポリライン文字列をデコードして座標リストに変換する
List<LatLng> decodePolyline(String encodedPolyline) {
  final result = PolylinePoints().decodePolyline(encodedPolyline);
  return result
      .map((point) => LatLng(point.latitude, point.longitude))
      .toList();
}

/// エンコードされたポリラインを、座標のリストに変換する (壊れていれば空)
///
/// ルートの文字列が壊れていても、線のない地図は使えるようにするため。
List<LatLng> decodePolylineOrEmpty(String encodedPolyline) {
  if (encodedPolyline.isEmpty) return const [];
  try {
    return decodePolyline(encodedPolyline);
  } on Object catch (e, stackTrace) {
    log('ルートを読み取れませんでした', error: e, stackTrace: stackTrace);
    return const [];
  }
}
