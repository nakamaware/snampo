import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/application/usecase/evaluate_spot_proximity_use_case.dart';
import 'package:snampo/features/mission/di/mission_provider.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';
import 'package:snampo/features/mission/domain/entity/spot_proximity_state.dart';
import 'package:snampo/features/mission/presentation/store/mission_progress_store.dart';

part 'spot_proximity_store.g.dart';

/// 撮らずにスポットから離れたことのお知らせ
class SpotDepartureAlertEvent {
  /// [SpotDepartureAlertEvent] を作成する
  const SpotDepartureAlertEvent({
    required this.spotIndex,
    required this.spotName,
  });

  /// 対象のスポットの番号 (0 始まり)
  final int spotIndex;

  /// 対象のスポットの表示名 (例: Spot 1、目的地)
  final String spotName;
}

/// 撮らずにスポットから離れたことを見つけて、この端末に通知するストア
///
/// スポットは番号の順に回る想定で、未クリア・未通知のうち番号が一番小さいスポットだけを監視する。
/// 見るのはこの端末の位置だけで、協力プレイでも位置は共有しない。そのため、通知は離れた本人にだけ届く。
/// 他の人のクリアも進捗に入るので、クリア済みとして扱う。
@Riverpod(keepAlive: true)
class SpotProximityStoreNotifier extends _$SpotProximityStoreNotifier {
  StreamSubscription<Coordinate>? _positionSubscription;
  Timer? _departureTimer;
  MissionEntity? _mission;

  /// 通知したスポット (同じスポットは 1 回しか通知しない)
  final _notifiedIndexes = <int>{};

  /// 通知を表示したままのスポット (クリアするか、監視を止めたら消す)
  final _shownIndexes = <int>{};

  final _alertEventController =
      StreamController<SpotDepartureAlertEvent>.broadcast();

  /// お知らせのストリーム (アプリの中の表示用)
  Stream<SpotDepartureAlertEvent> get alertEvents =>
      _alertEventController.stream;

  @override
  SpotProximityState? build(MissionSessionKind kind) {
    ref
      ..onDispose(() {
        _stopTracking();
        _alertEventController.close();
      })
      ..listen(missionProgressStoreProvider(kind), (_, next) {
        _syncTarget(next.value);
      });
    return null;
  }

  /// [mission] のスポットの監視を始める
  void startMonitoring(MissionEntity mission) {
    stopMonitoring();
    _mission = mission;
    // 離れてから許可を求めても間に合わないので、始めるときに求める
    _runNotificationOperation(ref.read(notificationServiceProvider).initialize);
    _syncTarget(ref.read(missionProgressStoreProvider(kind)).value);
    _positionSubscription = ref
        .read(locationServiceProvider)
        .getPositionStream()
        .listen(_onPositionUpdate, onError: (Object _) => _stopTracking());
  }

  /// 監視を止めて、表示中の通知を消す
  void stopMonitoring() {
    _stopTracking();
    _shownIndexes.toList().forEach(_cancelNotification);
    _notifiedIndexes.clear();
    _mission = null;
    state = null;
  }

  /// [progress] に合わせて、監視するスポットを選び直す
  ///
  /// 発見の共有に失敗すると未クリアに戻るので、全スポットをクリアしたあとも選び直せるようにする。
  void _syncTarget(MissionProgressEntity? progress) {
    final mission = _mission;
    if (mission == null) return;
    _shownIndexes
        .where((index) => _isCleared(progress, index))
        .toList()
        .forEach(_cancelNotification);
    final target = _targetIndex(mission, progress);
    if (target == state?.spotIndex) return;
    _cancelTimer();
    state = target == null ? null : SpotProximityState(spotIndex: target);
  }

  /// 監視するスポットの番号 (進捗を読み込んでいないか、残っていなければ null)
  int? _targetIndex(MissionEntity mission, MissionProgressEntity? progress) {
    if (progress == null) return null;
    for (var i = 0; i < mission.spots.length; i++) {
      if (!_isCleared(progress, i) && !_notifiedIndexes.contains(i)) return i;
    }
    return null;
  }

  bool _isCleared(MissionProgressEntity? progress, int index) =>
      progress != null &&
      index < progress.checkpoints.length &&
      progress.checkpoints[index] != null;

  void _onPositionUpdate(Coordinate position) {
    final mission = _mission;
    final current = state;
    if (mission == null || current == null) return;

    final spot = mission.spots[current.spotIndex].coordinate;
    final useCase = ref.read(evaluateSpotProximityUseCaseProvider);
    final result = useCase.call(
      currentDistance: Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        spot.latitude,
        spot.longitude,
      ),
      currentState: current,
    );
    state = result.state;

    switch (result.action) {
      case ProximityAction.startTimer:
        _cancelTimer();
        _departureTimer = Timer(
          useCase.departureDuration,
          () => _notify(mission, current.spotIndex),
        );
      case ProximityAction.cancelTimer:
        _cancelTimer();
      case ProximityAction.none:
        break;
    }
  }

  /// [index] 番目のスポットから離れたことを知らせて、次のスポットの監視へ進む
  void _notify(MissionEntity mission, int index) {
    final name = mission.spots[index].name;
    final label =
        index == mission.spots.length - 1 ? '目的地' : 'Spot ${index + 1}';
    final spotName = name == null || name.isEmpty ? label : '$label ($name)';

    _notifiedIndexes.add(index);
    _shownIndexes.add(index);
    _alertEventController.add(
      SpotDepartureAlertEvent(spotIndex: index, spotName: spotName),
    );
    _runNotificationOperation(
      () => ref
          .read(notificationServiceProvider)
          .showDepartureAlert(
            id: _notificationId(index),
            title: '写真の撮り忘れはありませんか？',
            body: '$spotName から離れています。撮影を忘れていないか確認してください。',
          ),
    );
    _syncTarget(ref.read(missionProgressStoreProvider(kind)).value);
  }

  void _cancelNotification(int index) {
    _shownIndexes.remove(index);
    _runNotificationOperation(
      () =>
          ref.read(notificationServiceProvider).cancel(_notificationId(index)),
    );
  }

  /// 通知の ID (ソロと協力プレイで重ならないようにする)
  int _notificationId(int index) => kind.index * 1000 + index;

  /// 通知の操作をする (失敗しても監視は続ける)
  void _runNotificationOperation(Future<void> Function() operation) {
    unawaited(operation().catchError((Object _) {}));
  }

  void _stopTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _cancelTimer();
  }

  void _cancelTimer() {
    _departureTimer?.cancel();
    _departureTimer = null;
  }
}
