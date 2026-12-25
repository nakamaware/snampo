import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/radius.dart';
import 'package:snampo/features/mission/application/interface/location_service.dart';
import 'package:snampo/features/mission/presentation/hook/use_current_position.dart';

/// ミッションの設定の入力部品 (Setup 画面と、協力プレイのロビーで使う)

/// 半径 (ランダムモード) を選ぶスライダー
///
/// [onChanged] が null なら閲覧のみ。
class RadiusSlider extends StatelessWidget {
  /// [RadiusSlider] を作成する
  const RadiusSlider({
    required this.radius,
    this.onChanged,
    this.onChangeEnd,
    this.textStyle,
    super.key,
  });

  /// 選んでいる半径
  final Radius radius;

  /// スライダーを動かしている間に呼ぶ
  final ValueChanged<Radius>? onChanged;

  /// スライダーを離したときに呼ぶ
  final ValueChanged<Radius>? onChangeEnd;

  /// 半径の表示のスタイル
  final TextStyle? textStyle;

  static const _min = 500;
  static const _max = 10000;
  static const _step = 500;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final onChangeEnd = this.onChangeEnd;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${(radius.meters / 1000).toStringAsFixed(1)} km',
          style: textStyle,
        ),
        Slider(
          value: radius.meters.toDouble(),
          min: _min.toDouble(),
          max: _max.toDouble(),
          divisions: (_max - _min) ~/ _step,
          onChanged:
              onChanged == null
                  ? null
                  : (v) => onChanged(Radius(meters: v.toInt())),
          onChangeEnd:
              onChangeEnd == null
                  ? null
                  : (v) => onChangeEnd(Radius(meters: v.toInt())),
        ),
      ],
    );
  }
}

/// 目的地 (目的地指定モード) を地図で選ぶ
///
/// 選んだ目的地にピンを表示する。[onPick] が null なら閲覧のみで、目的地が変わると
/// (協力プレイのホストが選び直したなど) 拡大率を保ったまま中心を移す。
class DestinationMap extends HookConsumerWidget {
  /// [DestinationMap] を作成する
  const DestinationMap({
    required this.destination,
    this.onPick,
    this.insideScrollable = false,
    super.key,
  });

  /// 選んでいる目的地
  final Coordinate? destination;

  /// 地図をタップして目的地を選んだときに呼ぶ
  final ValueChanged<Coordinate>? onPick;

  /// スクロールする画面の中に置くか (true なら地図の操作を優先する)
  final bool insideScrollable;

  /// デフォルト位置 (東京駅)
  static const _defaultPosition = LatLng(35.6812, 139.7671);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentPosition = useCurrentPosition(ref);
    final mapController = useRef<GoogleMapController?>(null);
    final pin = destination;
    final onPick = this.onPick;
    useEffect(() {
      // 選ぶ側は、見ていた場所と拡大率のまま選び直せるよう動かさない
      if (onPick == null && pin != null) {
        unawaited(
          mapController.value?.animateCamera(
            CameraUpdate.newLatLng(LatLng(pin.latitude, pin.longitude)),
          ),
        );
      }
      return null;
    }, [pin]);
    if (pin == null && currentPosition.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final target =
        pin != null
            ? LatLng(pin.latitude, pin.longitude)
            : currentPosition.whenOrNull(
                  data: (c) => LatLng(c.latitude, c.longitude),
                ) ??
                _defaultPosition;
    // 地図は、最初に渡した位置で開く。用意が終わるまでに目的地が変わったかを見分ける
    final opensAt = useRef<LatLng?>(null);
    final initial = opensAt.value ??= target;

    return RepaintBoundary(
      child: GoogleMap(
        initialCameraPosition: CameraPosition(target: initial, zoom: 14),
        onMapCreated: (controller) {
          mapController.value = controller;
          if (onPick == null && target != initial) {
            unawaited(controller.moveCamera(CameraUpdate.newLatLng(target)));
          }
        },
        onTap:
            onPick == null
                ? null
                : (latLng) => onPick(
                  Coordinate(
                    latitude: latLng.latitude,
                    longitude: latLng.longitude,
                  ),
                ),
        markers: {
          if (pin != null)
            Marker(
              markerId: const MarkerId('destination'),
              position: LatLng(pin.latitude, pin.longitude),
            ),
        },
        // 位置情報の許可がないまま有効にすると、エラーになる端末がある。
        // 許可はあるのに一度取れなかっただけなら、地図の側で取り直せるので有効にする
        myLocationEnabled:
            !currentPosition.isLoading &&
            currentPosition.error is! LocationUnavailableException,
        tiltGesturesEnabled: false, // 傾きの変更を禁止
        gestureRecognizers:
            insideScrollable
                ? const {
                  Factory<OneSequenceGestureRecognizer>(
                    EagerGestureRecognizer.new,
                  ),
                }
                : const {},
      ),
    );
  }
}
