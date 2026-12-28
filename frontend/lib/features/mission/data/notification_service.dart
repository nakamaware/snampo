import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:snampo/features/mission/application/interface/notification_service.dart';

/// [FlutterLocalNotificationsPlugin] を使用したローカル通知の実装
class LocalNotificationService implements INotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();

  /// 初期化の結果 (許可の確認中に呼ばれても、初期化を重ねない)
  Future<void>? _initialization;

  @override
  Future<void> initialize() =>
      _initialization ??= _initialize().onError<Object>((error, stackTrace) {
        // 次に呼ばれたときにやり直せるようにする
        _initialization = null;
        Error.throwWithStackTrace(error, stackTrace);
      });

  Future<void> _initialize() async {
    // 小さいアイコンは不透明な部分だけが描かれるので、背景が透明な通知用の画像を使う
    const androidSettings = AndroidInitializationSettings('ic_notification');
    const darwinSettings = DarwinInitializationSettings();
    const linuxSettings = LinuxInitializationSettings(
      defaultActionName: 'Open notification',
    );
    const windowsSettings = WindowsInitializationSettings(
      appName: 'snampo',
      appUserModelId: 'com.example.snampo',
      guid: '9a924b1d-91b5-419b-a0ea-7a1b4d081bb2',
    );
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
      linux: linuxSettings,
      windows: windowsSettings,
    );

    await _plugin.initialize(settings: settings);
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  @override
  Future<void> showDepartureAlert({
    required int id,
    required String title,
    required String body,
  }) async {
    await initialize();

    const androidDetails = AndroidNotificationDetails(
      'spot_departure_channel',
      'スポット見逃し通知',
      channelDescription: 'スポットから撮影せずに離れた際のアラート通知',
      importance: Importance.high,
      priority: Priority.high,
    );
    const iosDetails = DarwinNotificationDetails();
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await initialize();
    await _plugin.cancel(id: id);
  }
}
