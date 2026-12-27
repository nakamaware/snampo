import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/image_coordinate.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/application/interface/location_service.dart';
import 'package:snampo/features/mission/application/interface/notification_service.dart';
import 'package:snampo/features/mission/di/mission_provider.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/domain/entity/spot_proximity_state.dart';
import 'package:snampo/features/mission/presentation/store/mission_progress_store.dart';
import 'package:snampo/features/mission/presentation/store/spot_proximity_store.dart';

class _FakeLocationService implements ILocationService {
  final controller = StreamController<Coordinate>.broadcast();

  /// 端末の位置情報を使えるか
  bool available = true;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<Coordinate> getCurrentPosition() async => _northOfSpot1(0);

  @override
  Stream<Coordinate> getPositionStream() => controller.stream;
}

class _FakeNotificationService implements INotificationService {
  /// 表示中の通知 (ID → 本文)
  final shown = <int, String>{};

  /// 表示した回数
  int showCount = 0;
  int initializeCount = 0;
  bool shouldThrow = false;

  @override
  Future<void> initialize() async {
    initializeCount++;
    if (shouldThrow) throw Exception('Initialize error');
  }

  @override
  Future<void> showDepartureAlert({
    required int id,
    required String title,
    required String body,
  }) async {
    if (shouldThrow) throw Exception('Notification error');
    showCount++;
    shown[id] = body;
  }

  @override
  Future<void> cancel(int id) async {
    if (shouldThrow) throw Exception('Cancel error');
    shown.remove(id);
  }
}

class _FakeProgress extends MissionProgressStoreNotifier {
  @override
  Future<MissionProgressEntity?> build(MissionSessionKind kind) async => null;

  void setCheckpoints(List<CheckpointProgress?> checkpoints) {
    state = AsyncData(
      MissionProgressEntity(
        startedAt: DateTime(2026),
        checkpoints: checkpoints,
      ),
    );
  }
}

/// Spot 1 から北へ [meters] の地点 (目的地は約 420m 北)
Coordinate _northOfSpot1(double meters) =>
    Coordinate(latitude: 35.6812 + meters / 110950, longitude: 139.7671);

const _own = CheckpointProgress(userPhotoPath: 'photo.jpg');
const _others = CheckpointProgress(discovererUid: 'other');

void main() {
  late _FakeLocationService location;
  late _FakeNotificationService notifications;
  late ProviderContainer container;

  final mission = MissionEntity(
    departure: _northOfSpot1(-130),
    destination: ImageCoordinate(
      coordinate: _northOfSpot1(420),
      imageBase64: '',
      name: '東京駅',
    ),
    overviewPolyline: '',
    waypoints: [
      ImageCoordinate(
        coordinate: _northOfSpot1(0),
        imageBase64: '',
        name: '経由地A',
      ),
    ],
  );

  setUp(() {
    location = _FakeLocationService();
    notifications = _FakeNotificationService();
    container = ProviderContainer(
      overrides: [
        locationServiceProvider.overrideWithValue(location),
        notificationServiceProvider.overrideWithValue(notifications),
        missionProgressStoreProvider.overrideWith(_FakeProgress.new),
      ],
    );
  });

  tearDown(() {
    container.dispose();
    location.controller.close();
  });

  /// [kind] の監視を始めて、[body] で動かす
  void monitor(
    void Function(
      FakeAsync async,
      SpotProximityStoreNotifier store,
      List<SpotDepartureAlertEvent> alerts,
    )
    body, {
    MissionSessionKind kind = MissionSessionKind.solo,
    List<CheckpointProgress?>? checkpoints = const [null, null],
  }) {
    fakeAsync((async) {
      final progress = container.read(
        missionProgressStoreProvider(kind).notifier,
      );
      async.flushMicrotasks();
      if (checkpoints != null) {
        (progress as _FakeProgress).setCheckpoints(checkpoints);
      }
      final store = container.read(spotProximityStoreProvider(kind).notifier);
      final alerts = <SpotDepartureAlertEvent>[];
      final sub = store.alertEvents.listen(alerts.add);
      store.startMonitoring(mission);
      async.flushMicrotasks();
      body(async, store, alerts);
      sub.cancel();
      async.flushMicrotasks();
    });
  }

  /// Spot 1 から北へ [meters] の地点に着く (平均が追いつくまで測位する)
  void arrive(FakeAsync async, double meters) {
    for (var i = 0; i < 5; i++) {
      location.controller.add(_northOfSpot1(meters));
      async.flushMicrotasks();
    }
  }

  void setCheckpoints(
    FakeAsync async,
    List<CheckpointProgress?> checkpoints, {
    MissionSessionKind kind = MissionSessionKind.solo,
  }) {
    (container.read(missionProgressStoreProvider(kind).notifier)
            as _FakeProgress)
        .setCheckpoints(checkpoints);
    async.flushMicrotasks();
  }

  SpotProximityState? stateOf([
    MissionSessionKind kind = MissionSessionKind.solo,
  ]) => container.read(spotProximityStoreProvider(kind));

  const minute = Duration(seconds: 60);

  group('通知する', () {
    test('スポットに近づいて 30m 以上離れ、60 秒たつと通知する', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(const Duration(seconds: 59));
        expect(alerts, isEmpty);

        async.elapse(const Duration(seconds: 1));

        expect(alerts.single.spotIndex, 0);
        expect(alerts.single.spotName, 'Spot 1');
        expect(notifications.shown[0], startsWith('Spot 1 から'));
      });
    });

    test('離脱中にさらに離れても、60 秒を計り直さない', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(const Duration(seconds: 30));
        arrive(async, 90);
        async.elapse(const Duration(seconds: 30));

        expect(alerts, hasLength(1));
      });
    });

    test('離れた先で測位が揺れても、60 秒を計り直さない', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 60);
        async.elapse(const Duration(seconds: 30));
        arrive(async, 52);
        arrive(async, 60);
        async.elapse(const Duration(seconds: 30));

        expect(alerts, hasLength(1));
      });
    });

    test('引き返したあとにまた離れると、60 秒を計り直して通知する', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(const Duration(seconds: 30));
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(const Duration(seconds: 59));
        expect(alerts, isEmpty);

        async.elapse(const Duration(seconds: 1));

        expect(alerts, hasLength(1));
      });
    });

    test('Spot 1 をクリアしたら、次の番号のスポットを監視する', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        setCheckpoints(async, [_own, null]);
        arrive(async, 420);
        arrive(async, 370);
        async.elapse(minute);

        expect(alerts.single.spotIndex, 1);
        expect(alerts.single.spotName, 'Spot 2');
      });
    });

    test('通知したあとは、クリアするまで次の番号へ進まず、もう一度は通知しない', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);
        expect(stateOf(), isNull);

        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);
        expect(alerts, hasLength(1));
        expect(notifications.showCount, 1);

        setCheckpoints(async, [_own, null]);
        expect(stateOf()!.spotIndex, 1);
      });
    });

    test('監視を始めるときに、通知の許可を求める', () {
      monitor((async, store, alerts) {
        expect(notifications.initializeCount, 1);
      });
    });
  });

  group('通知しない', () {
    test('60 秒の間に引き返したとき', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(const Duration(seconds: 30));
        arrive(async, 10);
        async.elapse(minute);

        expect(alerts, isEmpty);
        expect(stateOf()!.status, SpotProximityStatus.approaching);
      });
    });

    test('60 秒の間に、自分がクリアしたとき', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        setCheckpoints(async, [_own, null]);
        async.elapse(minute);

        expect(alerts, isEmpty);
        expect(notifications.showCount, 0);
        expect(stateOf()!.spotIndex, 1);
      });
    });

    test('60 秒の間に、協力プレイの他の人がクリアしたとき', () {
      monitor(kind: MissionSessionKind.coop, (async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        expect(
          stateOf(MissionSessionKind.coop)!.status,
          SpotProximityStatus.departing,
        );
        setCheckpoints(async, [_others, null], kind: MissionSessionKind.coop);
        async.elapse(minute);

        expect(alerts, isEmpty);
        expect(notifications.showCount, 0);
      });
    });

    test('Spot 1 が未クリアのまま、先の番号のスポットから離れたとき', () {
      monitor((async, store, alerts) {
        arrive(async, 420);
        arrive(async, 370);
        async.elapse(minute);

        expect(alerts, isEmpty);
      });
    });

    test('通知を受けて Spot 1 へ戻るときに、近くまで来ていた次のスポットから離れたとき', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 340);
        async.elapse(minute);
        expect(alerts.single.spotIndex, 0);

        arrive(async, 340);
        arrive(async, 200);
        async.elapse(minute);
        arrive(async, 0);
        setCheckpoints(async, [_own, null]);
        async.elapse(minute);

        expect(alerts, hasLength(1));
      });
    });

    test('クリアした直後に、次のスポットと反対へ歩いたとき', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        setCheckpoints(async, [_own, null]);
        arrive(async, -100);
        async.elapse(minute);

        expect(alerts, isEmpty);
      });
    });

    test('進捗を読み込み終わるまでは判定しない', () {
      monitor(checkpoints: null, (async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);

        expect(alerts, isEmpty);
        expect(stateOf(), isNull);
      });
    });
  });

  group('クリアの反映', () {
    test('通知したあとにクリアすると、表示中の通知を消す', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);
        expect(notifications.shown, contains(0));

        setCheckpoints(async, [_own, null]);

        expect(notifications.shown, isEmpty);
      });
    });

    test('全スポットをクリアすると、監視する対象がなくなる', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        setCheckpoints(async, [_own, _own]);

        expect(stateOf(), isNull);
      });
    });

    test('発見の共有に失敗して最後のスポットが未クリアに戻ったら、監視を再開する', () {
      monitor(kind: MissionSessionKind.coop, checkpoints: [_others, null], (
        async,
        store,
        alerts,
      ) {
        arrive(async, 420);
        setCheckpoints(async, [_others, _own], kind: MissionSessionKind.coop);
        setCheckpoints(async, [_others, null], kind: MissionSessionKind.coop);
        arrive(async, 420);
        arrive(async, 370);
        async.elapse(minute);

        expect(alerts.single.spotIndex, 1);
      });
    });
  });

  test('ソロと協力プレイで、通知の ID が重ならない', () {
    for (final kind in MissionSessionKind.values) {
      monitor(kind: kind, (async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);
      });
    }

    expect(notifications.shown, hasLength(2));
  });

  group('監視の開始と停止', () {
    test('止めると、表示中の通知がなくなる', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);
        expect(notifications.shown, isNotEmpty);

        store.stopMonitoring();
        async.flushMicrotasks();

        expect(stateOf(), isNull);
        expect(notifications.shown, isEmpty);
      });
    });

    test('60 秒を計っている間に止めると、通知しない', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        store.stopMonitoring();
        async.elapse(minute);

        expect(alerts, isEmpty);
      });
    });

    test('止めたあとに始め直しても、通知する', () {
      monitor((async, store, alerts) {
        store
          ..stopMonitoring()
          ..startMonitoring(mission);
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);

        expect(alerts, hasLength(1));
      });
    });

    /// 端末の位置情報をオフにする
    void turnOffLocation(FakeAsync async) {
      location.available = false;
      location.controller.addError(Exception('GPS error'));
      async.flushMicrotasks();
    }

    test('位置情報が使えない間は、監視を止める', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        turnOffLocation(async);
        async.elapse(minute);

        expect(location.controller.hasListener, isFalse);
        expect(alerts, isEmpty);
      });
    });

    test('位置情報がまた使えるようになったら、監視を再開して通知する', () {
      monitor((async, store, alerts) {
        turnOffLocation(async);
        async.elapse(minute);
        location.available = true;
        async.elapse(const Duration(seconds: 10));
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);

        expect(alerts, hasLength(1));
      });
    });

    test('60 秒を計っている間に使えなくなっても、再開後に離れていれば計り直して通知する', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        turnOffLocation(async);
        async.elapse(minute);
        expect(alerts, isEmpty);

        location.available = true;
        async.elapse(const Duration(seconds: 10));
        arrive(async, 60);
        async.elapse(minute);

        expect(alerts, hasLength(1));
      });
    });

    test('60 秒を計っている間に使えなくなり、再開後も同じ場所にいれば、計り直して通知する', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        turnOffLocation(async);
        location.available = true;
        async.elapse(const Duration(seconds: 10));
        // 動いていないので、位置は 1 回しか届かない
        location.controller.add(_northOfSpot1(50));
        async.elapse(const Duration(seconds: 59));
        expect(alerts, isEmpty);

        async.elapse(const Duration(seconds: 1));

        expect(alerts, hasLength(1));
      });
    });

    test('60 秒を計っている間に使えなくなり、再開までにスポットへ戻っていれば、通知しない', () {
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        turnOffLocation(async);
        location.available = true;
        async.elapse(const Duration(seconds: 10));
        location.controller.add(_northOfSpot1(0));
        async.elapse(minute);

        expect(alerts, isEmpty);
      });
    });

    test('位置情報を使えるときの一時的なエラーなら、監視を再開する', () {
      monitor((async, store, alerts) {
        location.controller.addError(Exception('temporary'));
        async.elapse(const Duration(seconds: 10));

        expect(location.controller.hasListener, isTrue);
      });
    });

    test('前回の終了時に残った通知を、監視を始めるときに消す', () {
      notifications.shown[1] = '前回の通知';
      monitor((async, store, alerts) {
        expect(notifications.shown, isEmpty);
      });
    });

    test('位置情報の確認を断られたら、再開を試みない', () {
      // Android で「位置情報の精度」の確認を断った場合。再開すると、また確認が出る
      monitor((async, store, alerts) {
        location.controller.addError(const LocationUnavailableException());
        async
          ..flushMicrotasks()
          ..elapse(minute);

        expect(location.controller.hasListener, isFalse);
      });
    });

    test('位置情報を待っている間に監視を止めたら、再開しない', () {
      monitor((async, store, alerts) {
        turnOffLocation(async);
        store.stopMonitoring();
        location.available = true;
        async.elapse(minute);

        expect(location.controller.hasListener, isFalse);
      });
    });

    test('通知の操作が失敗しても、監視を続ける', () {
      notifications.shouldThrow = true;
      monitor((async, store, alerts) {
        arrive(async, 0);
        arrive(async, 50);
        async.elapse(minute);

        expect(alerts, hasLength(1));
        expect(store.stopMonitoring, returnsNormally);
        async.flushMicrotasks();
      });
    });
  });
}
