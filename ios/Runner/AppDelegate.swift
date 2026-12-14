import Flutter
import FirebaseCore
import FirebaseMessaging
import UIKit
import UserNotifications
import AVFoundation
import app_links

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var nativeAPNSToken: Data?
  private var apnsRegistrationError: String?

  private func forwardAPNSTokenToFirebase() {
    guard FirebaseApp.app() != nil, let token = nativeAPNSToken else { return }
    // Simulator tokens always belong to the APNs sandbox. Physical-device
    // environment is inferred from the signed app's provisioning profile.
    #if targetEnvironment(simulator)
    Messaging.messaging().setAPNSToken(token, type: .sandbox)
    #else
    Messaging.messaging().setAPNSToken(token, type: .unknown)
    #endif
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    nativeAPNSToken = deviceToken
    apnsRegistrationError = nil
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
    forwardAPNSTokenToFirebase()
    NSLog("[DirectPush] APNs registration succeeded (%ld bytes).", deviceToken.count)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    let nativeError = error as NSError
    apnsRegistrationError = "\(nativeError.domain) (\(nativeError.code)): \(nativeError.localizedDescription)"
    NSLog("[DirectPush] APNs registration failed: %@", apnsRegistrationError ?? "Unknown error")
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  private var pushTapChannel: FlutterMethodChannel?
  private var pushTapListenerReady = false
  private var pendingPushTap: [String: Any]?

  // A push in OneSignal's envelope: an iPhone that updated from a build with
  // the OneSignal SDK still gets them until it registers directly. Its id is
  // `custom.i` (`custom` a dictionary, or its JSON as a string); there is no
  // `gcm.message_id`. Dart unwraps `custom.a` (onesignal_push_payload.dart).
  static func oneSignalNotificationId(_ info: [AnyHashable: Any]) -> String? {
    var custom: Any? = info["custom"]
    if let text = custom as? String, let json = text.data(using: .utf8) {
      custom = try? JSONSerialization.jsonObject(with: json)
    }
    guard let envelope = custom as? [String: Any],
          let id = envelope["i"] as? String,
          !id.isEmpty else { return nil }
    return id
  }

  // Scene-based launches do not put the response in UIApplication launchOptions.
  // Keep the tap until Dart has registered its listener.
  func captureDirectPushTap(_ response: UNNotificationResponse) {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    let info = response.notification.request.content.userInfo
    let messageId: String
    if let firebaseId = info["gcm.message_id"] as? String {
      messageId = firebaseId
    } else if let oneSignalId = AppDelegate.oneSignalNotificationId(info) {
      // Firebase ignores it (no gcm.message_id): this is its only route in.
      messageId = "onesignal:\(oneSignalId)"
    } else {
      return
    }
    var data: [String: Any] = [:]
    for (key, value) in info {
      guard let key = key as? String, key != "aps" else { continue }
      data[key] = value
    }
    let tap: [String: Any] = ["messageId": messageId, "data": data]
    if pushTapListenerReady, let channel = pushTapChannel {
      channel.invokeMethod("notificationOpened", arguments: tap)
    } else {
      pendingPushTap = tap
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    captureDirectPushTap(response)
    super.userNotificationCenter(center, didReceive: response,
                                 withCompletionHandler: completionHandler)
  }

  private func setupPushPermissionChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.chessever/push_permission",
                                       binaryMessenger: binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      let center = UNUserNotificationCenter.current()
      switch call.method {
      case "refreshAPNsRegistration":
        // Dart calls this after Firebase initialization, replaying a token that
        // may have arrived before the implicit engine/plugins were ready.
        self.forwardAPNSTokenToFirebase()
        UIApplication.shared.registerForRemoteNotifications()
        result(self.apnsRegistrationError)
      case "permission", "canRequest":
        center.getNotificationSettings { settings in
          let value = call.method == "canRequest"
            ? settings.authorizationStatus == .notDetermined
            : [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
          DispatchQueue.main.async { result(value) }
        }
      case "requestPermission":
        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
          DispatchQueue.main.async {
            if let error = error {
              result(FlutterError(code: "PERMISSION_UNAVAILABLE", message: error.localizedDescription, details: nil))
            } else {
              if granted { UIApplication.shared.registerForRemoteNotifications() }
              result(granted)
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setupPushTapChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.chessever/push_taps",
                                       binaryMessenger: binaryMessenger)
    pushTapChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "takeInitialTap", let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.pushTapListenerReady = true
      let tap = self.pendingPushTap
      self.pendingPushTap = nil
      result(tap)
    }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Forward deep link URL from launch options to app_links plugin.
    // On cold start (app killed), iOS puts the URL in launchOptions instead of
    // calling application(_:open:options:), so we must extract it manually.
    if let url = AppLinks.shared.getLink(launchOptions: launchOptions) {
      AppLinks.shared.handleLink(url: url)
    }

    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }

    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    // Registration does not prompt for alert permission. Firebase needs an APNs
    // token on upgrade as well as after the user grants notification permission.
    application.registerForRemoteNotifications()
    return launched
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let isFirebasePush = notification.request.trigger is UNPushNotificationTrigger
      && notification.request.content.userInfo["gcm.message_id"] != nil
    guard isFirebasePush else {
      super.userNotificationCenter(center, willPresent: notification,
                                   withCompletionHandler: completionHandler)
      return
    }

    // Own the system completion for FCM. Flutter fans this callback out to
    // plugins, which can call it zero or multiple times; banner presentation
    // must not depend on a plugin replying (especially with an implicit engine).
    // Keep forwarding for Firebase's onMessage/receipt handling, but do not let
    // plugin callbacks complete the system request a second time.
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
    super.userNotificationCenter(center, willPresent: notification) { _ in }
  }

  override func application(
    _ application: UIApplication,
    continue userActivity: NSUserActivity,
    restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
  ) -> Bool {
    // Not called under the scene lifecycle (SceneDelegate gets the link).
    // `super` hands the link to every plugin's application delegate,
    // app_links included, which calls handleLink: forwarding it here too
    // would deliver it to Dart twice.
    let isBrowsingWeb = userActivity.activityType == NSUserActivityTypeBrowsingWeb
    let hasWebpageURL = userActivity.webpageURL != nil

    let superResult = super.application(
      application,
      continue: userActivity,
      restorationHandler: restorationHandler
    )
    return superResult || (isBrowsingWeb && hasWebpageURL)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // Storyboard-based apps use an implicit engine, so plugin and channel
    // registration must happen here exactly once.
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    setupPushPermissionChannel(binaryMessenger: engineBridge.applicationRegistrar.messenger())
    setupPushTapChannel(binaryMessenger: engineBridge.applicationRegistrar.messenger())
    setupAudioSessionChannel(binaryMessenger: engineBridge.applicationRegistrar.messenger())
    setupPipChannel(binaryMessenger: engineBridge.applicationRegistrar.messenger())
    setupMediaPickerChannel(binaryMessenger: engineBridge.applicationRegistrar.messenger())
    setupBackgroundGraceChannel(binaryMessenger: engineBridge.applicationRegistrar.messenger())
  }

  // MARK: Background grace (import progress contract 6.2)

  /// The background time iOS grants after the app leaves the screen, so a
  /// Prep download can commit its batch, checkpoint and, when it finishes
  /// inside the grace, notify. The task always ends: on Dart's `end`, or in
  /// the expiration handler, since iOS kills an app whose task outlives it.
  private var backgroundGraceTask: UIBackgroundTaskIdentifier = .invalid
  private var backgroundGraceChannel: FlutterMethodChannel?

  private func setupBackgroundGraceChannel(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.chessever/background_grace",
      binaryMessenger: binaryMessenger
    )
    backgroundGraceChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "begin":
        result(self.beginBackgroundGrace())
      case "end":
        self.endBackgroundGrace()
        result(nil)
      case "remaining":
        let remaining = UIApplication.shared.backgroundTimeRemaining
        result(remaining.isFinite ? remaining : -1.0)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func beginBackgroundGrace() -> Bool {
    if backgroundGraceTask != .invalid { return true }
    backgroundGraceTask = UIApplication.shared.beginBackgroundTask(
      withName: "ChessEver game download"
    ) { [weak self] in
      // Expiring: tell Dart to checkpoint, then end at once.
      self?.backgroundGraceChannel?.invokeMethod("expiring", arguments: nil)
      self?.endBackgroundGrace()
    }
    return backgroundGraceTask != .invalid
  }

  private func endBackgroundGrace() {
    guard backgroundGraceTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundGraceTask)
    backgroundGraceTask = .invalid
  }

  private func setupAudioSessionChannel(binaryMessenger: FlutterBinaryMessenger) {
    let audioSessionChannel = FlutterMethodChannel(
      name: "com.chessever/audio_session",
      binaryMessenger: binaryMessenger
    )

    audioSessionChannel.setMethodCallHandler { [weak self] (call, result) in
      switch call.method {
      case "configureAmbientSession":
        self?.configureAmbientAudioSession(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setupPipChannel(binaryMessenger: FlutterBinaryMessenger) {
    ChessPipController.shared.configure(binaryMessenger: binaryMessenger)
  }

  private func setupMediaPickerChannel(binaryMessenger: FlutterBinaryMessenger) {
    MediaLibraryPicker.shared.configure(binaryMessenger: binaryMessenger)
  }

  /// Configure audio session for ambient mode - doesn't interrupt other audio
  private func configureAmbientAudioSession(result: @escaping FlutterResult) {
    // AVAudioSession.setCategory/setActive can block for hundreds of ms (or more)
    // while reacquiring the audio route — especially right after a long
    // background, when this is invoked from the resume audio reinit. Run it OFF
    // the platform/main thread so the resume frame isn't stalled, then reply on
    // main. Use .ambient: mixes with other audio, respects the silent switch,
    // doesn't request audio focus.
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try audioSession.setActive(true)
        DispatchQueue.main.async { result(true) }
      } catch {
        print("Failed to configure audio session: \(error)")
        DispatchQueue.main.async {
          result(FlutterError(code: "AUDIO_SESSION_ERROR",
                              message: "Failed to configure audio session",
                              details: error.localizedDescription))
        }
      }
    }
  }
}
