import Flutter
import UIKit
import UserNotifications
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // The plugin of the notifications hears of a tap through the app.
    UNUserNotificationCenter.current().delegate = self
    // The refresh of the notifications (lib/core/reminders/reminders_other.dart). iOS wants to know it before the start
    // is over. It runs in an engine of its own, which needs the plugins too.
    WorkmanagerPlugin.setPluginRegistrantCallback { GeneratedPluginRegistrant.register(with: $0) }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "com.usehomeganizr.app.reminders", earliestBeginInSeconds: NSNumber(value: 4 * 60 * 60))
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // The other side of `lib/design/base/secret_on_screen.dart`. The copy stays on this device.
    FlutterMethodChannel(name: "homeganizr/secret", binaryMessenger: engineBridge.applicationRegistrar.messenger())
      .setMethodCallHandler { call, answer in
        guard let text = call.arguments as? String else { return answer(FlutterMethodNotImplemented) }
        switch call.method {
        case "copy":
          UIPasteboard.general.setItems([["public.utf8-plain-text": text]], options: [.localOnly: true])
          answer(nil)
        case "open":
          // False when no app takes such an address. To try needs no entry in Info.plist: only to ask does.
          guard let address = URL(string: text), address.scheme == "otpauth" else { return answer(false) }
          UIApplication.shared.open(address) { opened in answer(opened) }
        default:
          answer(FlutterMethodNotImplemented)
        }
      }
  }
}
