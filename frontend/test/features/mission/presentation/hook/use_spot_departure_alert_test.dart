import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/image_coordinate.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/domain/entity/spot_proximity_state.dart';
import 'package:snampo/features/mission/presentation/hook/use_spot_departure_alert.dart';
import 'package:snampo/features/mission/presentation/store/spot_proximity_store.dart';

/// 監視の開始と停止だけを記録するストア
class _FakeSpotProximityStore extends SpotProximityStoreNotifier {
  final _alerts = StreamController<SpotDepartureAlertEvent>.broadcast();

  /// 監視しているミッション (監視していなければ null)
  MissionEntity? monitoring;

  @override
  Stream<SpotDepartureAlertEvent> get alertEvents => _alerts.stream;

  @override
  SpotProximityState? build(MissionSessionKind kind) {
    ref.onDispose(_alerts.close);
    return null;
  }

  @override
  void startMonitoring(MissionEntity mission) => monitoring = mission;

  @override
  void stopMonitoring() => monitoring = null;

  void alert() => _alerts.add(
    const SpotDepartureAlertEvent(spotIndex: 0, spotName: 'Spot 1'),
  );
}

class _HookPage extends HookConsumerWidget {
  const _HookPage(this.mission);

  final MissionEntity? mission;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useSpotDepartureAlert(ref, kind: MissionSessionKind.solo, mission: mission);
    return const Scaffold();
  }
}

void main() {
  final mission = MissionEntity(
    departure: Coordinate(latitude: 35.68, longitude: 139.76),
    destination: ImageCoordinate(
      coordinate: Coordinate(latitude: 35.69, longitude: 139.76),
      imageBase64: '',
      name: '東京駅',
    ),
    overviewPolyline: '',
  );

  late _FakeSpotProximityStore store;

  setUp(() => store = _FakeSpotProximityStore());

  Future<void> pumpPage(WidgetTester tester, MissionEntity? mission) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          spotProximityStoreProvider(
            MissionSessionKind.solo,
          ).overrideWith(() => store),
        ],
        child: MaterialApp(home: _HookPage(mission)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> closePage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('ミッションが決まったら監視を始める', (tester) async {
    await pumpPage(tester, null);
    expect(store.monitoring, isNull);

    await pumpPage(tester, mission);
    expect(store.monitoring, mission);

    await closePage(tester);
  });

  testWidgets('スポットから離れたら、アプリ内でお知らせする', (tester) async {
    await pumpPage(tester, mission);

    store.alert();
    await tester.pumpAndSettle();

    expect(find.textContaining('Spot 1 から離れています'), findsOneWidget);

    await closePage(tester);
  });

  testWidgets('画面を閉じたら監視を止める', (tester) async {
    await pumpPage(tester, mission);
    expect(store.monitoring, mission);

    await closePage(tester);
    expect(store.monitoring, isNull);
  });
}
