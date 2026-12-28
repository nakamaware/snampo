import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/image_coordinate.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/presentation/component/mission_settings_inputs.dart';
import 'package:snampo/features/mission/presentation/page/setup_page.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';

/// 端末の DB を使わないソロのミッション (続きなし)
class _NoMission extends PersistedMission {
  @override
  Future<MissionEntity?> build(MissionSessionKind kind) async => null;
}

/// 端末の DB を使わないソロのミッション (続きあり)
class _SavedMission extends PersistedMission {
  @override
  Future<MissionEntity?> build(MissionSessionKind kind) async => MissionEntity(
    departure: Coordinate(latitude: 35, longitude: 139),
    destination: ImageCoordinate(
      coordinate: Coordinate(latitude: 35, longitude: 139),
      imageBase64: '',
    ),
    overviewPolyline: 'p',
  );
}

/// 続きを読めなかったソロのミッション
class _UnreadableMission extends PersistedMission {
  @override
  Future<MissionEntity?> build(MissionSessionKind kind) =>
      Future.error(StateError('読めない'));
}

const _dialogTitle = '新しく始めますか?';
const _randomMission = '画面 /mission/random/500';
const _destinationMission = '画面 /mission/destination/35.0/139.0';

Future<void> _pumpSetup(
  WidgetTester tester,
  PersistedMission Function() mission,
) async {
  final router = GoRouter(
    initialLocation: '/setup',
    routes: [
      GoRoute(path: '/setup', builder: (_, _) => const SetupPage()),
      for (final path in [
        '/mission/random/:radius',
        '/mission/destination/:lat/:lng',
      ])
        GoRoute(
          path: path,
          builder: (_, state) => Scaffold(body: Text('画面 ${state.uri}')),
        ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [persistedMissionProvider.overrideWith(mission)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// 目的地指定のタブで、地図から目的地を選ぶ
Future<void> _pickDestination(WidgetTester tester) async {
  await tester.tap(find.text('目的地指定'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  tester.widget<DestinationMap>(find.byType(DestinationMap)).onPick!(
    Coordinate(latitude: 35, longitude: 139),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('SetupPage', () {
    testWidgets('続きがなければ、確認せずに始める', (tester) async {
      await _pumpSetup(tester, _NoMission.new);

      await _tap(tester, 'GO');

      expect(find.text(_dialogTitle), findsNothing);
      expect(find.text(_randomMission), findsOneWidget);
    });

    testWidgets('続きがあれば、進捗と写真が消えることを伝える', (tester) async {
      await _pumpSetup(tester, _SavedMission.new);

      await _tap(tester, 'GO');

      expect(find.text(_dialogTitle), findsOneWidget);
      expect(find.text('前回のソロの進捗と写真は消えます。'), findsOneWidget);
      expect(find.text(_randomMission), findsNothing);
    });

    testWidgets('キャンセルすると、ミッションを開かない', (tester) async {
      await _pumpSetup(tester, _SavedMission.new);

      await _tap(tester, 'GO');
      await _tap(tester, 'キャンセル');

      expect(find.text(_dialogTitle), findsNothing);
      expect(find.text('GO'), findsOneWidget);
      expect(find.text(_randomMission), findsNothing);
    });

    testWidgets('新しく始めるを選ぶと、ミッションを開く', (tester) async {
      await _pumpSetup(tester, _SavedMission.new);

      await _tap(tester, 'GO');
      await _tap(tester, '新しく始める');

      expect(find.text(_randomMission), findsOneWidget);
    });

    testWidgets('続きを読めなければ、確認する', (tester) async {
      await _pumpSetup(tester, _UnreadableMission.new);

      await _tap(tester, 'GO');

      expect(find.text(_dialogTitle), findsOneWidget);
    });

    testWidgets('目的地指定でも、続きがあれば確認してから始める', (tester) async {
      await _pumpSetup(tester, _SavedMission.new);
      await _pickDestination(tester);

      await _tap(tester, 'GO');
      expect(find.text(_dialogTitle), findsOneWidget);
      expect(find.text(_destinationMission), findsNothing);

      await _tap(tester, '新しく始める');
      expect(find.text(_destinationMission), findsOneWidget);
    });
  });
}
