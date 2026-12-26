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
    let share = FlutterMethodChannel(
      name: "com.amenmoa/share", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    share.setMethodCallHandler { call, result in
      guard call.method == "shareLink", let link = call.arguments as? String,
        let url = URL(string: link),
        let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
          .first(where: { $0.activationState == .foregroundActive }),
        var controller = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
      else {
        result(false)
        return
      }
      while let presented = controller.presentedViewController { controller = presented }
      let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
      if let popover = sheet.popoverPresentationController {
        popover.sourceView = controller.view
        let bounds = controller.view.bounds
        popover.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
      }
      controller.present(sheet, animated: true) { result(true) }
    }
    PrayerActivityBridge.register(with: engineBridge.applicationRegistrar.messenger())
  }
}
