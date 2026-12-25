import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/core/domain/photo_judge_rank.dart';
import 'package:snampo/features/history/di/history_provider.dart';
import 'package:snampo/features/mission/di/mission_provider.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/presentation/page/mission_page.dart';
import 'package:snampo/features/mission/presentation/page/result_page.dart';
import 'package:snampo/features/mission/presentation/store/mission_progress_store.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';

import '../../../../helper/fake_google_maps_platform.dart';
import '../../../coop/application/coop_fakes.dart';
import '../../../coop/domain/entity/coop_fixtures.dart';
import '../../../coop/presentation/coop_store_fakes.dart';

/// 保存した進捗を記録する
class _Histories extends FakeHistoryRepository {
  _Histories({this.fails = false, this.delay = Duration.zero});

  final bool fails;
  final Duration delay;
  final inserted = <MissionProgressEntity>[];

  @override
  Future<void> insertHistory({
    required String id,
    required MissionEntity mission,
    required MissionProgressEntity progress,
  }) async {
    await Future<void>.delayed(delay);
    if (fails) throw Exception('保存できない');
    inserted.add(progress);
  }
}

/// 保存した進捗を読めない
class _UnreadableProgress extends ProgressOf {
  _UnreadableProgress() : super(null);

  @override
  Future<MissionProgressEntity?> build(MissionSessionKind kind) async =>
      throw Exception('読めない');
}

void main() {
  group('ソロのミッションを途中で終了する', () {
    late _Histories histories;
    late ProviderContainer container;

    Future<void> open(
      WidgetTester tester, {
      required int captured,
      bool historyFails = false,
      Duration historyDelay = Duration.zero,
      bool progressFails = false,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      FakeGoogleMapsPlatform.install();
      histories = _Histories(fails: historyFails, delay: historyDelay);
      container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          persistedMissionProvider.overrideWith(FourSpotMission.new),
          missionProgressStoreProvider.overrideWith(
            () =>
                progressFails
                    ? _UnreadableProgress()
                    : ProgressOf(
                      MissionProgressEntity(
                        startedAt: createdAt,
                        checkpoints: [
                          for (var i = 0; i < 4; i++)
                            i < captured
                                ? CheckpointProgress(
                                  userPhotoPath: '$i.jpg',
                                  judgeRank: PhotoJudgeRank.good,
                                )
                                : null,
                        ],
                      ),
                    ),
          ),
          photoStorageProvider.overrideWithValue(FakePhotoStorage()),
          historyRepositoryProvider.overrideWithValue(histories),
        ],
      );
      addTearDown(container.dispose);
      final router = GoRouter(
        initialLocation: '/mission',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('ホーム')),
          ),
          GoRoute(
            path: '/mission',
            builder: (_, _) => const MissionPage.resume(),
          ),
          GoRoute(path: '/result', builder: (_, _) => const ResultPage()),
          GoRoute(
            path: '/camera',
            builder: (_, _) => const Scaffold(body: Text('カメラ')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    MissionEntity? savedMission() =>
        container.read(persistedMissionProvider(MissionSessionKind.solo)).value;
    MissionProgressEntity? savedProgress() =>
        container
            .read(missionProgressStoreProvider(MissionSessionKind.solo))
            .value;

    Future<void> selectEnd(WidgetTester tester) async {
      await tester.tap(find.byTooltip('メニュー'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ゲーム終了'));
      await tester.pumpAndSettle();
    }

    Future<void> chooseEnd(WidgetTester tester, String answer) async {
      await selectEnd(tester);
      expect(find.text('ゲームを終了しますか?'), findsOneWidget);
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
    }

    testWidgets('撮ったスポットだけ発見にして、履歴に残し、結果画面へ移る', (tester) async {
      await open(tester, captured: 1);

      await chooseEnd(tester, '終了する');

      expect(find.byType(ResultPage), findsOneWidget);
      expect(
        find.textContaining('1 / 4 スポット発見', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('○ 未発見 3'), findsOneWidget);
      expect(histories.inserted.single.checkpoints.nonNulls, hasLength(1));
    });

    testWidgets('1 枚も撮っていなければ、履歴に残さず片付けてホームへ戻る', (tester) async {
      await open(tester, captured: 0);

      await chooseEnd(tester, '終了する');

      expect(find.text('ホーム'), findsOneWidget);
      expect(histories.inserted, isEmpty);
      expect(savedMission(), isNull);
      expect(savedProgress(), isNull);
    });

    testWidgets('キャンセルすると、何も変えずにミッションを続ける', (tester) async {
      for (final captured in [0, 1]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await open(tester, captured: captured);
        final before = savedProgress();

        await chooseEnd(tester, 'キャンセル');

        expect(find.byType(MissionPage), findsOneWidget);
        expect(histories.inserted, isEmpty);
        expect(savedMission(), fourSpotMission);
        expect(savedProgress(), before);
      }
    });

    testWidgets('履歴に保存できなければ、知らせてミッションに残る', (tester) async {
      await open(tester, captured: 1, historyFails: true);

      await chooseEnd(tester, '終了する');

      expect(find.text('履歴の保存に失敗しました'), findsOneWidget);
      expect(find.byType(MissionPage), findsOneWidget);
      expect(savedProgress(), isNotNull);
    });

    testWidgets('メニューから終了して保存している間は、「プレイ結果を見る」でもう一度保存できない', (tester) async {
      await open(tester, captured: 4, historyDelay: const Duration(seconds: 1));
      await selectEnd(tester);
      await tester.tap(find.text('終了する'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('プレイ結果を見る'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(find.byType(ResultPage), findsOneWidget);
      expect(histories.inserted, hasLength(1));
    });

    testWidgets('「プレイ結果を見る」で保存している間は、メニューから終了できない', (tester) async {
      await open(tester, captured: 4, historyDelay: const Duration(seconds: 1));
      await tester.tap(find.text('プレイ結果を見る'));
      await tester.pump();

      await tester.tap(find.byTooltip('メニュー'));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('ゲーム終了'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(histories.inserted, hasLength(1));
    });

    testWidgets('保存している間に戻っても、中断にならず、結果画面へ移る', (tester) async {
      await open(tester, captured: 4, historyDelay: const Duration(seconds: 1));
      await tester.tap(find.text('プレイ結果を見る'));
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('ミッションを中断しますか?'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.byType(ResultPage), findsOneWidget);
      expect(histories.inserted, hasLength(1));
    });

    testWidgets('保存している間は、残りのスポットを撮影できない', (tester) async {
      await open(tester, captured: 1, historyDelay: const Duration(seconds: 1));
      await tester.tap(find.text('ミッション'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      final capture = find.text('撮影する').hitTestable();
      expect(capture, findsWidgets);
      await selectEnd(tester);
      await tester.tap(find.text('終了する'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(capture.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('カメラ'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.byType(ResultPage), findsOneWidget);
    });

    testWidgets('進捗を読めなければ、知らせて、何も消さずにミッションに残る', (tester) async {
      await open(tester, captured: 1, progressFails: true);

      await selectEnd(tester);

      expect(find.text('進捗を読み込めていないため、終了できません'), findsOneWidget);
      expect(find.text('ゲームを終了しますか?'), findsNothing);
      expect(find.byType(MissionPage), findsOneWidget);
      expect(savedMission(), fourSpotMission);
    });

    testWidgets('全部撮ったあとは、これまでどおり「プレイ結果を見る」で結果画面へ移る', (tester) async {
      await open(tester, captured: 4);

      await tester.tap(find.text('プレイ結果を見る'));
      await tester.pumpAndSettle();

      expect(find.byType(ResultPage), findsOneWidget);
      expect(histories.inserted, hasLength(1));
    });
  });
}
