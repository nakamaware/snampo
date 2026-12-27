import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:snampo/core/domain/coordinate.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/application/interface/location_service.dart';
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

  /// 対象のスポットの表示名 (例: Spot 1)
  final String spotName;
}

/// 撮らずにスポットから離れたことを見つけて、この端末に通知するストア
///
/// スポットは番号の順に回る想定で、未クリアのうち番号が一番小さいスポットだけを監視する。
/// 通知したあとも、クリアするまで次のスポットへは進まない。通知を受けて戻る人に、次のスポットから
/// 離れたと通知しないため。
/// 見るのはこの端末の位置だけで、協力プレイでも位置は共有しない。そのため、通知は離れた本人にだけ届く。
/// 他の人のクリアも進捗に入るので、クリア済みとして扱う。
@Riverpod(keepAlive: true)
class SpotProximityStoreNotifier extends _$SpotProximityStoreNotifier {
  static const _recoveryInterval = Duration(seconds: 10);

  StreamSubscription<Coordinate>? _positionSubscription;
  Timer? _departureTimer;

  /// 位置情報が使えるようになったかを確かめるタイマー (使えない間だけ動く)
  Timer? _recoveryTimer;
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
    // 通知を出したままアプリが終了すると残るので、前回の分を消す
    for (var i = 0; i < mission.spots.length; i++) {
      _cancelNotification(i);
    }
    _syncTarget(ref.read(missionProgressStoreProvider(kind)).value);
    _startTracking();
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

  /// 監視するスポットの番号 (進捗を読み込んでいないか、残っていないか、通知済みなら null)
  int? _targetIndex(MissionEntity mission, MissionProgressEntity? progress) {
    if (progress == null) return null;
    for (var i = 0; i < mission.spots.length; i++) {
      if (_isCleared(progress, i)) continue;
      return _notifiedIndexes.contains(i) ? null : i;
    }
    return null;
  }

  bool _isCleared(MissionProgressEntity? progress, int index) =>
      progress?.checkpoints.elementAtOrNull(index)?.hasResult ?? false;

  void _onPositionUpdate(Coordinate position) {
    final mission = _mission;
    final current = state;
    if (mission == null || current == null) return;

    final spot = mission.spots[current.spotIndex].coordinate;
    final useCase = ref.read(evaluateSpotProximityUseCaseProvider);
    final next = useCase.call(
      currentDistance: Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        spot.latitude,
        spot.longitude,
      ),
      currentState: current,
    );
    state = next;

    if (next.status != SpotProximityStatus.departing) {
      _cancelTimer();
      return;
    }
    _departureTimer ??= Timer(
      useCase.departureDuration,
      () => _notify(current.spotIndex),
    );
  }

  /// [index] 番目のスポットから離れたことを知らせる
  void _notify(int index) {
    // 場所の名前は答えになるので、発見するまで見せない (スポットの一覧と同じ)
    final spotName = 'Spot ${index + 1}';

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

  void _startTracking() {
    _positionSubscription = ref
        .read(locationServiceProvider)
        .getPositionStream()
        .listen(_onPositionUpdate, onError: _onPositionError);
  }

  /// 位置情報が使えなくなったら監視を止めて、使えるようになるのを待つ
  ///
  /// 使えるのに [LocationUnavailableException] になったら待たない。Android で「位置情報の精度」の
  /// 確認を断った場合で、監視を始め直すたびに同じ確認が出てしまうため。
  Future<void> _onPositionError(Object error) async {
    _stopTracking();
    final current = state;
    if (current?.status == SpotProximityStatus.departing) {
      // 再開して最初の位置で、まだ離れていれば通知までの時間を計り直し、戻っていれば取り消す。
      // 止まっている間に動いたかもしれないので、前の距離は平均に入れない
      state = current!.copyWith(recentDistances: const []);
    }
    if (error is LocationUnavailableException && await _isLocationAvailable()) {
      return;
    }
    if (!ref.mounted) return;
    // 確かめている間に、監視を止めたか始め直した
    if (_mission == null ||
        _positionSubscription != null ||
        _recoveryTimer != null) {
      return;
    }
    _waitForRecovery();
  }

  Future<bool> _isLocationAvailable() => ref
      .read(locationServiceProvider)
      .isAvailable()
      .catchError((Object _) => false);

  void _waitForRecovery() {
    late final Timer timer;
    timer = Timer(_recoveryInterval, () async {
      final isAvailable = await _isLocationAvailable();
      // 確かめている間に、監視を止めたか始め直した
      if (!identical(_recoveryTimer, timer)) return;
      _recoveryTimer = null;
      isAvailable ? _startTracking() : _waitForRecovery();
    });
    _recoveryTimer = timer;
  }

  void _stopTracking() {
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _cancelTimer();
  }

  void _cancelTimer() {
    _departureTimer?.cancel();
    _departureTimer = null;
  }
}
