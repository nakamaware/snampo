import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/core/domain/radius.dart';
import 'package:snampo/core/domain/room_code.dart';
import 'package:snampo/features/mission/application/usecase/create_random_mission_use_case.dart';
import 'package:snampo/features/mission/di/mission_provider.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/presentation/component/mission_loading_view.dart';
import 'package:snampo/features/mission/presentation/page/mission_page.dart';
import 'package:snampo/features/mission/presentation/store/mission_progress_store.dart';
import 'package:snampo/features/mission/presentation/store/mission_store.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';

import '../../../../helper/fake_google_maps_platform.dart';
import '../../../coop/domain/entity/coop_fixtures.dart';
import '../../../coop/presentation/coop_store_fakes.dart';

class _CreateMission implements CreateRandomMissionUseCase {
  @override
  Future<MissionEntity> call(Radius radius) async => fourSpotMission;
}

/// 続きのない保存枠
class _NoMission extends PersistedMission {
  @override
  Future<MissionEntity?> build(MissionSessionKind kind) async => null;
}

/// 片付けが [gate] まで終わらず、最初の [failures] 回は失敗する進捗
class _SlowProgress extends ProgressOf {
  _SlowProgress(super.initial, {required this.gate, this.failures = 0});

  final Future<void> gate;
  int failures;

  @override
  Future<void> restartProgress(
    int checkpointCount, {
    RoomCode? roomCode,
  }) async {
    await gate;
    if (failures > 0) {
      failures--;
      throw StateError('保存できない');
    }
    await super.restartProgress(checkpointCount, roomCode: roomCode);
  }
}

MissionProgressEntity _progress(List<String?> photos) => MissionProgressEntity(
  startedAt: createdAt,
  checkpoints: [
    for (final photo in photos)
      if (photo == null) null else CheckpointProgress(userPhotoPath: photo),
  ],
);

void main() {
  group('MissionPage の進捗の用意', () {
    late FakePhotoStorage photos;
    late ProviderContainer container;

    setUp(() {
      FakeGoogleMapsPlatform.install();
      photos = FakePhotoStorage();
    });

    MissionProgressEntity? progressOf(MissionSessionKind kind) =>
        container.read(missionProgressStoreProvider(kind)).value;

    Future<void> open(
      WidgetTester tester,
      MissionPage page, {
      required MissionProgressStoreNotifier Function() progress,
      PersistedMission Function() mission = FourSpotMission.new,
      bool isMissionReady = false,
    }) async {
      container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          createRandomMissionUseCaseProvider.overrideWithValue(
            _CreateMission(),
          ),
          persistedMissionProvider.overrideWith(mission),
          missionProgressStoreProvider.overrideWith(progress),
          photoStorageProvider.overrideWithValue(photos),
        ],
      );
      addTearDown(container.dispose);
      if (isMissionReady) {
        final params = MissionStoreParams.random(radius: Radius(meters: 500));
        container.listen(missionStoreProvider(params), (_, _) {});
        await container.read(missionStoreProvider(params).future);
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: page),
        ),
      );
      // 読み込み中の画面のアニメーションは止まらないので、pumpAndSettle は使わない
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    testWidgets('新しいミッションでは、前の写真を消して進捗とミッションを保存する', (tester) async {
      await open(
        tester,
        MissionPage(radius: 500),
        progress: () => ProgressOf(_progress(['old.jpg', null])),
        mission: _NoMission.new,
      );

      expect(photos.deleted, ['old.jpg']);
      expect(progressOf(MissionSessionKind.solo)!.checkpoints, [
        null,
        null,
        null,
        null,
      ]);
      expect(
        container.read(persistedMissionProvider(MissionSessionKind.solo)).value,
        fourSpotMission,
      );
      expect(find.byType(SnapView), findsOneWidget);
    });

    testWidgets('画面を開く前にミッションが届いていても、進捗を始める', (tester) async {
      await open(
        tester,
        MissionPage(radius: 500),
        progress: () => ProgressOf(null),
        mission: _NoMission.new,
        isMissionReady: true,
      );

      expect(progressOf(MissionSessionKind.solo)!.checkpoints, hasLength(4));
    });

    testWidgets('進捗の用意が終わるまでは、撮影できる画面を出さない', (tester) async {
      final gate = Completer<void>();
      await open(
        tester,
        MissionPage(radius: 500),
        progress: () => _SlowProgress(null, gate: gate.future),
        mission: _NoMission.new,
      );
      expect(find.byType(MissionLoadingView), findsOneWidget);
      expect(find.byType(SnapView), findsNothing);

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(SnapView), findsOneWidget);
    });

    testWidgets('進捗を用意できなければ知らせて、やり直せる', (tester) async {
      final progress = _SlowProgress(null, gate: Future.value(), failures: 1);
      await open(
        tester,
        MissionPage(radius: 500),
        progress: () => progress,
        mission: _NoMission.new,
      );
      expect(find.text('ミッションを始められませんでした'), findsOneWidget);
      expect(find.byType(SnapView), findsNothing);

      await tester.tap(find.text('もう一度試す'));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.byType(SnapView), findsOneWidget);
      expect(progressOf(MissionSessionKind.solo)!.checkpoints, hasLength(4));
    });

    testWidgets('再開では、保存した写真をそのまま残す', (tester) async {
      final saved = _progress(['a.jpg', null, null, null]);
      await open(
        tester,
        const MissionPage.resume(),
        progress: () => ProgressOf(saved),
      );

      expect(progressOf(MissionSessionKind.solo), saved);
      expect(photos.deleted, isEmpty);
      expect(find.byType(SnapView), findsOneWidget);
    });

    testWidgets('再開で進捗がなければ、スポットの数だけ始める', (tester) async {
      await open(
        tester,
        const MissionPage.resume(),
        progress: () => ProgressOf(null),
      );

      expect(progressOf(MissionSessionKind.solo)!.checkpoints, hasLength(4));
    });

    testWidgets('再開でスポットの数が合わなければ、写真を片付けて始め直す', (tester) async {
      await open(
        tester,
        const MissionPage.resume(),
        progress: () => ProgressOf(_progress(['a.jpg', null])),
      );

      expect(progressOf(MissionSessionKind.solo)!.checkpoints, [
        null,
        null,
        null,
        null,
      ]);
      expect(photos.deleted, ['a.jpg']);
    });

    testWidgets('協力プレイの再開では、進捗に手を付けない', (tester) async {
      await open(
        tester,
        const MissionPage.resume(kind: MissionSessionKind.coop),
        progress: () => ProgressOf(null),
      );

      expect(progressOf(MissionSessionKind.coop), isNull);
      expect(find.byType(SnapView), findsOneWidget);
    });
  });
}
