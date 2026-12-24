import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:snampo/features/mission/presentation/util/map_overlay_util.dart';

/// [camera] で開いた [size] の地図の上での、[point] の位置
Offset _positionOnMap(LatLng point, CameraPosition camera, Size size) {
  Offset world(LatLng p) {
    final sin = math.sin(p.latitude * math.pi / 180);
    return Offset(
          p.longitude / 360,
          -math.log((1 + sin) / (1 - sin)) / (4 * math.pi),
        ) *
        (256 * math.pow(2, camera.zoom)).toDouble();
  }

  return world(point) - world(camera.target) + size.center(Offset.zero);
}

void main() {
  group('cameraPositionFitting', () {
    const size = Size(340, 170);

    for (final (name, points) in [
      ('横に離れた点', const [LatLng(35.68, 139.70), LatLng(35.681, 139.76)]),
      ('縦に離れた点', const [LatLng(35.60, 139.70), LatLng(35.70, 139.701)]),
      (
        '3 点',
        const [
          LatLng(43.0, 141.30),
          LatLng(43.01, 141.31),
          LatLng(43.02, 141.29),
        ],
      ),
    ]) {
      test('$nameが、余白の内側に収まり、これ以上は拡大できない', () {
        final camera = cameraPositionFitting(points, size: size);

        final inner = (Offset.zero & size).deflate(60);
        final positions = [
          for (final p in points) _positionOnMap(p, camera, size),
        ];
        for (final position in positions) {
          expect(inner.inflate(0.01).contains(position), isTrue);
        }
        expect(positions.any((p) => !inner.deflate(0.01).contains(p)), isTrue);
      });
    }

    test('1 点だけなら、その点を中心に、拡大しすぎない', () {
      final camera = cameraPositionFitting(const [
        LatLng(35.68, 139.70),
      ], size: size);

      expect(camera.target.latitude, closeTo(35.68, 1e-6));
      expect(camera.target.longitude, closeTo(139.70, 1e-6));
      expect(camera.zoom, inInclusiveRange(14, 18));
    });
  });
}
