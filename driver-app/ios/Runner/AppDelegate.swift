import AVFoundation
import Flutter
import LocalAuthentication
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let speechSynthesizer = AVSpeechSynthesizer()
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
      } else if call.method == "speakTts" {
        let args = call.arguments as? [String: Any]
        let text = (args?["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lang = (args?["lang"] as? String ?? "vi").lowercased()
        let rateScale = args?["rate"] as? Double ?? 1.0
        guard !text.isEmpty else {
          result(false)
          return
        }
        let bcp47 = lang.hasPrefix("ja") ? "ja-JP" : (lang.hasPrefix("en") ? "en-US" : "vi-VN")
        DispatchQueue.main.async {
          try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
          try? AVAudioSession.sharedInstance().setActive(true)
          if self.speechSynthesizer.isSpeaking {
            self.speechSynthesizer.stopSpeaking(at: .immediate)
          }
          let utterance = AVSpeechUtterance(string: text)
          utterance.voice = AVSpeechSynthesisVoice(language: bcp47)
          let scaled = Float(Double(AVSpeechUtteranceDefaultSpeechRate) * rateScale)
          utterance.rate = min(max(scaled, 0.34), 0.62)
          self.speechSynthesizer.speak(utterance)
          result(true)
        }
      } else if call.method == "stopTts" {
        DispatchQueue.main.async {
          if self.speechSynthesizer.isSpeaking {
            self.speechSynthesizer.stopSpeaking(at: .immediate)
          }
          result(true)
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
