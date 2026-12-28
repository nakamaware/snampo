import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/features/mission/domain/entity/mission_entity.dart';
import 'package:snampo/features/mission/presentation/component/spot_departure_snack_bar.dart';
import 'package:snampo/features/mission/presentation/store/spot_proximity_store.dart';

/// [mission] が決まったら監視を始めて、撮らずにスポットから離れたら知らせるカスタムフック
///
/// 画面を閉じたら監視を止める。
void useSpotDepartureAlert(
  WidgetRef ref, {
  required MissionSessionKind kind,
  required MissionEntity? mission,
}) {
  final context = useContext();
  useEffect(() {
    if (mission == null) return null;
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
  }, [mission]);
}
