import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/image_coordinate.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/presentation/component/spot_result_map.dart';

import '../../../../helper/fake_google_maps_platform.dart';

void main() {
  testWidgets('最初からスポットと撮影位置が収まる位置で開き、開いたあとにカメラを動かさない', (tester) async {
    final maps = FakeGoogleMapsPlatform.install();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 340,
            height: 170,
            child: SpotResultMap(
              missionPoint: ImageCoordinate(
                coordinate: Coordinate(latitude: 35, longitude: 139),
                imageBase64: '',
              ),
              checkpoint: CheckpointProgress(
                guessPosition: Coordinate(latitude: 35, longitude: 139.1),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    final camera =
        tester.widget<GoogleMap>(find.byType(GoogleMap)).initialCameraPosition;
    expect(camera.target.longitude, closeTo(139.05, 1e-6));
    expect(camera.zoom, lessThan(12));
    expect(maps.cameraUpdates, isEmpty);
    expect(maps.openedInfoWindows, [const MarkerId('landmark')]);
  });
}
