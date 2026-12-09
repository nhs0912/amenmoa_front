import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PrayerTimerWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: PrayerActivityAttributes.self) { context in
      HStack(spacing: 12) {
        Image(systemName: "timer")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(Self.forest)
          .frame(width: 40, height: 40)
          .background(Self.mint, in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text("아멘모아")
            .font(.caption.weight(.medium))
            .foregroundStyle(Self.mint)
          Text(context.attributes.title)
            .font(.headline)
            .lineLimit(1)
          Text(status(context))
            .font(.caption)
            .foregroundStyle(.white.opacity(0.83))
        }
        Spacer(minLength: 4)
        TimerDigits(state: context.state, size: 27)
          .frame(width: 100, alignment: .trailing)
          .foregroundStyle(Self.mint)
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 16)
      .padding(.vertical, 15)
      .activityBackgroundTint(Self.forest)
      .activitySystemActionForegroundColor(Self.mint)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label("아멘모아", systemImage: "timer")
            .font(.callout.weight(.semibold))
            .foregroundStyle(Self.mint)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(status(context))
            .font(.caption.weight(.medium))
            .foregroundStyle(Self.mint)
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack {
            Text(context.attributes.title)
              .font(.subheadline)
              .lineLimit(1)
            Spacer()
            TimerDigits(state: context.state, size: 26)
              .frame(width: 100, alignment: .trailing)
          }
          .padding(.top, 4)
          .padding(.horizontal, 4)
        }
      } compactLeading: {
        Image(systemName: "timer")
          .foregroundStyle(Self.mint)
          .accessibilityLabel("기도 타이머")
      } compactTrailing: {
        TimerDigits(state: context.state, size: 13)
          .frame(width: 51, alignment: .trailing)
          .foregroundStyle(Self.mint)
      } minimal: {
        Image(systemName: "timer")
          .foregroundStyle(Self.mint)
          .accessibilityLabel("기도 타이머")
      }
      .keylineTint(Self.mint)
    }
  }

  private static let forest = Color(red: 0.10, green: 0.22, blue: 0.18)
  private static let mint = Color(red: 0.85, green: 0.93, blue: 0.69)

  private func status(_ context: ActivityViewContext<PrayerActivityAttributes>) -> String {
    if context.state.goalReached || (context.isStale && context.state.countDown) {
      return "목표 시간 달성"
    }
    if !context.state.running {
      return "일시정지"
    }
    return context.state.countDown ? "남은 기도 시간" : "기도 중"
  }
}

private struct TimerDigits: View {
  let state: PrayerActivityAttributes.ContentState
  let size: CGFloat

  var body: some View {
    Group {
      if !state.running || state.goalReached {
        Text(state.stoppedText)
      } else if let goalDate = state.goalDate {
        Text(timerInterval: state.startedAt...goalDate, pauseTime: goalDate, countsDown: true)
      } else {
        Text(state.startedAt, style: .timer)
      }
    }
    .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
    .multilineTextAlignment(.trailing)
    .lineLimit(1)
    .minimumScaleFactor(0.65)
  }
}
