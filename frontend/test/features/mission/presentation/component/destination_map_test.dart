import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/features/mission/application/usecase/get_current_position_use_case.dart';
import 'package:snampo/features/mission/di/mission_provider.dart';
import 'package:snampo/features/mission/presentation/component/mission_settings_inputs.dart';

import '../../../../helper/fake_google_maps_platform.dart';

class _CurrentPosition implements GetCurrentPositionUseCase {
  @override
  Future<Coordinate> call() async => Coordinate(latitude: 35, longitude: 139);
}

void main() {
  group('DestinationMap', () {
    late FakeGoogleMapsPlatform maps;
    late ValueNotifier<Coordinate?> destination;

    Future<void> pumpMap(
      WidgetTester tester, {
      required bool canPick,
      Coordinate? initial,
    }) async {
      maps = FakeGoogleMapsPlatform.install();
      destination = ValueNotifier(initial);
      addTearDown(destination.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            getCurrentPositionUseCaseProvider.overrideWithValue(
              _CurrentPosition(),
            ),
          ],
          child: MaterialApp(
            home: ValueListenableBuilder(
              valueListenable: destination,
              builder:
                  (_, value, _) => DestinationMap(
                    destination: value,
                    onPick: canPick ? (c) => destination.value = c : null,
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    GoogleMap mapOf(WidgetTester tester) =>
        tester.widget<GoogleMap>(find.byType(GoogleMap));

    testWidgets('目的地を選んでも、見ていた場所と拡大率のままピンだけが移る', (tester) async {
      await pumpMap(tester, canPick: true);

      mapOf(tester).onTap!(const LatLng(35.1, 139.1));
      await tester.pumpAndSettle();
      mapOf(tester).onTap!(const LatLng(35.2, 139.2));
      await tester.pumpAndSettle();

      expect(mapOf(tester).markers.single.position, const LatLng(35.2, 139.2));
      expect(maps.createdMapIds, hasLength(1));
      expect(maps.cameraUpdates, isEmpty);
    });

    testWidgets('閲覧のみなら、目的地が変わると拡大率を保ったまま中心を移す', (tester) async {
      await pumpMap(
        tester,
        canPick: false,
        initial: Coordinate(latitude: 35.1, longitude: 139.1),
      );
      expect(
        mapOf(tester).initialCameraPosition.target,
        const LatLng(35.1, 139.1),
      );

      destination.value = Coordinate(latitude: 35.2, longitude: 139.2);
      await tester.pumpAndSettle();

      expect(maps.createdMapIds, hasLength(1));
      expect(
        maps.cameraUpdates.single.toJson(),
        CameraUpdate.newLatLng(const LatLng(35.2, 139.2)).toJson(),
      );
    });
  });
}
