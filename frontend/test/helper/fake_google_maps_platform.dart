// google_maps_flutter が内部で使うパッケージ。地図の操作を記録する偽物のためだけに読む
// ignore_for_file: depend_on_referenced_packages
// ignore_for_file: prefer_constructors_over_static_methods

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';

/// 地図を描かずに、地図への操作を記録する
class FakeGoogleMapsPlatform extends GoogleMapsFlutterPlatform {
  /// このテストの間だけ、地図をこの偽物に差し替える
  static FakeGoogleMapsPlatform install() {
    final original = GoogleMapsFlutterPlatform.instance;
    final fake = FakeGoogleMapsPlatform();
    GoogleMapsFlutterPlatform.instance = fake;
    addTearDown(() => GoogleMapsFlutterPlatform.instance = original);
    return fake;
  }

  /// 作った地図の番号 (作り直すと増える)
  final createdMapIds = <int>[];

  /// カメラを動かした内容 (アニメーションの有無によらない)
  final cameraUpdates = <CameraUpdate>[];

  /// 最後に作った地図の、今の設定
  MapConfiguration configuration = const MapConfiguration();

  /// 最後に作った地図の、最初に描く図形
  MapObjects initialObjects = const MapObjects();

  /// 開いた InfoWindow のマーカー
  final openedInfoWindows = <MarkerId>[];

  @override
  Widget buildViewWithConfiguration(
    int creationId,
    PlatformViewCreatedCallback onPlatformViewCreated, {
    required MapWidgetConfiguration widgetConfiguration,
    MapConfiguration mapConfiguration = const MapConfiguration(),
    MapObjects mapObjects = const MapObjects(),
  }) {
    if (!createdMapIds.contains(creationId)) {
      configuration = mapConfiguration;
      initialObjects = mapObjects;
    }
    return _FakeMapView(
      onCreated: () {
        createdMapIds.add(creationId);
        onPlatformViewCreated(creationId);
      },
    );
  }

  @override
  Future<void> init(int mapId) async {}

  @override
  void dispose({required int mapId}) {}

  @override
  Future<void> animateCamera(
    CameraUpdate cameraUpdate, {
    required int mapId,
  }) async => cameraUpdates.add(cameraUpdate);

  @override
  Future<void> moveCamera(
    CameraUpdate cameraUpdate, {
    required int mapId,
  }) async => cameraUpdates.add(cameraUpdate);

  @override
  Future<void> showMarkerInfoWindow(
    MarkerId markerId, {
    required int mapId,
  }) async => openedInfoWindows.add(markerId);

  @override
  Future<void> updateMapConfiguration(
    MapConfiguration configuration, {
    required int mapId,
  }) async => this.configuration = this.configuration.applyDiff(configuration);

  @override
  Future<void> updateMarkers(
    MarkerUpdates markerUpdates, {
    required int mapId,
  }) async {}

  @override
  Future<void> updatePolygons(
    PolygonUpdates polygonUpdates, {
    required int mapId,
  }) async {}

  @override
  Future<void> updatePolylines(
    PolylineUpdates polylineUpdates, {
    required int mapId,
  }) async {}

  @override
  Future<void> updateCircles(
    CircleUpdates circleUpdates, {
    required int mapId,
  }) async {}

  @override
  Future<void> updateHeatmaps(
    HeatmapUpdates heatmapUpdates, {
    required int mapId,
  }) async {}

  @override
  Future<void> updateTileOverlays({
    required Set<TileOverlay> newTileOverlays,
    required int mapId,
  }) async {}

  @override
  Future<void> updateClusterManagers(
    ClusterManagerUpdates clusterManagerUpdates, {
    required int mapId,
  }) async {}

  @override
  Future<void> updateGroundOverlays(
    GroundOverlayUpdates groundOverlayUpdates, {
    required int mapId,
  }) async {}

  @override
  Stream<MarkerTapEvent> onMarkerTap({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<InfoWindowTapEvent> onInfoWindowTap({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<MarkerDragStartEvent> onMarkerDragStart({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<MarkerDragEvent> onMarkerDrag({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<MarkerDragEndEvent> onMarkerDragEnd({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<PolylineTapEvent> onPolylineTap({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<PolygonTapEvent> onPolygonTap({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<CircleTapEvent> onCircleTap({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<GroundOverlayTapEvent> onGroundOverlayTap({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<MapTapEvent> onTap({required int mapId}) => const Stream.empty();

  @override
  Stream<MapLongPressEvent> onLongPress({required int mapId}) =>
      const Stream.empty();

  @override
  Stream<ClusterTapEvent> onClusterTap({required int mapId}) =>
      const Stream.empty();
}

class _FakeMapView extends StatefulWidget {
  const _FakeMapView({required this.onCreated});

  final VoidCallback onCreated;

  @override
  State<_FakeMapView> createState() => _FakeMapViewState();
}

class _FakeMapViewState extends State<_FakeMapView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onCreated());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
