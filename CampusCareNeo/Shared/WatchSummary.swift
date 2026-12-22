import SwiftUI

/// The watch's three primary actions, also rendered in isolation by the layout test.
struct WatchSummary: View {
    let steps: Int?
    let cups: Int
    let pulse: HealthReading?
    var goals = DailyGoals()
    let addCup: () -> Void
    let open: (HealthGroup) -> Void

    private var pulseTime: String {
        guard let pulse else { return "暂无记录" }
        if Calendar.current.isDateInToday(pulse.date) {
            return pulse.date.formatted(date: .omitted, time: .shortened)
        }
        return pulse.date.formatted(.dateTime.month(.twoDigits).day(.twoDigits))
    }

    var body: some View {
        VStack(spacing: 6) {
            Button { open(.movement) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(.orange.opacity(0.2), lineWidth: 5)
                        Circle().trim(from: 0, to: min(1, CGFloat(steps ?? 0) / CGFloat(goals.steps)))
                            .stroke(.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: "figure.walk").foregroundStyle(.orange)
                    }.frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(steps?.formatted() ?? "—")
                            .font(.system(.title2, design: .rounded).bold())
                        Text("目标 \(goals.steps.formatted()) 步").font(.caption2).foregroundStyle(.orange)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 18))
            }
            .accessibilityHint("查看今日活动")
            Button(action: addCup) {
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "drop.fill").foregroundStyle(.cyan)
                        Text("饮水").font(.footnote.weight(.medium))
                        Text("\(cups)/\(goals.cups) 杯").font(.system(.body, design: .rounded).bold())
                        Spacer(minLength: 0)
                        Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(.cyan)
                    }
                    HStack(spacing: 3) {
                        ForEach(0..<goals.cups, id: \.self) { i in
                            Capsule().fill(.cyan.opacity(cups > i ? 1 : 0.22)).frame(height: 4)
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(.cyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 18))
            }
            .accessibilityLabel("饮水已记 \(cups) 杯，目标 \(goals.cups) 杯")
            .accessibilityHint("点按记录一杯")
            Button { open(.heart) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill").foregroundStyle(.pink)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("最近心率").font(.caption2.weight(.medium)).foregroundStyle(.pink)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(pulse.map { String(Int($0.value.rounded())) } ?? "—")
                                .font(.system(.title3, design: .rounded).bold())
                            Text("次/分").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 3) {
                        Image(systemName: "waveform.path.ecg").foregroundStyle(.pink)
                        Text(pulseTime).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(.pink.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
            }
            .accessibilityHint("查看心脏与呼吸")
        }
        .lineLimit(1).minimumScaleFactor(0.75).monospacedDigit()
        .buttonStyle(.plain)
    }
}
