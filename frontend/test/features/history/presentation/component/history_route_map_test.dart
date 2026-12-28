import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/radius.dart' as domain;
import 'package:snampo/features/history/domain/entity/mission_history.dart';
import 'package:snampo/features/history/domain/entity/mission_settings.dart';
import 'package:snampo/features/history/presentation/component/history_route_map.dart';

import '../../../../helper/fake_google_maps_platform.dart';

void main() {
  group('HistoryRouteMap', () {
    Future<GoogleMap> pumpMap(WidgetTester tester, String polyline) async {
      FakeGoogleMapsPlatform.install();
      final at = DateTime(2026);
      await tester.pumpWidget(
        MaterialApp(
          home: HistoryRouteMap(
            record: MissionHistory(
              id: 'h',
              startedAt: at,
              completedAt: at,
              departure: Coordinate(latitude: 35, longitude: 139),
              overviewPolyline: polyline,
              settings: MissionSettings.random(
                radius: domain.Radius(meters: 1000),
              ),
              spots: const [],
            ),
          ),
        ),
      );
      return tester.widget<GoogleMap>(find.byType(GoogleMap));
    }

    testWidgets('歩いたルートの線を出す', (tester) async {
      final map = await pumpMap(tester, '_p~iF~ps|U');

      expect(map.polylines.single.points, const [LatLng(38.5, -120.2)]);
    });

    testWidgets('ルートの文字列が壊れていても、線のない地図を出す', (tester) async {
      final map = await pumpMap(tester, 'p');

      expect(tester.takeException(), isNull);
      expect(map.polylines, isEmpty);
      expect(map.markers.single.markerId, const MarkerId('departure'));
    });
  });
}
