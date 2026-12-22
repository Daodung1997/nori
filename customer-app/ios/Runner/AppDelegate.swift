import AudioToolbox
import AVFoundation
import CoreLocation
import Flutter
import LocalAuthentication
import UIKit
import UniformTypeIdentifiers
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, CLLocationManagerDelegate, UIDocumentPickerDelegate {
  private let speechSynthesizer = AVSpeechSynthesizer()
  private var cloudTtsPlayer: AVPlayer?
  private var locationManager: CLLocationManager?
  private var pendingLocationResults: [FlutterResult] = []
  private var locationTimeoutWork: DispatchWorkItem?
  private var pendingChatFileResult: FlutterResult?
  private var pendingChatMultiMode: Bool = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .badge])
    } else {
      completionHandler([.alert, .badge])
    }
  }

  private func stopCloudTtsPlayer() {
    cloudTtsPlayer?.pause()
    cloudTtsPlayer = nil
  }

  private func playCloudFallbackTts(text: String, lang: String, rateScale: Double) {
    stopCloudTtsPlayer()
    var comps = URLComponents(string: "https://nori-web-admin.vercel.app/api/tts")
    comps?.queryItems = [
      URLQueryItem(name: "lang", value: lang),
      URLQueryItem(name: "rate", value: String(format: "%.2f", rateScale)),
      URLQueryItem(name: "text", value: text),
    ]
    guard let url = comps?.url else { return }
    let player = AVPlayer(url: url)
    cloudTtsPlayer = player
    player.play()
    if rateScale != 1.0 {
      player.rate = Float(min(max(rateScale, 0.7), 1.45))
    }
  }

  private func resolvePendingLocations(_ payload: [String: Double]?) {
    locationTimeoutWork?.cancel()
    locationTimeoutWork = nil
    let callbacks = pendingLocationResults
    pendingLocationResults.removeAll()
    for cb in callbacks {
      cb(payload)
    }
  }

  private func requestDeviceLocation(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      guard CLLocationManager.locationServicesEnabled() else {
        result(nil)
        return
      }
      if self.locationManager == nil {
        let mgr = CLLocationManager()
        mgr.delegate = self
        mgr.desiredAccuracy = kCLLocationAccuracyBest
        self.locationManager = mgr
      }
      guard let mgr = self.locationManager else {
        result(nil)
        return
      }
      let status = mgr.authorizationStatus
      if status == .denied || status == .restricted {
        result(nil)
        return
      }
      if (status == .authorizedWhenInUse || status == .authorizedAlways),
         let cached = mgr.location,
         abs(cached.timestamp.timeIntervalSinceNow) < 15.0 {
        result([
          "lat": cached.coordinate.latitude,
          "lng": cached.coordinate.longitude,
        ])
        return
      }
      self.pendingLocationResults.append(result)
      if self.locationTimeoutWork == nil {
        let timeout = DispatchWorkItem { [weak self] in
          self?.resolvePendingLocations(nil)
        }
        self.locationTimeoutWork = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: timeout)
      }
      if status == .notDetermined {
        mgr.requestWhenInUseAuthorization()
      } else {
        mgr.requestLocation()
      }
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard !pendingLocationResults.isEmpty else { return }
    let status = manager.authorizationStatus
    if status == .authorizedWhenInUse || status == .authorizedAlways {
      manager.requestLocation()
    } else if status == .denied || status == .restricted {
      resolvePendingLocations(nil)
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    if let loc = locations.last {
      resolvePendingLocations([
        "lat": loc.coordinate.latitude,
        "lng": loc.coordinate.longitude,
      ])
    } else {
      resolvePendingLocations(nil)
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    resolvePendingLocations(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let cb = pendingChatFileResult
    let isMulti = pendingChatMultiMode
    pendingChatFileResult = nil
    pendingChatMultiMode = false
    guard let cb = cb, !urls.isEmpty else {
      cb?(isMulti ? [] : nil)
      return
    }
    var items: [[String: String]] = []
    for url in urls.prefix(10) {
      let accessed = url.startAccessingSecurityScopedResource()
      defer {
        if accessed { url.stopAccessingSecurityScopedResource() }
      }
      if let data = try? Data(contentsOf: url), !data.isEmpty {
        let ext = url.pathExtension.lowercased()
        let mime = (ext == "heic") ? "image/heic" : ((ext == "heif") ? "image/heif" : "application/octet-stream")
        items.append([
          "fileName": url.lastPathComponent,
          "contentType": mime,
          "dataBase64": data.base64EncodedString(),
        ])
      }
    }
    if isMulti {
      cb(items)
    } else {
      cb(items.first)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let cb = pendingChatFileResult
    let isMulti = pendingChatMultiMode
    pendingChatFileResult = nil
    pendingChatMultiMode = false
    cb?(isMulti ? [] : nil)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "vn.nori.app/launcher",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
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
      } else if call.method == "playAlertSound" {
        let args = call.arguments as? [String: Any]
        let isChat = args?["isChat"] as? Bool ?? false
        DispatchQueue.main.async {
          let soundId: SystemSoundID = isChat ? 1007 : 1315
          AudioServicesPlaySystemSound(soundId)
          AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
          result(true)
        }
      } else if call.method == "showLocalNotification" {
        let args = call.arguments as? [String: Any]
        let id = (args?["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (args?["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let body = (args?["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let withSound = args?["sound"] as? Bool ?? true
        guard !title.isEmpty || !body.isEmpty else {
          result(false)
          return
        }
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "NORI Booking" : title
        content.body = body
        if withSound {
          content.sound = .default
        }
        let reqId = (id?.isEmpty == false) ? id! : "nori_notif_\(Int(Date().timeIntervalSince1970 * 1000))"
        let request = UNNotificationRequest(identifier: reqId, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { err in
          DispatchQueue.main.async {
            result(err == nil)
          }
        }
      } else if call.method == "getCurrentLocation" {
        self.requestDeviceLocation(result: result)
      } else if call.method == "speakTts" {
        let args = call.arguments as? [String: Any]
        let text = (args?["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lang = (args?["lang"] as? String ?? "vi").lowercased()
        let rateScale = args?["rate"] as? Double ?? 1.0
        guard !text.isEmpty else {
          result(false)
          return
        }
        let normPrefix = lang.hasPrefix("ja") ? "ja" : (lang.hasPrefix("en") ? "en" : "vi")
        let bcp47 = normPrefix == "ja" ? "ja-JP" : (normPrefix == "en" ? "en-US" : "vi-VN")
        DispatchQueue.main.async {
          try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
          try? AVAudioSession.sharedInstance().setActive(true)
          self.stopCloudTtsPlayer()
          if self.speechSynthesizer.isSpeaking {
            self.speechSynthesizer.stopSpeaking(at: .immediate)
          }
          if let voice = AVSpeechSynthesisVoice(language: bcp47),
             voice.language.lowercased().hasPrefix(normPrefix) {
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            let scaled = Float(Double(AVSpeechUtteranceDefaultSpeechRate) * rateScale)
            utterance.rate = min(max(scaled, 0.34), 0.62)
            self.speechSynthesizer.speak(utterance)
          } else {
            self.playCloudFallbackTts(text: text, lang: normPrefix, rateScale: rateScale)
          }
          result(true)
        }
      } else if call.method == "stopTts" {
        DispatchQueue.main.async {
          self.stopCloudTtsPlayer()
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
      } else if call.method == "pickChatFile" || call.method == "pickChatFiles" {
        let isMulti = (call.method == "pickChatFiles")
        DispatchQueue.main.async {
          self.pendingChatFileResult?(nil)
          self.pendingChatFileResult = result
          self.pendingChatMultiMode = isMulti
          if #available(iOS 14.0, *) {
            let picker = UIDocumentPickerViewController(
              forOpeningContentTypes: [.image, .pdf, .spreadsheet, .data],
              asCopy: true
            )
            picker.delegate = self
            picker.allowsMultipleSelection = isMulti
            UIApplication.shared.connectedScenes
              .compactMap { $0 as? UIWindowScene }
              .flatMap { $0.windows }
              .first { $0.isKeyWindow }?
              .rootViewController?
              .present(picker, animated: true)
          } else {
            self.pendingChatFileResult = nil
            self.pendingChatMultiMode = false
            result(isMulti ? [] : nil)
          }
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
