import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // The other side of `lib/design/base/secret_on_screen.dart`. The copy stays on this device.
    FlutterMethodChannel(name: "homeganizr/secret", binaryMessenger: engineBridge.applicationRegistrar.messenger())
      .setMethodCallHandler { call, answer in
        guard call.method == "copy", let text = call.arguments as? String else { return answer(FlutterMethodNotImplemented) }
        UIPasteboard.general.setItems([["public.utf8-plain-text": text]], options: [.localOnly: true])
        answer(nil)
      }
  }
}
