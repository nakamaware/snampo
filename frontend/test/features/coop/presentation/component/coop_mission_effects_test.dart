import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/core/domain/room_code.dart';
import 'package:snampo/features/coop/domain/entity/room.dart';
import 'package:snampo/features/coop/presentation/component/coop_mission_effects.dart';
import 'package:snampo/features/coop/presentation/store/coop_mission_store.dart';
import 'package:snampo/features/coop/presentation/store/coop_room_streams.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/domain/entity/spot_proximity_state.dart';
import 'package:snampo/features/mission/presentation/page/spot_result_page.dart';
import 'package:snampo/features/mission/presentation/store/mission_progress_store.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';
import 'package:snampo/features/mission/presentation/store/spot_proximity_store.dart';

import '../../domain/entity/coop_fixtures.dart';
import '../coop_store_fakes.dart';

/// 他の人がその場で最後のスポット (GOAL) を発見した状態のストア
///
/// 最後のスポットの反映 (発見者とサムネ) は [synced] が終わるまで終わらない。
class _FinalDiscoveryStore extends CoopMissionStore {
  _FinalDiscoveryStore(this.synced);

  final Completer<void> synced;

  @override
  CoopMissionState build(RoomCode roomCode) => const CoopMissionState(
    isReady: true,
    finalDiscovery: CoopDiscoveryEvent(
      id: 1,
      spotIndex: 3,
      discovererName: 'other',
    ),
  );

  @override
  Future<void> get finalSpotSynced => synced.future;

  /// 他の人がその場でスポットを発見した (その前のスポットの反映が終わった)
  void discover(CoopDiscoveryEvent discovery) {
    state = state.copyWith(discovery: discovery);
  }
}

/// スポット見逃しの監視を止めた回数を数えるストア
class _FakeProximityStore extends SpotProximityStoreNotifier {
  int stopCount = 0;

  @override
  SpotProximityState? build(MissionSessionKind kind) => null;

  @override
  void stopMonitoring() => stopCount++;
}

void main() {
  group('CoopMissionEffects', () {
    late StreamController<Room> roomUpdates;
    late Completer<void> synced;
    late _FinalDiscoveryStore store;
    late _FakeProximityStore proximity;

    /// 全スポットのクリアで終わったルーム
    Room finishedRoom({DateTime? finishedAt}) =>
        fourSpotRoom(status: RoomStatus.finished).copyWith(
          // 期限切れで結果画面へ移らないよう、遊べる期限内にする
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          finishReason: FinishReason.allCleared,
          finishedAt: finishedAt,
        );

    /// Mission 画面を開く ([roomUpdates] でルームを、[synced] で最後のスポットの反映を進める)
    Future<void> openMission(WidgetTester tester) async {
      // 待ち合わせはテストの中で作る (テストの時計で進めるため)
      roomUpdates = StreamController<Room>();
      addTearDown(roomUpdates.close);
      synced = Completer<void>();
      final router = GoRouter(
        initialLocation: '/mission',
        routes: [
          GoRoute(
            path: '/mission',
            builder:
                (_, _) => CoopMissionEffects(
                  roomCode: code,
                  // Mission 画面のように、ミッションと進捗を読んでおく
                  child: Consumer(
                    builder: (context, ref, _) {
                      ref
                        ..watch(
                          persistedMissionProvider(MissionSessionKind.coop),
                        )
                        ..watch(
                          missionProgressStoreProvider(MissionSessionKind.coop),
                        );
                      return const Scaffold(body: Text('mission'));
                    },
                  ),
                ),
          ),
          GoRoute(
            path: '/spot-result',
            builder: (context, state) {
              final args = state.extra! as SpotResultPageArgs;
              return Scaffold(
                body: TextButton(
                  onPressed: () => context.pop(),
                  child: Text('spot ${args.spotIndex} · ${args.closeLabel}'),
                ),
              );
            },
          ),
          GoRoute(
            path: '/coop/result',
            builder: (_, _) => const Scaffold(body: Text('result')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coopRoomProvider(code).overrideWith((ref) => roomUpdates.stream),
            coopMembersProvider(code).overrideWith((ref) => Stream.value([])),
            coopMissionStoreProvider.overrideWith(
              () => store = _FinalDiscoveryStore(synced),
            ),
            missionProgressStoreProvider.overrideWith(
              () => ProgressOf(
                MissionProgressEntity(
                  startedAt: createdAt,
                  roomCode: code,
                  checkpoints: const [
                    null,
                    null,
                    CheckpointProgress(
                      discovererUid: 'other',
                      discovererNickname: 'other',
                    ),
                    CheckpointProgress(
                      discovererUid: 'other',
                      discovererNickname: 'other',
                    ),
                  ],
                ),
              ),
            ),
            persistedMissionProvider.overrideWith(FourSpotMission.new),
            spotProximityStoreProvider.overrideWith(
              () => proximity = _FakeProximityStore(),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('ゲームが終了したら、結果画面へ移る前でも、スポット見逃しの監視を止める', (tester) async {
      await openMission(tester);
      ProviderScope.containerOf(
        tester.element(find.text('mission')),
      ).read(spotProximityStoreProvider(MissionSessionKind.coop));

      roomUpdates.add(finishedRoom());
      await tester.pumpAndSettle();
      // 監視は、build が終わってから止まる
      await tester.pump(const Duration(milliseconds: 1));

      expect(find.text('result'), findsNothing);
      expect(proximity.stopCount, 1);

      // 最後のスポットの待ち合わせを終わらせる
      synced.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('終了の確定 (finishedAt) が遅れて届いても、最後のスポットを開いてから結果画面へ移る', (
      tester,
    ) async {
      await openMission(tester);

      // この端末が finished を書いた (まだ終了日時がない) あと、サーバで確定した値が届く
      roomUpdates.add(finishedRoom());
      await tester.pumpAndSettle();
      roomUpdates.add(finishedRoom(finishedAt: DateTime.now()));
      await tester.pumpAndSettle();
      synced.complete();
      await tester.pumpAndSettle();

      expect(find.text('spot 3 · 結果を見る'), findsOneWidget);

      await tester.tap(find.text('spot 3 · 結果を見る'));
      await tester.pumpAndSettle();

      expect(find.text('result'), findsOneWidget);
    });

    testWidgets('最後のスポットの反映が終わらなくても (サムネの取得中など)、待ち続けずに最後のスポットを開く', (
      tester,
    ) async {
      await openMission(tester);

      roomUpdates.add(finishedRoom(finishedAt: DateTime.now()));
      await tester.pumpAndSettle();
      expect(find.text('spot 3 · 結果を見る'), findsNothing);

      // 反映は終わらないまま、時間が経つ
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();

      expect(find.text('spot 3 · 結果を見る'), findsOneWidget);
    });

    testWidgets('最後のスポットを開く前の待ち合わせの間に、その前のスポットの結果画面が開いても、重ねて開かず、最後は結果画面へ移る', (
      tester,
    ) async {
      await openMission(tester);

      // 最後のスポット (3) の発見で終わったが、その前のスポット (2) の反映 (サムネの取得) が続いている
      roomUpdates.add(finishedRoom(finishedAt: DateTime.now()));
      await tester.pumpAndSettle();
      // その前のスポットの反映が終わり、その結果画面が開く
      store.discover(
        const CoopDiscoveryEvent(id: 2, spotIndex: 2, discovererName: 'other'),
      );
      await tester.pumpAndSettle();
      synced.complete();
      await tester.pumpAndSettle();

      expect(find.text('spot 2 · null'), findsOneWidget);
      expect(find.text('spot 3 · 結果を見る'), findsNothing);

      await tester.tap(find.text('spot 2 · null'));
      await tester.pumpAndSettle();
      expect(find.text('spot 3 · 結果を見る'), findsOneWidget);

      await tester.tap(find.text('spot 3 · 結果を見る'));
      await tester.pumpAndSettle();
      expect(find.text('result'), findsOneWidget);
    });

    testWidgets(
      '最後のスポットを開く前の待ち合わせの間に、その前のスポットの結果画面を開いて閉じても、最後のスポットを開いてから結果画面へ移る',
      (tester) async {
        await openMission(tester);

        roomUpdates.add(finishedRoom(finishedAt: DateTime.now()));
        await tester.pumpAndSettle();
        // 待ち合わせの間に、その前のスポットの結果画面が開き、それを閉じる
        store.discover(
          const CoopDiscoveryEvent(
            id: 2,
            spotIndex: 2,
            discovererName: 'other',
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('spot 2 · null'));
        await tester.pumpAndSettle();
        expect(find.text('result'), findsNothing);

        synced.complete();
        await tester.pumpAndSettle();
        expect(find.text('spot 3 · 結果を見る'), findsOneWidget);

        await tester.tap(find.text('spot 3 · 結果を見る'));
        await tester.pumpAndSettle();
        expect(find.text('result'), findsOneWidget);
      },
    );
  });
}
