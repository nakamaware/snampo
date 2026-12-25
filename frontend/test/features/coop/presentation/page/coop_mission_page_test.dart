import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/core/domain/room_code.dart';
import 'package:snampo/features/coop/domain/entity/coop_session.dart';
import 'package:snampo/features/coop/domain/entity/room.dart';
import 'package:snampo/features/coop/presentation/page/coop_mission_page.dart';
import 'package:snampo/features/coop/presentation/store/coop_mission_store.dart';
import 'package:snampo/features/coop/presentation/store/coop_room_streams.dart';
import 'package:snampo/features/coop/presentation/store/coop_session_store.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/presentation/page/camera_page.dart';
import 'package:snampo/features/mission/presentation/page/spot_result_page.dart';
import 'package:snampo/features/mission/presentation/store/mission_progress_store.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';

import '../../../../helper/fake_google_maps_platform.dart';
import '../../domain/entity/coop_fixtures.dart';
import '../coop_store_fakes.dart';

const _found = CheckpointProgress(
  discovererUid: 'other',
  discovererNickname: 'other',
);

const _foundWithThumb = CheckpointProgress(
  discovererUid: 'other',
  discovererNickname: 'other',
  discovererThumbPath: 'thumb.jpg',
);

class _FakeSession extends CoopSessionStore {
  @override
  Future<CoopSession?> build() async => CoopSession(roomCode: code, uid: 'me');
}

class _FakeMissionStore extends CoopMissionStore {
  @override
  CoopMissionState build(RoomCode roomCode) =>
      const CoopMissionState(isReady: true);

  @override
  Future<void> get finalSpotSynced async {}

  void discover(int spotIndex) {
    state = state.copyWith(
      discovery: CoopDiscoveryEvent(
        id: spotIndex,
        spotIndex: spotIndex,
        discovererName: 'other',
      ),
    );
  }

  void discoverLast(int spotIndex) {
    state = state.copyWith(
      finalDiscovery: CoopDiscoveryEvent(
        id: spotIndex,
        spotIndex: spotIndex,
        discovererName: 'other',
      ),
    );
  }
}

class _Progress extends ProgressOf {
  _Progress(super.initial);

  void reflect(int index, CheckpointProgress checkpoint) {
    final current = state.requireValue!;
    state = AsyncValue.data(
      current.copyWith(
        checkpoints: [...current.checkpoints]..[index] = checkpoint,
      ),
    );
  }
}

void main() {
  group('カメラ画面を開いている間に先を越されたとき', () {
    late _Progress progress;
    late _FakeMissionStore store;
    late StreamController<Room> roomUpdates;

    /// スポット 0 のカメラ画面を開く
    Future<void> openCamera(
      WidgetTester tester, {
      List<CheckpointProgress?> checkpoints = const [null, null, null, null],
    }) async {
      FakeGoogleMapsPlatform.install();
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      roomUpdates = StreamController<Room>();
      addTearDown(roomUpdates.close);
      final router = GoRouter(
        initialLocation: '/mission',
        routes: [
          GoRoute(path: '/mission', builder: (_, _) => const CoopMissionPage()),
          GoRoute(
            path: '/camera',
            builder: (context, state) {
              final args = state.extra! as CameraPageArgs;
              return Scaffold(
                body: ValueListenableBuilder(
                  valueListenable: args.blockedReason!,
                  builder:
                      (_, reason, _) => TextButton(
                        onPressed: () => context.pop(),
                        child: Text('カメラ ${reason ?? '撮影できる'}'),
                      ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/spot-result',
            builder: (context, state) {
              final args = state.extra! as SpotResultPageArgs;
              return Scaffold(
                body: TextButton(
                  onPressed: () => context.pop(),
                  child: Text(
                    '結果 ${args.spotIndex} ${args.discovererDisplayName} '
                    '${args.closeLabel}',
                  ),
                ),
              );
            },
          ),
          GoRoute(
            path: '/coop/result',
            builder: (_, _) => const Scaffold(body: Text('プレイ結果')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coopSessionStoreProvider.overrideWith(_FakeSession.new),
            coopRoomProvider(code).overrideWith((ref) => roomUpdates.stream),
            coopMembersProvider(code).overrideWith((ref) => Stream.value([])),
            coopMissionStoreProvider.overrideWith(
              () => store = _FakeMissionStore(),
            ),
            missionProgressStoreProvider(MissionSessionKind.coop).overrideWith(
              () =>
                  progress = _Progress(
                    MissionProgressEntity(
                      startedAt: createdAt,
                      roomCode: code,
                      checkpoints: checkpoints,
                    ),
                  ),
            ),
            persistedMissionProvider.overrideWith(FourSpotMission.new),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ミッション'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('撮影する').hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.text('カメラ 撮影できる'), findsOneWidget);
    }

    Future<void> closeCamera(WidgetTester tester) async {
      await tester.tap(find.text('カメラ 先にotherさんが発見しました'));
      await tester.pumpAndSettle();
    }

    testWidgets('カメラ画面を閉じると、発見者の結果画面が開く', (tester) async {
      await openCamera(tester);
      progress.reflect(0, _foundWithThumb);
      store.discover(0);
      await tester.pumpAndSettle();
      await closeCamera(tester);

      expect(find.text('結果 0 other null'), findsOneWidget);

      await tester.tap(find.text('結果 0 other null'));
      await tester.pumpAndSettle();
      expect(find.text('ミッション'), findsOneWidget);
    });

    testWidgets('サムネを取得できなくても、取得を試し終えていれば開く', (tester) async {
      await openCamera(tester);
      progress.reflect(0, _found);
      store.discover(0);
      await tester.pumpAndSettle();
      await closeCamera(tester);

      expect(find.text('結果 0 other null'), findsOneWidget);
    });

    testWidgets('サムネの取得中にカメラ画面を閉じたら、取得を試し終えてから 1 度だけ開く', (tester) async {
      await openCamera(tester);
      progress.reflect(0, _found);
      await tester.pumpAndSettle();
      await closeCamera(tester);
      expect(find.text('結果 0 other null'), findsNothing);

      progress.reflect(0, _foundWithThumb);
      store.discover(0);
      await tester.pumpAndSettle();
      expect(find.text('結果 0 other null'), findsOneWidget);

      await tester.tap(find.text('結果 0 other null'));
      await tester.pumpAndSettle();
      expect(find.text('ミッション'), findsOneWidget);
    });

    testWidgets('複数の発見が同時に届いても、サムネが届いたら 1 度だけ開く', (tester) async {
      await openCamera(tester);
      progress
        ..reflect(0, _found)
        ..reflect(1, _found);
      await tester.pumpAndSettle();
      await closeCamera(tester);
      expect(find.text('結果 0 other null'), findsNothing);

      progress
        ..reflect(0, _foundWithThumb)
        ..reflect(1, _foundWithThumb);
      await tester.pumpAndSettle();
      expect(find.text('結果 0 other null'), findsOneWidget);

      await tester.tap(find.text('結果 0 other null'));
      await tester.pumpAndSettle();
      expect(find.text('ミッション'), findsOneWidget);
    });

    testWidgets('複数の発見が同時に届き、サムネが届かなければ、10 秒で開く', (tester) async {
      await openCamera(tester);
      progress
        ..reflect(0, _found)
        ..reflect(1, _found);
      await tester.pumpAndSettle();
      await closeCamera(tester);

      await tester.pump(const Duration(seconds: 8));
      expect(find.text('結果 0 other null'), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('結果 0 other null'), findsOneWidget);
    });

    testWidgets('サムネを待つ間も次のスポットを撮影でき、サムネが届いても割り込まない', (tester) async {
      await openCamera(tester);
      progress
        ..reflect(0, _found)
        ..reflect(1, _found);
      await tester.pumpAndSettle();
      await closeCamera(tester);

      for (var i = 0; i < 2; i++) {
        await tester.drag(find.byType(PageView), const Offset(-300, 0));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('撮影する').hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.text('カメラ 撮影できる'), findsOneWidget);

      progress.reflect(0, _foundWithThumb);
      await tester.pumpAndSettle();
      expect(find.text('カメラ 撮影できる'), findsOneWidget);
    });

    /// サムネの取得中にカメラ画面を閉じ、シートから自分で結果画面を開いて閉じる
    Future<void> viewResultByMyself(WidgetTester tester) async {
      await closeCamera(tester);
      await tester.tap(find.text('結果を見る').hitTestable().first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('結果 0 null null'));
      await tester.pumpAndSettle();
      expect(find.text('ミッション'), findsOneWidget);
    }

    testWidgets('自分で結果を見終えたスポットは、サムネが届いても開き直さない', (tester) async {
      await openCamera(tester);
      progress.reflect(0, _found);
      await tester.pumpAndSettle();
      await viewResultByMyself(tester);

      progress.reflect(0, _foundWithThumb);
      store.discover(0);
      await tester.pumpAndSettle();
      expect(find.text('ミッション'), findsOneWidget);
    });

    testWidgets('自分で結果を見終えたスポットは、サムネが届かないまま 10 秒たっても開き直さない', (tester) async {
      await openCamera(tester);
      progress.reflect(0, _found);
      await tester.pumpAndSettle();
      await viewResultByMyself(tester);

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('ミッション'), findsOneWidget);
    });

    testWidgets('最後のスポットの結果を自分で見終えていたら、開き直さずにプレイ結果へ移る', (tester) async {
      await openCamera(
        tester,
        checkpoints: const [
          null,
          _foundWithThumb,
          _foundWithThumb,
          _foundWithThumb,
        ],
      );
      progress.reflect(0, _found);
      await tester.pumpAndSettle();
      await viewResultByMyself(tester);

      progress.reflect(0, _foundWithThumb);
      store.discoverLast(0);
      roomUpdates.add(
        fourSpotRoom(status: RoomStatus.finished).copyWith(
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          finishReason: FinishReason.allCleared,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('プレイ結果'), findsOneWidget);
    });

    testWidgets('サムネを取得できないまま開いて閉じたら、もう一度は開かない', (tester) async {
      await openCamera(tester);
      progress.reflect(0, _found);
      await tester.pumpAndSettle();
      await closeCamera(tester);
      store.discover(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('結果 0 other null'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('ミッション'), findsOneWidget);
    });

    testWidgets('最後のスポットなら、結果画面を 1 度だけ開き、閉じるとプレイ結果へ移る', (tester) async {
      await openCamera(
        tester,
        checkpoints: const [
          null,
          _foundWithThumb,
          _foundWithThumb,
          _foundWithThumb,
        ],
      );
      progress.reflect(0, _foundWithThumb);
      store.discoverLast(0);
      roomUpdates.add(
        fourSpotRoom(status: RoomStatus.finished).copyWith(
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          finishReason: FinishReason.allCleared,
        ),
      );
      await tester.pumpAndSettle();
      await closeCamera(tester);

      expect(find.text('結果 0 other 結果を見る'), findsOneWidget);

      await tester.tap(find.text('結果 0 other 結果を見る'));
      await tester.pumpAndSettle();
      expect(find.text('プレイ結果'), findsOneWidget);
    });
  });
}
