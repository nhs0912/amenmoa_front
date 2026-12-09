import ActivityKit
import Flutter
import Foundation

private struct PrayerActivityUpdate {
  let sessionId: String
  let title: String
  let sampledAt: Date
  let elapsedSeconds: Int
  let durationSeconds: Int
  let running: Bool
  let countDown: Bool

  init?(arguments: Any?) {
    guard let data = arguments as? [String: Any],
      let sessionId = data["sessionId"] as? String, !sessionId.isEmpty, sessionId.utf8.count <= 128,
      let title = data["title"] as? String, !title.isEmpty, title.utf8.count <= 128,
      let elapsedSeconds = data["elapsedSeconds"] as? Int, elapsedSeconds >= 0,
      let durationSeconds = data["durationSeconds"] as? Int, durationSeconds >= 0,
      let running = data["running"] as? Bool,
      let countDown = data["countDown"] as? Bool, !countDown || durationSeconds > 0
    else {
      return nil
    }

    let now = Date()
    self.sampledAt = (data["sampledAtMillis"] as? Int)
      .map { min(Date(timeIntervalSince1970: Double($0) / 1000), now) } ?? now
    self.sessionId = sessionId
    self.title = title
    self.elapsedSeconds = elapsedSeconds
    self.durationSeconds = durationSeconds
    self.running = running
    self.countDown = countDown
  }

  @available(iOS 16.2, *)
  var content: ActivityContent<PrayerActivityAttributes.ContentState> {
    let state = PrayerActivityAttributes.ContentState(
      sampledAt: sampledAt,
      elapsedSeconds: elapsedSeconds,
      durationSeconds: durationSeconds,
      running: running,
      countDown: countDown
    )
    return ActivityContent(state: state, staleDate: running ? state.goalDate : nil)
  }
}

final class PrayerActivityBridge {
  private var pending: Task<Void, Never>?

  static func register(with messenger: FlutterBinaryMessenger) {
    let bridge = PrayerActivityBridge()
    let channel = FlutterMethodChannel(name: "com.amenmoa/prayer_activity", binaryMessenger: messenger)
    if #available(iOS 16.2, *) {
      // A process restart loses the Flutter stopwatch. Clear its obsolete system display.
      bridge.enqueue { await finishActivities(sessionId: nil) }
    }
    channel.setMethodCallHandler { call, result in
      bridge.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard ["isAvailable", "update", "end"].contains(call.method) else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard #available(iOS 16.2, *) else {
      result(false)
      return
    }
    switch call.method {
    case "isAvailable":
      result(ActivityAuthorizationInfo().areActivitiesEnabled)
    case "update":
      guard let update = PrayerActivityUpdate(arguments: call.arguments) else {
        result(FlutterError(code: "INVALID_TIMER", message: "Invalid prayer timer state", details: nil))
        return
      }
      enqueue { result(await Self.show(update)) }
    default:
      let sessionId = (call.arguments as? [String: Any])?["sessionId"] as? String
      enqueue {
        await Self.finishActivities(sessionId: sessionId)
        result(true)
      }
    }
  }

  private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
    // Flutter delivers channel messages serially on the platform thread.
    let previous = pending
    pending = Task { @MainActor in
      await previous?.value
      await operation()
    }
  }

  @available(iOS 16.2, *)
  @MainActor
  private static func show(_ update: PrayerActivityUpdate) async -> Bool {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
    let activities = Activity<PrayerActivityAttributes>.activities
    let current = activities.first {
      $0.attributes.sessionId == update.sessionId && ($0.activityState == .active || $0.activityState == .stale)
    }
    for activity in activities where activity.id != current?.id {
      await activity.end(activity.content, dismissalPolicy: .immediate)
    }
    let content = update.content
    if let current {
      await current.update(content)
      return true
    }
    guard !content.state.goalReached else { return false }
    do {
      _ = try Activity<PrayerActivityAttributes>.request(
        attributes: PrayerActivityAttributes(sessionId: update.sessionId, title: update.title),
        content: content,
        pushType: nil
      )
      return true
    } catch {
      // ActivityKit may refuse a request when the system is at its activity limit.
      return false
    }
  }

  @available(iOS 16.2, *)
  @MainActor
  private static func finishActivities(sessionId: String?) async {
    for activity in Activity<PrayerActivityAttributes>.activities
    where sessionId == nil || activity.attributes.sessionId == sessionId {
      await activity.end(activity.content, dismissalPolicy: .immediate)
    }
  }
}
