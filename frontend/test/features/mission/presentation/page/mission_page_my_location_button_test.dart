import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/image_coordinate.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/presentation/component/mission_spot_sheet.dart';
import 'package:snampo/features/mission/presentation/component/my_location_button.dart';
import 'package:snampo/features/mission/presentation/page/mission_page.dart';
import 'package:snampo/features/mission/presentation/store/mission_progress_store.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';

class _Mission extends PersistedMission {
  @override
  Future<MissionEntity?> build(MissionSessionKind kind) async => MissionEntity(
    departure: Coordinate(latitude: 35, longitude: 139),
    destination: ImageCoordinate(
      coordinate: Coordinate(latitude: 35.01, longitude: 139.01),
      imageBase64: '',
    ),
    overviewPolyline: '',
  );
}

class _Progress extends MissionProgressStoreNotifier {
  @override
  Future<MissionProgressEntity?> build(MissionSessionKind kind) async =>
      MissionProgressEntity(
        startedAt: DateTime(2026),
        checkpoints: const [null],
      );
}

const _screen = Size(393, 852);

Future<void> _pump(WidgetTester tester, MissionSessionKind kind) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        persistedMissionProvider.overrideWith(_Mission.new),
        missionProgressStoreProvider.overrideWith(_Progress.new),
      ],
      child: MaterialApp(home: MissionPage.resume(kind: kind)),
    ),
  );
  await tester.pumpAndSettle();
}

/// 画面の下端から現在地ボタンの下端までの高さ
double _buttonBottom(WidgetTester tester) =>
    _screen.height - tester.getBottomLeft(find.byType(MyLocationButton)).dy;

double _mapBottomPadding(WidgetTester tester) =>
    tester.widget<GoogleMap>(find.byType(GoogleMap)).padding.bottom;

void main() {
  group('MissionPage', () {
    for (final kind in MissionSessionKind.values) {
      testWidgets(
        '${kind.name}: 現在地ボタンはシートと一緒に動き、地図の余白は止まったときだけ変わる',
        (tester) async {
          await _pump(tester, kind);
          final closedBottom = _buttonBottom(tester);
          final closedPadding = _mapBottomPadding(tester);
          expect(closedBottom, moreOrLessEquals(closedPadding + 12));

          await tester.tap(find.text('ミッション'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump();
          final openHeight = _screen.height * MissionSpotSheet.maxSize;
          expect(_buttonBottom(tester), greaterThan(closedBottom));
          expect(_buttonBottom(tester), lessThan(openHeight + 12));
          expect(_mapBottomPadding(tester), closedPadding);

          await tester.pumpAndSettle();
          expect(_buttonBottom(tester), moreOrLessEquals(openHeight + 12));
          expect(_mapBottomPadding(tester), moreOrLessEquals(openHeight));

          await tester.tap(find.text('ミッション'));
          await tester.pumpAndSettle();
          expect(_buttonBottom(tester), moreOrLessEquals(closedBottom));
          expect(_mapBottomPadding(tester), moreOrLessEquals(closedPadding));
        },
        // 地図のネイティブの部品はテストで作れないので、代わりの文字が出る OS にする
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );
    }
  });
}
