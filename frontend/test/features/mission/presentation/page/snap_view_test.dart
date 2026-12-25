import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/photo_judge_rank.dart';
import 'package:snampo/features/mission/application/usecase/get_current_heading_use_case.dart';
import 'package:snampo/features/mission/application/usecase/get_current_position_use_case.dart';
import 'package:snampo/features/mission/di/mission_provider.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/presentation/page/camera_page.dart';
import 'package:snampo/features/mission/presentation/page/mission_page.dart';
import 'package:snampo/features/mission/presentation/page/spot_result_page.dart';
import 'package:snampo/features/mission/presentation/store/mission_progress_store.dart';
import 'package:snampo/features/mission/presentation/store/mission_store.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';

import '../../../coop/domain/entity/coop_fixtures.dart';
import '../../../coop/presentation/coop_store_fakes.dart';

class _FakePosition implements GetCurrentPositionUseCase {
  @override
  Future<Coordinate> call() async => Coordinate(latitude: 35, longitude: 139);
}

class _FakeHeading implements GetCurrentHeadingUseCase {
  @override
  Future<double?> call() async => null;
}

/// 端末に保存せずに、撮影を進捗に反映する
class _Progress extends ProgressOf {
  _Progress({Set<int> captured = const {}})
    : super(
        MissionProgressEntity(
          startedAt: createdAt,
          checkpoints: [
            for (var i = 0; i < 4; i++)
              captured.contains(i)
                  ? const CheckpointProgress(
                    userPhotoPath: 'a.jpg',
                    judgeRank: PhotoJudgeRank.good,
                  )
                  : null,
          ],
        ),
      );

  @override
  Future<CheckpointProgress?> completeCheckpoint({
    required int index,
    required String tempPhotoPath,
    required Coordinate? guessPosition,
    required double? capturedHeading,
    required PhotoJudgeRank judgeRank,
    required double distanceErrorMeters,
    required double? headingErrorDegrees,
    required double zoomLevel,
  }) async {
    final next = state.requireValue!.withCapture(
      index,
      CheckpointProgress(userPhotoPath: tempPhotoPath, judgeRank: judgeRank),
    );
    state = AsyncValue.data(next);
    return next.checkpoints[index];
  }
}

void main() {
  group('SnapView の撮影', () {
    late List<bool> missionIsCurrent;

    Future<void> openMission(
      WidgetTester tester, {
      Set<int> captured = const {},
    }) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      missionIsCurrent = [];
      final router = GoRouter(
        initialLocation: '/mission',
        routes: [
          GoRoute(
            path: '/mission',
            builder:
                (_, _) => Scaffold(
                  body: Stack(
                    children: [
                      Builder(
                        builder: (context) {
                          missionIsCurrent.add(
                            ModalRoute.of(context)!.isCurrent,
                          );
                          return const SizedBox.shrink();
                        },
                      ),
                      const SnapView(params: MissionStoreParams.resume()),
                    ],
                  ),
                ),
          ),
          GoRoute(
            path: '/camera',
            builder: (context, state) {
              final args = state.extra! as CameraPageArgs;
              return Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () async {
                        if (await args.onPhotoAccepted(XFile('a.jpg'), 1)) {
                          args.onCompleted();
                        }
                      },
                      child: const Text('この写真で採点'),
                    ),
                    TextButton(
                      onPressed: () => context.pop(),
                      child: const Text('撮らずに戻る'),
                    ),
                  ],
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
                  child: Text('結果 ${args.spotIndex}'),
                ),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            persistedMissionProvider.overrideWith(FourSpotMission.new),
            missionProgressStoreProvider.overrideWith(
              () => _Progress(captured: captured),
            ),
            getCurrentPositionUseCaseProvider.overrideWithValue(
              _FakePosition(),
            ),
            getCurrentHeadingUseCaseProvider.overrideWithValue(_FakeHeading()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ミッション'));
      await tester.pumpAndSettle();
    }

    Future<void> openCamera(WidgetTester tester) async {
      await tester.tap(find.text('撮影する').hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.text('この写真で採点'), findsOneWidget);
    }

    testWidgets('採点のあと、Mission 画面を見せずにスポットの結果画面へ移る', (tester) async {
      await openMission(tester);
      await openCamera(tester);
      missionIsCurrent.clear();

      await tester.tap(find.text('この写真で採点'));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('ミッション'), findsNothing);
      }
      await tester.pumpAndSettle();

      expect(find.text('結果 0'), findsOneWidget);
      expect(find.text('この写真で採点'), findsNothing);
      expect(missionIsCurrent, isNot(contains(true)));
    });

    testWidgets('結果画面を閉じると Mission 画面に戻り、次のスポットを撮影できる', (tester) async {
      await openMission(tester);
      await openCamera(tester);
      await tester.tap(find.text('この写真で採点'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('結果 0'));
      await tester.pumpAndSettle();

      expect(find.text('ミッション'), findsOneWidget);

      await tester.drag(
        find.byType(PageView).hitTestable(),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      await openCamera(tester);
    });

    /// [spot] 番目のスポットを開き、撮影して結果画面を閉じる
    Future<void> capture(WidgetTester tester, int spot) async {
      await tester.tap(find.bySemanticsLabel('Spot ${spot + 1} 未発見'));
      await tester.pumpAndSettle();
      await openCamera(tester);
      await tester.tap(find.text('この写真で採点'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('結果 $spot'));
      await tester.pumpAndSettle();
    }

    bool isSelected(WidgetTester tester, String label) =>
        tester
            .getSemantics(find.bySemanticsLabel(label))
            .flagsCollection
            .isSelected ==
        Tristate.isTrue;

    testWidgets('結果画面を閉じると、番号順で次の未クリアのスポットを表示する', (tester) async {
      await openMission(tester, captured: {1});

      await capture(tester, 0);

      expect(isSelected(tester, 'Spot 3 未発見'), isTrue);
    });

    testWidgets('後ろに未クリアがなければ、最初の未クリアのスポットを表示する', (tester) async {
      await openMission(tester, captured: {0});

      await capture(tester, 3);

      expect(isSelected(tester, 'Spot 2 未発見'), isTrue);
    });

    testWidgets('全部クリアしたら、撮ったスポットを表示したままにする', (tester) async {
      await openMission(tester, captured: {0, 1, 3});

      await capture(tester, 2);

      expect(isSelected(tester, 'Spot 3 クリア'), isTrue);
      expect(find.text('プレイ結果を見る'), findsOneWidget);
    });

    testWidgets('撮らずにカメラ画面を閉じたら、同じスポットを表示したままにする', (tester) async {
      await openMission(tester);
      await openCamera(tester);
      await tester.tap(find.text('撮らずに戻る'));
      await tester.pumpAndSettle();

      expect(isSelected(tester, 'Spot 1 未発見'), isTrue);
    });

    testWidgets('撮らずにカメラ画面を閉じても、もう一度撮影できる', (tester) async {
      await openMission(tester);
      await openCamera(tester);
      await tester.tap(find.text('撮らずに戻る'));
      await tester.pumpAndSettle();

      expect(find.text('結果 0'), findsNothing);

      await openCamera(tester);
    });
  });
}
