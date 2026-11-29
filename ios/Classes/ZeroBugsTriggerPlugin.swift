import CoreMotion
import Flutter
import UIKit

/// Flutter's iOS bridge for ZeroBugs feedback events and preferences.
public final class ZeroBugsTriggerPlugin: NSObject, FlutterPlugin {
  private static let motion = CMMotionManager()
  private let channel: FlutterMethodChannel
  private let defaults = UserDefaults.standard
  private var mode: String?
  private var revision = 0
  private var listeningEnabled = false
  private var listenerID = 0
  private var motionActive = false
  private var screenshotObserver: NSObjectProtocol?
  private var lifecycleObservers: [NSObjectProtocol] = []

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    let center = NotificationCenter.default
    lifecycleObservers = [
      center.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.refreshListeners() },
      center.addObserver(
        forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.detachListeners() },
    ]
  }

  /// Registers the bridge with a Flutter engine.
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "dev.zerobugs/feedback_triggers", binaryMessenger: registrar.messenger()
    )
    let plugin = ZeroBugsTriggerPlugin(channel: channel)
    registrar.addMethodCallDelegate(plugin, channel: channel)
    registrar.publish(plugin)
  }

  /// Stops native observation when Flutter releases the engine.
  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    listeningEnabled = false
    detachListeners()
    for observer in lifecycleObservers {
      NotificationCenter.default.removeObserver(observer)
    }
    lifecycleObservers.removeAll()
  }

  /// Applies configuration and preference updates from the Dart controller.
  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "configure":
      mode = args["mode"] as? String
      revision = args["revision"] as? Int ?? 0
      let supported = supports(mode)
      let enabled = mode.map { isEnabled($0) } ?? false
      listeningEnabled = supported && enabled && (args["foreground"] as? Bool == true)
      refreshListeners()
      result(["supported": supported, "enabled": enabled])
    case "setEnabled":
      guard let mode = args["mode"] as? String,
            mode == "shake" || mode == "screenshot",
            let enabled = args["enabled"] as? Bool else {
        result(FlutterError(code: "invalid_trigger", message: nil, details: nil))
        return
      }
      defaults.set(enabled, forKey: key(mode))
      if self.mode == mode && !enabled {
        listeningEnabled = false
        detachListeners()
      }
      result(nil)
    case "stop":
      mode = nil
      listeningEnabled = false
      detachListeners()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func key(_ mode: String) -> String { "dev.zerobugs.feedback.trigger.\(mode).enabled" }

  private func isEnabled(_ mode: String) -> Bool {
    defaults.object(forKey: key(mode)) as? Bool ?? true
  }

  private func supports(_ mode: String?) -> Bool {
    switch mode {
    case "screenshot":
      return true
    case "shake":
      let purpose = Bundle.main.object(forInfoDictionaryKey: "NSMotionUsageDescription") as? String
      return !(purpose?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        && Self.motion.isAccelerometerAvailable
    default:
      return false
    }
  }

  private func refreshListeners() {
    detachListeners()
    guard listeningEnabled, UIApplication.shared.applicationState == .active, let mode else { return }
    let current = listenerID
    if mode == "screenshot" {
      screenshotObserver = NotificationCenter.default.addObserver(
        forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.deliver(mode: mode, listener: current) }
    } else if mode == "shake" {
      let detector = ShakeDetector()
      Self.motion.accelerometerUpdateInterval = 0.04
      motionActive = true
      Self.motion.startAccelerometerUpdates(to: .main) { [weak self] data, error in
        guard let self, self.listenerID == current, error == nil, let data else { return }
        let vector = data.acceleration
        let squared = vector.x * vector.x + vector.y * vector.y + vector.z * vector.z
        if detector.observe(squared, at: data.timestamp) {
          self.deliver(mode: mode, listener: current)
        }
      }
    }
  }

  private func detachListeners() {
    listenerID += 1
    if motionActive {
      Self.motion.stopAccelerometerUpdates()
      motionActive = false
    }
    if let screenshotObserver {
      NotificationCenter.default.removeObserver(screenshotObserver)
      self.screenshotObserver = nil
    }
  }

  private func deliver(mode: String, listener: Int) {
    guard listenerID == listener, listeningEnabled, self.mode == mode,
          isEnabled(mode), UIApplication.shared.applicationState == .active else { return }
    channel.invokeMethod("trigger", arguments: ["mode": mode, "revision": revision])
  }
}

private final class ShakeDetector {
  private var armed = true
  private var firstPeak: Double?
  private var cooldownUntil = 0.0

  func observe(_ squaredGravity: Double, at time: Double) -> Bool {
    if squaredGravity < 1.45 * 1.45 { armed = true }
    guard armed, time >= cooldownUntil, squaredGravity >= 2.2 * 2.2 else { return false }
    armed = false
    if let first = firstPeak {
      let separation = time - first
      if separation >= 0.08 && separation <= 0.45 {
        cooldownUntil = time + 1.5
        firstPeak = nil
        return true
      }
      if separation < 0.08 { return false }
    }
    firstPeak = time
    return false
  }
}
