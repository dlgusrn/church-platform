import AVKit
import AVFoundation
import MediaPlayer
import Flutter
import Security
import UIKit
import WebKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var pendingPush: FlutterResult?

  private func requestPush(_ prompt: Bool, result: @escaping FlutterResult) {
    guard pendingPush == nil else {
      result(FlutterError(code: "busy", message: nil, details: nil))
      return
    }
    pendingPush = result
    let center = UNUserNotificationCenter.current()
    let finish: (Bool) -> Void = { allowed in
      DispatchQueue.main.async {
        if allowed {
          UIApplication.shared.registerForRemoteNotifications()
        } else {
          self.finishPush(nil)
        }
      }
    }
    if prompt {
      center.requestAuthorization(options: [.alert, .sound, .badge]) { allowed, _ in finish(allowed) }
    } else {
      center.getNotificationSettings { finish($0.authorizationStatus == .authorized) }
    }
  }

  private func finishPush(_ token: String?) {
    let callback = pendingPush
    pendingPush = nil
    callback?(token)
  }

  override func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: token)
    finishPush(token.map { String(format: "%02x", $0) }.joined())
  }

  override func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
    finishPush(nil)
  }

  override func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
      withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    if #available(iOS 14.0, *) { completionHandler([.banner, .sound]) }
    else { completionHandler([.alert, .sound]) }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "SecureTokenStorage"
    ) else {
      NSLog("SecureTokenStorage registrar is unavailable")
      return
    }
    let playback = ChurchPlayback(registrar)
    playback.channel.setMethodCallHandler { call, result in
      playback.handle(call, result)
    }
    let printer = ExpensePrinter()
    FlutterMethodChannel(name: "church_app/expense_print", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        guard call.method == "print", let html = call.arguments as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        printer.start(html, result)
      }
    FlutterMethodChannel(name: "church_app/push", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        guard call.method == "token" else { result(FlutterMethodNotImplemented); return }
        let args = call.arguments as? [String: Any]
        self.requestPush(args?["prompt"] as? Bool ?? false, result: result)
      }
    let channel = FlutterMethodChannel(
      name: "church_app/secure_storage",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      SecureTokenStorage.handle(call: call, result: result)
    }
  }
}

private enum SecureTokenStorage {
  private static let service = Bundle.main.bundleIdentifier ?? "kr.churchapp.church-app"

  static func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    switch call.method {
    case "read":
      guard let key = arguments?["key"] as? String else {
        result(FlutterError(code: "invalid_arguments", message: "Missing key", details: nil))
        return
      }
      result(read(key: key))
    case "write":
      guard
        let key = arguments?["key"] as? String,
        let value = arguments?["value"] as? String
      else {
        result(FlutterError(code: "invalid_arguments", message: "Missing key/value", details: nil))
        return
      }
      do {
        try write(key: key, value: value)
        result(nil)
      } catch {
        result(FlutterError(code: "keychain_write", message: error.localizedDescription, details: nil))
      }
    case "deleteAll":
      let status = SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
      if status == errSecSuccess || status == errSecItemNotFound {
        result(nil)
      } else {
        result(FlutterError(code: "keychain_delete", message: "Keychain status: \(status)", details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func read(key: String) -> String? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: key,
      kSecReturnData: true,
      kSecMatchLimit: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private static func write(key: String, value: String) throws {
    let base: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: key,
    ]
    let data = Data(value.utf8)
    let updateStatus = SecItemUpdate(base as CFDictionary, [kSecValueData: data] as CFDictionary)
    if updateStatus == errSecSuccess { return }
    guard updateStatus == errSecItemNotFound else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(updateStatus))
    }
    var create = base
    create[kSecValueData] = data
    create[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let createStatus = SecItemAdd(create as CFDictionary, nil)
    guard createStatus == errSecSuccess else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(createStatus))
    }
  }
}

private final class ExpensePages: UIPrintPageRenderer {
  override var paperRect: CGRect { CGRect(x: 0, y: 0, width: 595, height: 842) }
  override var printableRect: CGRect { paperRect.insetBy(dx: 36, dy: 36) }
}

private final class ExpensePrinter: NSObject, WKNavigationDelegate {
  private var page: WKWebView?
  private var callback: FlutterResult?

  func start(_ html: String, _ result: @escaping FlutterResult) {
    guard callback == nil else {
      result(FlutterError(code: "busy", message: nil, details: nil))
      return
    }
    callback = result
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = false
    let view = WKWebView(frame: ExpensePages().printableRect, configuration: config)
    page = view
    view.navigationDelegate = self
    view.loadHTMLString(html, baseURL: nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self, weak view] in
      if let view = view, self?.page === view { self?.finish(false) }
    }
  }

  private func finish(_ success: Bool) {
    page?.navigationDelegate = nil
    page = nil
    let result = callback
    callback = nil
    if success { result?(nil) }
    else { result?(FlutterError(code: "pdf", message: nil, details: nil)) }
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    finish(false)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard var presenter = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
      .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else {
      finish(false)
      return
    }
    while let next = presenter.presentedViewController { presenter = next }
    let pages = ExpensePages()
    pages.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)
    guard pages.numberOfPages > 0 else { finish(false); return }
    let pdf = UIGraphicsPDFRenderer(bounds: pages.paperRect).pdfData { context in
      pages.prepare(forDrawingPages: NSRange(location: 0, length: pages.numberOfPages))
      for index in 0..<pages.numberOfPages {
        context.beginPage()
        pages.drawPage(at: index, in: pages.paperRect)
      }
    }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("expense-\(UUID().uuidString).pdf")
    do { try pdf.write(to: file, options: [.atomic, .completeFileProtection]) }
    catch { finish(false); return }
    let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    share.popoverPresentationController?.sourceView = presenter.view
    share.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX, y: 50, width: 1, height: 1)
    share.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: file) }
    presenter.present(share, animated: true)
    finish(true)
  }
}

private final class ChurchPlayback: NSObject, AVPlayerViewControllerDelegate {
  private var playingBeforeDismissal: Bool?

  func playerViewController(_ playerViewController: AVPlayerViewController,
    willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
    guard screen === playerViewController else { return }
    playingBeforeDismissal = current.map { $0.rate > 0 }
    coordinator.animate(alongsideTransition: nil) { [weak self] transition in
      guard let self, self.screen === playerViewController else { return }
      if transition.isCancelled { self.playingBeforeDismissal = nil }
      else { self.finishFullscreen() }
    }
  }

  private func finishFullscreen() {
    report(true)
    detachScreen()
  }

  private weak var current: AVPlayer?
  private var screen: AVPlayerViewController?
  private var timer: Timer?
  private var lastSpeed = 1.0
  private var inlineMuted = false

  private func report(_ finished: Bool) {
    guard let player = current, let id = session else { return }
    let seconds = player.currentTime().seconds
    guard seconds.isFinite else { return }
    if player.rate > 0 { lastSpeed = Double(player.rate) }
    channel.invokeMethod("nativeState", arguments: [
      "session": id, "ms": Int(seconds * 1000), "playing": playingBeforeDismissal ?? (player.rate > 0),
      "speed": lastSpeed, "finished": finished
    ])
  }

  private func detachScreen() {
    timer?.invalidate()
    timer = nil
    playingBeforeDismissal = nil
    // Inline controls have no mute toggle. Restore their original audio state.
    if screen != nil { current?.isMuted = inlineMuted }
    screen?.delegate = nil
    screen?.player = nil
    screen = nil
  }

  private func fullscreen(_ speed: Double) -> Bool {
    if screen != nil { return true }
    guard let player = current, let host = registrar.viewController,
          host.view.window != nil, host.presentedViewController == nil else { return false }
    let vc = AVPlayerViewController()
    vc.modalPresentationStyle = .fullScreen
    vc.allowsPictureInPicturePlayback = false
    vc.updatesNowPlayingInfoCenter = false
    vc.delegate = self
    inlineMuted = player.isMuted
    vc.player = player
    lastSpeed = speed
    screen = vc
    host.present(vc, animated: true) { [weak self, weak vc] in
      guard let self, let vc, self.screen === vc else { return }
      // Modal dismissal does not always trigger AVKit's inline transition delegate.
      self.timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
        guard let self, let screen = self.screen else { return }
        if screen.presentingViewController == nil { self.finishFullscreen() }
        else { self.report(false) }
      }
    }
    return true
  }

  let channel: FlutterMethodChannel
  private let registrar: FlutterPluginRegistrar
  private var session: Int?
  private var commands: [(MPRemoteCommand, Any)] = []
  private var metadata: [String: Any] = [:]

  init(_ registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    channel = FlutterMethodChannel(name: "church_app/playback", binaryMessenger: registrar.messenger())
  }

  private func bind(_ command: MPRemoteCommand, _ method: String, _ id: Int) {
    let target = command.addTarget { [weak self] event in
      var args = ["session": id]
      if let seek = event as? MPChangePlaybackPositionCommandEvent {
        args["ms"] = Int(seek.positionTime * 1000)
      }
      DispatchQueue.main.async { self?.channel.invokeMethod(method, arguments: args) }
      return .success
    }
    commands.append((command, target))
  }

  private func close() {
    screen?.dismiss(animated: false)
    detachScreen()
    current = nil
    for (command, target) in commands { command.removeTarget(target) }
    commands.removeAll()
    metadata.removeAll()
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    session = nil
  }

  func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    guard let args = call.arguments as? [String: Any], let id = args["session"] as? Int else {
      result(FlutterError(code: "arguments", message: nil, details: nil))
      return
    }
    if call.method == "open" {
      close()
      session = id
      // video_player_avfoundation's texture renderer attaches its AVPlayerLayer
      // directly to the Flutter view. Only configure this NAS player.
      let layers = registrar.viewController?.view.layer.sublayers ?? []
      let players = layers.compactMap { ($0 as? AVPlayerLayer)?.player }
      let url = args["url"] as? String
      let player = players.first {
        ($0.currentItem?.asset as? AVURLAsset)?.url.absoluteString == url
      } ?? (players.count == 1 ? players.first : nil)
      current = player
      player?.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
      do {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .default)
        try audio.setActive(true)
      } catch {
        result(FlutterError(code: "audio_session", message: nil, details: nil))
        return
      }
      metadata[MPMediaItemPropertyTitle] = args["title"]
      metadata[MPMediaItemPropertyPlaybackDuration] = Double(args["duration"] as? Int ?? 0) / 1000
      let center = MPRemoteCommandCenter.shared()
      bind(center.playCommand, "play", id)
      bind(center.pauseCommand, "pause", id)
      bind(center.togglePlayPauseCommand, "toggle", id)
      bind(center.changePlaybackPositionCommand, "seek", id)
      if player == nil {
        result(FlutterError(code: "missing_player_layer", message: nil, details: nil))
        return
      }
    } else if id == session {
      if call.method == "fullscreen" {
        result(fullscreen(args["speed"] as? Double ?? 1))
        return
      } else if call.method == "close" {
        close()
      } else if call.method == "update" {
        metadata[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(args["ms"] as? Int ?? 0) / 1000
        metadata[MPNowPlayingInfoPropertyPlaybackRate] = (args["playing"] as? Bool == true)
          ? (args["speed"] as? Double ?? 1) : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = metadata
      }
    }
    result(nil)
  }
}
