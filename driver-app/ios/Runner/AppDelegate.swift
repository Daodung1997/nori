import AudioToolbox
import AVFoundation
import CoreLocation
import Flutter
import LocalAuthentication
import PhotosUI
import Speech
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate,
                         FlutterImplicitEngineDelegate,
                         CLLocationManagerDelegate,
                         UIDocumentPickerDelegate,
                         PHPickerViewControllerDelegate,
                         UIImagePickerControllerDelegate,
                         UINavigationControllerDelegate,
                         AVSpeechSynthesizerDelegate {
  private let speechSynthesizer = AVSpeechSynthesizer()
  private var cloudTtsPlayer: AVPlayer?
  private var cloudTtsEndObserver: NSObjectProtocol?
  private var locationManager: CLLocationManager?
  private var pendingLocationResults: [FlutterResult] = []
  private var locationTimeoutWork: DispatchWorkItem?
  private var pendingChatFileResult: FlutterResult?
  private var pendingChatMultiMode: Bool = false
  private var pendingReportOcrMode: Bool = false
  private var speechAudioEngine: AVAudioEngine?
  private var speechRecRequest: SFSpeechAudioBufferRecognitionRequest?
  private var speechRecTask: SFSpeechRecognitionTask?
  private var pendingVoiceResult: FlutterResult?
  private var voiceSilenceTimer: DispatchWorkItem?
  private var latestIosTranscript: String = ""

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    speechSynthesizer.delegate = self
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

  // MARK: - Audio Session & TTS Delegate (Releases CarPlay / Bluetooth Ducking Cleanly)

  private func deactivateSpokenAudioDucking() {
    DispatchQueue.main.async {
      if !self.speechSynthesizer.isSpeaking && self.cloudTtsPlayer == nil {
        try? AVAudioSession.sharedInstance().setActive(
          false,
          options: [.notifyOthersOnDeactivation]
        )
      }
    }
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didFinish utterance: AVSpeechUtterance
  ) {
    deactivateSpokenAudioDucking()
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didCancel utterance: AVSpeechUtterance
  ) {
    deactivateSpokenAudioDucking()
  }

  private func stopCloudTtsPlayer() {
    if let obs = cloudTtsEndObserver {
      NotificationCenter.default.removeObserver(obs)
      cloudTtsEndObserver = nil
    }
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
    guard let url = comps?.url else {
      deactivateSpokenAudioDucking()
      return
    }
    let item = AVPlayerItem(url: url)
    let player = AVPlayer(playerItem: item)
    player.automaticallyWaitsToMinimizeStalling = true
    cloudTtsPlayer = player
    cloudTtsEndObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] _ in
      self?.stopCloudTtsPlayer()
      self?.deactivateSpokenAudioDucking()
    }
    let safeRate = Float(min(max(rateScale, 0.7), 1.45))
    player.playImmediately(atRate: safeRate)
  }

  // MARK: - Top-Most UIScene ViewController Resolver

  private func topMostViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    let window = activeScene?.windows.first { $0.isKeyWindow } ?? activeScene?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController, !presented.isBeingDismissed {
      top = presented
    }
    return top
  }

  // MARK: - Native iOS Phone Dialer (`tel:` + `telprompt:` fallback)

  private func dialPhoneOnIos(_ rawPhone: String, result: @escaping FlutterResult) {
    let trimmed = rawPhone.trimmingCharacters(in: .whitespacesAndNewlines)
    let withoutPrefix: String
    if trimmed.lowercased().hasPrefix("tel:") {
      withoutPrefix = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
    } else {
      withoutPrefix = trimmed
    }
    let hasPlus = withoutPrefix.hasPrefix("+")
    let digits = withoutPrefix.filter { $0.isNumber || $0 == "*" || $0 == "#" }
    let clean = (hasPlus && !digits.isEmpty) ? "+\(digits)" : digits
    guard digits.count >= 3 else {
      result(false)
      return
    }

    let candidates = ["tel:\(clean)", "telprompt:\(clean)"]
    DispatchQueue.main.async {
      func tryCandidate(_ index: Int) {
        guard index < candidates.count else {
          result(false)
          return
        }
        guard let url = URL(string: candidates[index]),
              UIApplication.shared.canOpenURL(url) else {
          tryCandidate(index + 1)
          return
        }
        UIApplication.shared.open(url, options: [:]) { ok in
          if ok {
            result(true)
          } else {
            tryCandidate(index + 1)
          }
        }
      }
      tryCandidate(0)
    }
  }

  // MARK: - Smart iOS Native Maps Navigation (Google Maps App -> Apple Maps App -> Universal HTTPS)

  private func parseSafeIosUrl(_ rawUrl: String) -> URL? {
    let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let direct = URL(string: trimmed) {
      return direct
    }
    if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
      return URL(string: encoded)
    }
    return nil
  }

  private func buildNativeIosMapCandidates(from url: URL) -> [URL] {
    guard let host = url.host?.lowercased(),
          host.contains("google.com") || host.contains("maps.google.") else {
      return [url]
    }
    let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
    let items = comps?.queryItems ?? []
    func qVal(_ names: [String]) -> String? {
      for name in names {
        if let v = items.first(where: { $0.name.lowercased() == name })?.value?
          .trimmingCharacters(in: .whitespacesAndNewlines),
           !v.isEmpty {
          return v
        }
      }
      return nil
    }

    let origin = qVal(["origin", "saddr"])
    let destination = qVal(["destination", "daddr"])
    let waypoints = qVal(["waypoints"])
    let searchQuery = qVal(["q", "query"])

    let hasGoogleMapsApp: Bool = {
      guard let probe = URL(string: "comgooglemaps://") else { return false }
      return UIApplication.shared.canOpenURL(probe)
    }()

    var candidates: [URL] = []

    if let dest = destination {
      var chainedDaddr = dest
      if let wpRaw = waypoints, !wpRaw.isEmpty {
        let wpParts = wpRaw
          .split(separator: "|")
          .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty }
        if !wpParts.isEmpty {
          chainedDaddr = (wpParts + [dest]).joined(separator: "+to:")
        }
      }
      if hasGoogleMapsApp {
        var gm = URLComponents()
        gm.scheme = "comgooglemaps"
        gm.host = ""
        var qItems: [URLQueryItem] = []
        if let orig = origin {
          qItems.append(URLQueryItem(name: "saddr", value: orig))
        }
        qItems.append(URLQueryItem(name: "daddr", value: chainedDaddr))
        qItems.append(URLQueryItem(name: "directionsmode", value: "driving"))
        gm.queryItems = qItems
        if let gmUrl = gm.url {
          candidates.append(gmUrl)
        }
      } else {
        var am = URLComponents()
        am.scheme = "maps"
        am.host = ""
        var qItems: [URLQueryItem] = []
        if let orig = origin {
          qItems.append(URLQueryItem(name: "saddr", value: orig))
        }
        qItems.append(URLQueryItem(name: "daddr", value: dest))
        qItems.append(URLQueryItem(name: "dirflg", value: "d"))
        am.queryItems = qItems
        if let amUrl = am.url {
          candidates.append(amUrl)
        }
      }
    } else if let q = searchQuery {
      if hasGoogleMapsApp {
        var gm = URLComponents()
        gm.scheme = "comgooglemaps"
        gm.host = ""
        gm.queryItems = [
          URLQueryItem(name: "q", value: q),
          URLQueryItem(name: "zoom", value: "16"),
        ]
        if let gmUrl = gm.url {
          candidates.append(gmUrl)
        }
      } else {
        var am = URLComponents()
        am.scheme = "maps"
        am.host = ""
        am.queryItems = [URLQueryItem(name: "q", value: q)]
        if let amUrl = am.url {
          candidates.append(amUrl)
        }
      }
    }

    candidates.append(url)
    return candidates
  }

  private func openExternalOrMapUrlOnIos(_ rawUrl: String, result: @escaping FlutterResult) {
    let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.lowercased().hasPrefix("tel:") {
      dialPhoneOnIos(trimmed, result: result)
      return
    }
    guard let parsed = parseSafeIosUrl(trimmed) else {
      result(false)
      return
    }
    DispatchQueue.main.async {
      let candidates = self.buildNativeIosMapCandidates(from: parsed)
      func tryNext(_ idx: Int) {
        guard idx < candidates.count else {
          result(false)
          return
        }
        UIApplication.shared.open(candidates[idx], options: [:]) { ok in
          if ok {
            result(true)
          } else {
            tryNext(idx + 1)
          }
        }
      }
      tryNext(0)
    }
  }

  // MARK: - CoreLocation GPS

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

  // MARK: - Chat Attachments: Photos Gallery (HEIC->JPEG) + Camera + Files (Word/Excel/PDF)

  private func finishPendingChatPick(_ items: [[String: String]]) {
    DispatchQueue.main.async {
      guard let cb = self.pendingChatFileResult else { return }
      let isMulti = self.pendingChatMultiMode
      self.pendingChatFileResult = nil
      self.pendingChatMultiMode = false
      self.pendingReportOcrMode = false
      if isMulti {
        cb(items)
      } else {
        cb(items.first)
      }
    }
  }

  private func mimeTypeForExtension(_ ext: String) -> String {
    switch ext.lowercased() {
    case "jpg", "jpeg": return "image/jpeg"
    case "png": return "image/png"
    case "webp": return "image/webp"
    case "gif": return "image/gif"
    case "heic": return "image/heic"
    case "heif": return "image/heif"
    case "pdf": return "application/pdf"
    case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    case "xls": return "application/vnd.ms-excel"
    case "csv": return "text/csv"
    case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    case "doc": return "application/msword"
    default:
      if let ut = UTType(filenameExtension: ext), let pref = ut.preferredMIMEType {
        return pref
      }
      return "application/octet-stream"
    }
  }

  private func normalizedJpegData(from image: UIImage, maxDimension: CGFloat = 0) -> Data? {
    var targetSize = image.size
    if maxDimension > 0 && (targetSize.width > maxDimension || targetSize.height > maxDimension) {
      if targetSize.width >= targetSize.height {
        let ratio = maxDimension / max(targetSize.width, 1)
        targetSize = CGSize(width: maxDimension, height: max(1, round(targetSize.height * ratio)))
      } else {
        let ratio = maxDimension / max(targetSize.height, 1)
        targetSize = CGSize(width: max(1, round(targetSize.width * ratio)), height: maxDimension)
      }
      UIGraphicsBeginImageContextWithOptions(targetSize, false, 1.0)
      image.draw(in: CGRect(origin: .zero, size: targetSize))
      let scaled = UIGraphicsGetImageFromCurrentImageContext()
      UIGraphicsEndImageContext()
      return (scaled ?? image).jpegData(compressionQuality: 0.90)
    }
    if image.imageOrientation == .up {
      return image.jpegData(compressionQuality: 0.90)
    }
    UIGraphicsBeginImageContextWithOptions(image.size, false, image.scale)
    image.draw(in: CGRect(origin: .zero, size: image.size))
    let normalized = UIGraphicsGetImageFromCurrentImageContext()
    UIGraphicsEndImageContext()
    return (normalized ?? image).jpegData(compressionQuality: 0.90)
  }

  private func extractAppleVisionOcrText(from jpegData: Data) -> String {
    guard let cgImg = UIImage(data: jpegData)?.cgImage else { return "" }
    var bestLines: [String] = []
    for orient: CGImagePropertyOrientation in [.up, .right, .left] {
      var found: [String] = []
      let req = VNRecognizeTextRequest { request, _ in
        guard let obs = request.results as? [VNRecognizedTextObservation] else { return }
        for o in obs {
          if let top = o.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines),
             !top.isEmpty {
            found.append(top)
          }
        }
      }
      req.recognitionLevel = .accurate
      req.usesLanguageCorrection = true
      if #available(iOS 16.0, *) {
        req.recognitionLanguages = ["vi-VN", "en-US"]
      } else {
        req.recognitionLanguages = ["en-US"]
      }
      let handler = VNImageRequestHandler(cgImage: cgImg, orientation: orient, options: [:])
      try? handler.perform([req])
      if found.count > bestLines.count {
        bestLines = found
      }
    }
    return bestLines.joined(separator: "\n")
  }

  private func presentIosReportImagePicker(preferCamera: Bool, result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      if let prev = self.pendingChatFileResult {
        prev(self.pendingChatMultiMode ? [] : nil)
      }
      self.pendingChatFileResult = result
      self.pendingChatMultiMode = false
      self.pendingReportOcrMode = true

      guard let top = self.topMostViewController() else {
        self.finishPendingChatPick([])
        return
      }
      if preferCamera && UIImagePickerController.isSourceTypeAvailable(.camera) {
        let cam = UIImagePickerController()
        cam.sourceType = .camera
        cam.delegate = self
        top.present(cam, animated: true)
      } else {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        top.present(picker, animated: true)
      }
    }
  }

  private func presentIosChatAttachmentSheet(isMulti: Bool, result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      if let prev = self.pendingChatFileResult {
        prev(self.pendingChatMultiMode ? [] : nil)
      }
      self.pendingChatFileResult = result
      self.pendingChatMultiMode = isMulti

      guard let presenter = self.topMostViewController() else {
        self.finishPendingChatPick([])
        return
      }

      let sheet = UIAlertController(
        title: "Đính kèm vào cuộc trò chuyện",
        message: nil,
        preferredStyle: .actionSheet
      )

      sheet.addAction(UIAlertAction(title: "🖼️ Thư viện Ảnh iPhone (Photos)", style: .default) { [weak self] _ in
        guard let self = self, let top = self.topMostViewController() else {
          self?.finishPendingChatPick([])
          return
        }
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = isMulti ? 10 : 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        top.present(picker, animated: true)
      })

      if UIImagePickerController.isSourceTypeAvailable(.camera) {
        sheet.addAction(UIAlertAction(title: "📷 Chụp ảnh trực tiếp", style: .default) { [weak self] _ in
          guard let self = self, let top = self.topMostViewController() else {
            self?.finishPendingChatPick([])
            return
          }
          let cam = UIImagePickerController()
          cam.sourceType = .camera
          cam.delegate = self
          top.present(cam, animated: true)
        })
      }

      sheet.addAction(UIAlertAction(title: "📁 Tệp tài liệu (Excel, Word, PDF, Ảnh)", style: .default) { [weak self] _ in
        guard let self = self, let top = self.topMostViewController() else {
          self?.finishPendingChatPick([])
          return
        }
        var allowed: [UTType] = [.image, .pdf, .spreadsheet, .commaSeparatedText]
        for ext in ["docx", "doc", "xlsx", "xls", "csv", "heic", "heif"] {
          if let ut = UTType(filenameExtension: ext), !allowed.contains(ut) {
            allowed.append(ut)
          }
        }
        let docPicker = UIDocumentPickerViewController(
          forOpeningContentTypes: allowed,
          asCopy: true
        )
        docPicker.delegate = self
        docPicker.allowsMultipleSelection = isMulti
        top.present(docPicker, animated: true)
      })

      sheet.addAction(UIAlertAction(title: "Hủy", style: .cancel) { [weak self] _ in
        self?.finishPendingChatPick([])
      })

      if let pop = sheet.popoverPresentationController {
        pop.sourceView = presenter.view
        pop.sourceRect = CGRect(
          x: presenter.view.bounds.midX,
          y: presenter.view.bounds.midY,
          width: 1,
          height: 1
        )
        pop.permittedArrowDirections = []
      }

      presenter.present(sheet, animated: true)
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard !results.isEmpty else {
      finishPendingChatPick([])
      return
    }
    let slice = Array(results.prefix(10))
    let group = DispatchGroup()
    let lock = NSLock()
    var indexedItems: [(Int, [String: String])] = []

    for (idx, item) in slice.enumerated() {
      group.enter()
      let baseName = item.itemProvider.suggestedName?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let safeStem = (baseName?.isEmpty == false) ? baseName! : "iphone_photo_\(idx + 1)"

      if item.itemProvider.canLoadObject(ofClass: UIImage.self) {
        let isReportMode = self.pendingReportOcrMode
        item.itemProvider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
          defer { group.leave() }
          guard let self = self,
                let img = obj as? UIImage,
                let jpgData = self.normalizedJpegData(from: img, maxDimension: isReportMode ? 2200 : 0) else {
            return
          }
          var payload: [String: String] = [
            "fileName": "\(safeStem).jpg",
            "contentType": "image/jpeg",
            "dataBase64": jpgData.base64EncodedString(),
          ]
          if isReportMode {
            payload["nativeOcrText"] = self.extractAppleVisionOcrText(from: jpgData)
          }
          lock.lock()
          indexedItems.append((idx, payload))
          lock.unlock()
        }
      } else {
        item.itemProvider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, _ in
          defer { group.leave() }
          guard let self = self, let raw = data, !raw.isEmpty else { return }
          if let img = UIImage(data: raw), let jpgData = self.normalizedJpegData(from: img) {
            let payload: [String: String] = [
              "fileName": "\(safeStem).jpg",
              "contentType": "image/jpeg",
              "dataBase64": jpgData.base64EncodedString(),
            ]
            lock.lock()
            indexedItems.append((idx, payload))
            lock.unlock()
          }
        }
      }
    }

    group.notify(queue: .main) { [weak self] in
      let ordered = indexedItems.sorted { $0.0 < $1.0 }.map { $0.1 }
      self?.finishPendingChatPick(ordered)
    }
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    picker.dismiss(animated: true)
    let isReportMode = self.pendingReportOcrMode
    guard let img = (info[.editedImage] ?? info[.originalImage]) as? UIImage,
          let jpgData = normalizedJpegData(from: img, maxDimension: isReportMode ? 2200 : 0) else {
      finishPendingChatPick([])
      return
    }
    let ts = Int(Date().timeIntervalSince1970)
    if isReportMode {
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let ocrTxt = self?.extractAppleVisionOcrText(from: jpgData) ?? ""
        self?.finishPendingChatPick([[
          "fileName": "report_camera_\(ts).jpg",
          "contentType": "image/jpeg",
          "dataBase64": jpgData.base64EncodedString(),
          "nativeOcrText": ocrTxt,
        ]])
      }
    } else {
      finishPendingChatPick([[
        "fileName": "camera_\(ts).jpg",
        "contentType": "image/jpeg",
        "dataBase64": jpgData.base64EncodedString(),
      ]])
    }
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    finishPendingChatPick([])
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard !urls.isEmpty else {
      finishPendingChatPick([])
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
        if (ext == "heic" || ext == "heif"),
           let img = UIImage(data: data),
           let jpgData = normalizedJpegData(from: img) {
          let stem = url.deletingPathExtension().lastPathComponent
          items.append([
            "fileName": "\(stem.isEmpty ? "iphone_heic" : stem).jpg",
            "contentType": "image/jpeg",
            "dataBase64": jpgData.base64EncodedString(),
          ])
        } else {
          items.append([
            "fileName": url.lastPathComponent,
            "contentType": mimeTypeForExtension(ext),
            "dataBase64": data.base64EncodedString(),
          ])
        }
      }
    }
    finishPendingChatPick(items)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishPendingChatPick([])
  }

  // MARK: - Flutter MethodChannel Bridge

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
      switch call.method {
      case "dialPhone":
        let args = call.arguments as? [String: Any]
        let rawPhone = (args?["phone"] as? String) ?? ""
        self.dialPhoneOnIos(rawPhone, result: result)

      case "openUrl":
        let args = call.arguments as? [String: Any]
        let rawUrl = (args?["url"] as? String) ?? ""
        self.openExternalOrMapUrlOnIos(rawUrl, result: result)

      case "playAlertSound":
        let args = call.arguments as? [String: Any]
        let isChat = args?["isChat"] as? Bool ?? false
        DispatchQueue.main.async {
          let soundId: SystemSoundID = isChat ? 1007 : 1315
          AudioServicesPlaySystemSound(soundId)
          AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
          result(true)
        }

      case "showLocalNotification":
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
        content.title = title.isEmpty ? "NORI Partner" : title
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

      case "getCurrentLocation":
        self.requestDeviceLocation(result: result)

      case "speakTts":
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

      case "stopTts":
        DispatchQueue.main.async {
          self.stopCloudTtsPlayer()
          if self.speechSynthesizer.isSpeaking {
            self.speechSynthesizer.stopSpeaking(at: .immediate)
          }
          self.deactivateSpokenAudioDucking()
          result(true)
        }

      case "authenticateBiometric":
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

      case "pickChatFile", "pickChatFiles":
        let isMulti = (call.method == "pickChatFiles")
        self.presentIosChatAttachmentSheet(isMulti: isMulti, result: result)

      case "pickReportImage":
        let args = call.arguments as? [String: Any]
        let preferCamera = (args?["preferCamera"] as? Bool) ?? false
        self.presentIosReportImagePicker(preferCamera: preferCamera, result: result)

      case "startVoiceRecognition":
        let args = call.arguments as? [String: Any]
        let lang = ((args?["lang"] as? String) ?? "vi").lowercased()
        let bcp47 = lang.hasPrefix("ja") ? "ja-JP" : (lang.hasPrefix("en") ? "en-US" : "vi-VN")
        self.startIosVoiceRecognition(localeId: bcp47, result: result)

      case "stopVoiceRecognition":
        self.finishIosVoiceRecognition(overrideValue: nil)
        result(true)

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func finishIosVoiceRecognition(overrideValue: String?) {
    voiceSilenceTimer?.cancel()
    voiceSilenceTimer = nil
    if let engine = speechAudioEngine, engine.isRunning {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    speechRecRequest?.endAudio()
    speechRecTask?.cancel()
    speechRecRequest = nil
    speechRecTask = nil
    speechAudioEngine = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    if let cb = pendingVoiceResult {
      pendingVoiceResult = nil
      let finalVal = overrideValue ?? (latestIosTranscript.isEmpty ? nil : latestIosTranscript)
      latestIosTranscript = ""
      DispatchQueue.main.async {
        cb(finalVal)
      }
    }
  }

  private func startIosVoiceRecognition(localeId: String, result: @escaping FlutterResult) {
    finishIosVoiceRecognition(overrideValue: nil)
    SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
      guard let self = self else { return }
      guard authStatus == .authorized else {
        DispatchQueue.main.async { result("__DENIED__") }
        return
      }
      AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
        guard let self = self else { return }
        guard granted else {
          DispatchQueue.main.async { result("__DENIED__") }
          return
        }
        DispatchQueue.main.async {
          guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId)),
                recognizer.isAvailable else {
            result("__UNSUPPORTED__")
            return
          }
          self.pendingVoiceResult = result
          self.latestIosTranscript = ""
          do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let engine = AVAudioEngine()
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            self.speechAudioEngine = engine
            self.speechRecRequest = req

            let inputNode = engine.inputNode
            let fmt = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buffer, _ in
              req.append(buffer)
            }
            engine.prepare()
            try engine.start()

            let maxTimeout = DispatchWorkItem { [weak self] in
              self?.finishIosVoiceRecognition(overrideValue: nil)
            }
            self.voiceSilenceTimer = maxTimeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 18.0, execute: maxTimeout)

            self.speechRecTask = recognizer.recognitionTask(with: req) { [weak self] res, err in
              guard let self = self else { return }
              if let res = res {
                let txt = res.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                if !txt.isEmpty {
                  self.latestIosTranscript = txt
                }
                if res.isFinal {
                  self.finishIosVoiceRecognition(overrideValue: nil)
                  return
                }
                self.voiceSilenceTimer?.cancel()
                let pauseWork = DispatchWorkItem { [weak self] in
                  self?.finishIosVoiceRecognition(overrideValue: nil)
                }
                self.voiceSilenceTimer = pauseWork
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.8, execute: pauseWork)
              }
              if err != nil {
                self.finishIosVoiceRecognition(overrideValue: nil)
              }
            }
          } catch {
            self.finishIosVoiceRecognition(overrideValue: "__UNSUPPORTED__")
          }
        }
      }
    }
  }
}
