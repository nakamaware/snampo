import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

/// 端末の保存先 (SQLite) の代わりに、保存した行をメモリに持つデータベース
///
/// `JsonSqFliteStorage` が使う操作だけに対応する。
class FakeSettingsDatabase {
  static const _channel = MethodChannel('com.tekartik.sqflite');

  /// 保存した行 (キー → 列の名前と値)
  final rows = <String, Map<String, Object?>>{};

  /// データベースを開けないか
  bool failsToOpen = false;

  /// [key] に保存した JSON (なければ null)
  Object? jsonOf(String key) => rows[key]?['json'];

  /// このデータベースを使う (テストが終わったら元に戻す)
  void install() {
    databaseFactoryOrNull = databaseFactorySqflitePlugin;
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
          ..setMockMethodCallHandler(_channel, _handle);
    addTearDown(() {
      messenger.setMockMethodCallHandler(_channel, null);
      databaseFactoryOrNull = null;
    });
  }

  Future<Object?> _handle(MethodCall call) async {
    final arguments = call.arguments as Map<Object?, Object?>?;
    final sql = arguments?['sql'] as String? ?? '';
    final values = arguments?['arguments'] as List<Object?>? ?? const [];
    switch (call.method) {
      case 'getDatabasesPath':
        return '';
      case 'openDatabase':
        if (failsToOpen) throw PlatformException(code: 'open_failed');
        return 1;
      case 'query' when sql.startsWith('PRAGMA user_version'):
        return [
          {'user_version': 1},
        ];
      case 'query':
        final row = rows[values.single];
        return [if (row != null) row];
      case 'insert':
        // 値は key, json, expireAt の順。null の expireAt は入らない
        final key = values[0]! as String;
        rows[key] = {
          'key': key,
          'json': values[1],
          'expireAt': values.elementAtOrNull(2),
        };
        return 1;
      default:
        return null;
    }
  }
}
