import UIKit
import Flutter
import GoogleMaps

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let googleMapApiKey = Self.googleMapApiKey() {
      GMSServices.provideAPIKey(googleMapApiKey)
    } else {
      NSLog("GoogleMapsApiKey が設定されていないため、地図を表示できません。.env の GOOGLE_MAP_API_KEY を確認してください (docs/setup.md)")
      // 開発中はすぐに気付けるように止め、リリース版は地図以外を使えるように続ける
      assertionFailure("GoogleMapsApiKey is not set in Info.plist")
      // キーを渡さずに地図を開くと、地図の SDK が例外を投げてアプリが落ちるので、仮の値を入れる
      GMSServices.provideAPIKey("GOOGLE_MAP_API_KEY_IS_NOT_SET")
    }

    GeneratedPluginRegistrant.register(with: self)

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Info.plist の API キー。ビルド設定で値を渡し忘れると、空文字か `$(...)` のままになる
  private static func googleMapApiKey() -> String? {
    guard let value = Bundle.main.infoDictionary?["GoogleMapsApiKey"] as? String else {
      return nil
    }
    let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return key.isEmpty || key.hasPrefix("$(") ? nil : key
  }
}
