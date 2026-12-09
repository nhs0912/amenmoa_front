import ActivityKit
import Foundation

@available(iOS 16.2, *)
struct PrayerActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let sampledAt: Date
    let elapsedSeconds: Int
    let durationSeconds: Int
    let running: Bool
    let countDown: Bool

    var startedAt: Date {
      sampledAt.addingTimeInterval(-Double(elapsedSeconds))
    }

    var goalDate: Date? {
      countDown ? startedAt.addingTimeInterval(Double(durationSeconds)) : nil
    }

    var goalReached: Bool {
      countDown && elapsedSeconds >= durationSeconds
    }

    var stoppedText: String {
      let seconds = countDown ? max(durationSeconds - elapsedSeconds, 0) : elapsedSeconds
      let hours = seconds / 3600
      let minutes = (seconds % 3600) / 60
      let remainder = seconds % 60
      if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, remainder)
      }
      return String(format: "%02d:%02d", minutes, remainder)
    }
  }

  let sessionId: String
  let title: String
}
