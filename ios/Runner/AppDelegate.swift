import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var credentialScreen = false
  private var privacyChannel: FlutterMethodChannel?
  private var credentialCover: UIView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    let notifications = NotificationCenter.default
    notifications.addObserver(
      self, selector: #selector(coverInactiveScene(_:)),
      name: UIScene.willDeactivateNotification, object: nil
    )
    notifications.addObserver(
      self, selector: #selector(coverInactiveScene(_:)),
      name: UIScene.didEnterBackgroundNotification, object: nil
    )
    notifications.addObserver(
      self, selector: #selector(removeCredentialCover(_:)),
      name: UIScene.didActivateNotification, object: nil
    )
    notifications.addObserver(
      self, selector: #selector(removeCredentialCover(_:)),
      name: UIScene.didDisconnectNotification, object: nil
    )
    return launched
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "spookyfolio/credential_privacy",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setSecure" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let enabled = call.arguments as? Bool, let self = self else {
        result(FlutterError(code: "invalid_argument", message: "Expected boolean", details: nil))
        return
      }
      self.credentialScreen = enabled
      if enabled {
        for scene in UIApplication.shared.connectedScenes
          where scene.activationState != .foregroundActive {
          self.cover(scene)
        }
      }
      // A cover already shown stays until activation, even if an asynchronous
      // authentication completes while the app is in the background.
      result(nil)
    }
    privacyChannel = channel
  }

  @objc private func coverInactiveScene(_ notification: Notification) {
    guard let scene = notification.object as? UIScene else { return }
    cover(scene)
  }

  private func cover(_ scene: UIScene) {
    guard credentialScreen,
          credentialCover == nil,
          let window = (scene.delegate as? SceneDelegate)?.window else { return }
    let cover = UIView(frame: window.bounds)
    cover.backgroundColor = .systemBackground
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(cover)
    credentialCover = cover
  }

  @objc private func removeCredentialCover(_ notification: Notification) {
    credentialCover?.removeFromSuperview()
    credentialCover = nil
  }
}
