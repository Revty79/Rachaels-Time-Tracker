import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let storage = FlutterMethodChannel(
        name: "rachaels_timeclock/storage",
        binaryMessenger: controller.binaryMessenger
      )
      storage.setMethodCallHandler { call, result in
        guard call.method == "excludeFromBackup", let folder = call.arguments as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        do {
          var url = URL(fileURLWithPath: folder, isDirectory: true)
          try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try url.setResourceValues(values)
          result(nil)
        } catch {
          result(FlutterError(code: "storage", message: "Private storage could not be prepared.", details: nil))
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
