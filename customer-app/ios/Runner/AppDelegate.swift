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
      if call.method == "dialPhone" {
        let args = call.arguments as? [String: Any]
        let rawPhone = (args?["phone"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let hasPlus = rawPhone.hasPrefix("+")
        let digits = rawPhone.filter { $0.isNumber || $0 == "*" || $0 == "#" }
        let clean = (hasPlus && !digits.isEmpty) ? "+\(digits)" : digits
        guard !clean.isEmpty,
              let url = URL(string: "tel://\(clean)") ?? URL(string: "tel:\(clean)") else {
          result(false)
          return
        }
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { ok in
            result(ok)
          }
        }
      } else if call.method == "openUrl" {
        let args = call.arguments as? [String: Any]
        let rawUrl = (args?["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawUrl.isEmpty, let url = URL(string: rawUrl) else {
          result(false)
          return
        }
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { ok in
            result(ok)
          }
        }
      } else if call.method == "authenticateBiometric" {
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
