// google_maps_flutter が内部で使うパッケージ。地図の用意を遅らせるためだけに読む
// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    show GoogleMapsFlutterPlatform;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/features/mission/application/interface/location_service.dart';
import 'package:snampo/features/mission/application/usecase/get_current_position_use_case.dart';
import 'package:snampo/features/mission/di/mission_provider.dart';
import 'package:snampo/features/mission/presentation/component/mission_settings_inputs.dart';

import '../../../../helper/fake_google_maps_platform.dart';

class _CurrentPosition implements GetCurrentPositionUseCase {
  _CurrentPosition({this.error});

  final Exception? error;

  @override
  Future<Coordinate> call() async {
    if (error case final error?) throw error;
    return Coordinate(latitude: 35, longitude: 139);
  }
}

/// [ready] が完了するまで、地図の用意が終わらない
class _SlowGoogleMapsPlatform extends FakeGoogleMapsPlatform {
  final ready = Completer<void>();

  @override
  Future<void> init(int mapId) => ready.future;
}

void main() {
  group('DestinationMap', () {
    late FakeGoogleMapsPlatform maps;
    late ValueNotifier<Coordinate?> destination;

    Future<void> pumpMap(
      WidgetTester tester, {
      required bool canPick,
      Coordinate? initial,
      Exception? positionError,
      FakeGoogleMapsPlatform? platform,
    }) async {
      maps = FakeGoogleMapsPlatform.install();
      if (platform != null) {
        GoogleMapsFlutterPlatform.instance = maps = platform;
      }
      destination = ValueNotifier(initial);
      addTearDown(destination.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            getCurrentPositionUseCaseProvider.overrideWithValue(
              _CurrentPosition(error: positionError),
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

    testWidgets('閲覧のみなら、地図の用意が終わる前に変わった目的地にも、中心を移す', (tester) async {
      final slow = _SlowGoogleMapsPlatform();
      await pumpMap(
        tester,
        canPick: false,
        initial: Coordinate(latitude: 35.1, longitude: 139.1),
        platform: slow,
      );

      destination.value = Coordinate(latitude: 35.2, longitude: 139.2);
      await tester.pumpAndSettle();
      expect(slow.cameraUpdates, isEmpty);

      slow.ready.complete();
      await tester.pumpAndSettle();

      expect(
        slow.cameraUpdates.single.toJson(),
        CameraUpdate.newLatLng(const LatLng(35.2, 139.2)).toJson(),
      );
    });

    testWidgets('位置情報を使えれば、地図に現在地を出す', (tester) async {
      await pumpMap(tester, canPick: true);

      expect(maps.configuration.myLocationEnabled, isTrue);
    });

    testWidgets('許可はあるのに現在地を一度取れなかっただけなら、地図に現在地を出す', (tester) async {
      await pumpMap(
        tester,
        canPick: true,
        positionError: TimeoutException('一時的に取れない'),
      );

      expect(maps.configuration.myLocationEnabled, isTrue);
    });

    testWidgets('位置情報を使えなければ、地図に現在地を出さず、目的地は選べる', (tester) async {
      await pumpMap(
        tester,
        canPick: true,
        positionError: const LocationUnavailableException(),
      );

      expect(maps.configuration.myLocationEnabled, isFalse);

      mapOf(tester).onTap!(const LatLng(35.1, 139.1));
      await tester.pumpAndSettle();
      expect(mapOf(tester).markers.single.position, const LatLng(35.1, 139.1));
    });
  });
}
