import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/presentation/component/spot_departure_snack_bar.dart';
import 'package:snampo/features/mission/presentation/store/spot_proximity_store.dart';
import 'package:snampo/features/settings/presentation/store/departure_alert_setting_store.dart';

/// [mission] が決まったら監視を始めて、撮らずにスポットから離れたら知らせるカスタムフック
///
/// 画面を閉じたら監視を止める。設定がオフなら監視を始めない。
void useSpotDepartureAlert(
  WidgetRef ref, {
  required MissionSessionKind kind,
  required MissionEntity? mission,
}) {
  final context = useContext();
  // 設定を読み込むまでは始めない (オフの人に、通知の許可を求めないため)
  final alertEnabled =
      ref.watch(departureAlertSettingStoreProvider).value ?? false;
  useEffect(() {
    if (mission == null || !alertEnabled) return null;
    final proximityNotifier = ref.read(
      spotProximityStoreProvider(kind).notifier,
    );
    final sub = proximityNotifier.alertEvents.listen((event) {
      if (!context.mounted) return;
      showSpotDepartureSnackBar(context, spotName: event.spotName);
    });
    // provider の変更は、build や dispose が終わってから行う
    Future(() {
      if (context.mounted) proximityNotifier.startMonitoring(mission);
    });
    return () {
      sub.cancel();
      Future(proximityNotifier.stopMonitoring);
    };
  }, [mission, alertEnabled]);
}
