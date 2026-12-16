import Flutter
import LocalAuthentication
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
    let channel = FlutterMethodChannel(
      name: "vn.nori.app/launcher",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      if call.method == "authenticateBiometric" {
        let args = call.arguments as? [String: Any]
        let reason = (args?["title"] as? String) ?? "Xác thực Face ID / Touch ID"
        let ctx = LAContext()
        var authError: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) {
          ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, err in
            DispatchQueue.main.async {
              if success {
                result("SUCCESS")
              } else if let laErr = err as? LAError,
                        laErr.code == .userCancel || laErr.code == .systemCancel || laErr.code == .appCancel {
                result("CANCELLED")
              } else {
                result("FAILED")
              }
            }
          }
        } else if let laErr = authError as? LAError, laErr.code == .biometryNotEnrolled {
          result("NOT_ENROLLED")
        } else {
          result("SOFT_CONFIRM")
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
