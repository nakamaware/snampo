import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/presentation/page/mission_page.dart';
import 'package:snampo/features/mission/presentation/store/mission_store.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';

import '../../../../helper/fake_google_maps_platform.dart';
import '../../../coop/presentation/coop_store_fakes.dart';

class _Missions extends PersistedMission {
  _Missions(this.polylines);

  final Map<MissionSessionKind, String> polylines;

  @override
  Future<MissionEntity?> build(MissionSessionKind kind) async =>
      fourSpotMission.copyWith(overviewPolyline: polylines[kind]!);
}

void main() {
  group('MapView のルート', () {
    setUp(FakeGoogleMapsPlatform.install);

    Future<void> pumpMap(
      WidgetTester tester, {
      MissionSessionKind kind = MissionSessionKind.solo,
      Map<MissionSessionKind, String> polylines = const {},
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            persistedMissionProvider.overrideWith(() => _Missions(polylines)),
          ],
          child: MaterialApp(
            home: MapView(
              currentLocation: Coordinate(latitude: 35, longitude: 139),
              params: MissionStoreParams.resume(kind: kind),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Set<Polyline> polylinesOf(WidgetTester tester) =>
        tester.widget<GoogleMap>(find.byType(GoogleMap)).polylines;

    testWidgets('ミッションのルートを線で描く', (tester) async {
      await pumpMap(
        tester,
        polylines: {MissionSessionKind.solo: '_p~iF~ps|U_ulLnnqC'},
      );

      expect(polylinesOf(tester).single.points, const [
        LatLng(38.5, -120.2),
        LatLng(40.7, -120.95),
      ]);
    });

    testWidgets('ルートがなければ、線を描かない', (tester) async {
      await pumpMap(tester, polylines: {MissionSessionKind.solo: ''});

      expect(polylinesOf(tester), isEmpty);
    });

    testWidgets('ルートの文字列が壊れていても、線のない地図を出す', (tester) async {
      await pumpMap(tester, polylines: {MissionSessionKind.solo: 'p'});

      expect(tester.takeException(), isNull);
      expect(polylinesOf(tester), isEmpty);
    });

    testWidgets('ミッションが変わったら、前のルートを残さずに描き直す', (tester) async {
      const polylines = {
        MissionSessionKind.solo: '_p~iF~ps|U_ulLnnqC',
        MissionSessionKind.coop: '_p~iF~ps|U',
      };
      await pumpMap(tester, polylines: polylines);
      await pumpMap(
        tester,
        kind: MissionSessionKind.coop,
        polylines: polylines,
      );

      expect(polylinesOf(tester).single.points, const [LatLng(38.5, -120.2)]);
    });
  });
}
