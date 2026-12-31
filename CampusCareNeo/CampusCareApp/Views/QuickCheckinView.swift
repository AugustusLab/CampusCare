import SwiftUI

struct QuickCheckinView: View {
    @ObservedObject private var data = HealthDataModel.shared
    @State private var draftDay: Date?
    @State private var waterAdjustment = 0
    @State private var sleep = 7.5
    @State private var study = 6.0
    @State private var mood = "OK"
    @State private var saved = false
    var onSave: () -> Void = {}

    private var waterCount: Int { max(0, data.water + waterAdjustment) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(data.today.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.subheadline).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 16) {
                        Text("How are you feeling?").font(.title3.bold())
                        HStack(spacing: 4) {
                            ForEach(MoodFlower.names, id: \.self) { name in
                                Button {
                                    mood = name
                                } label: {
                                    VStack(spacing: 8) {
                                        MoodFlower(mood: name).frame(maxWidth: 52)
                                            .opacity(name == mood ? 1 : 0.55)
                                        Text(name).font(.caption.weight(name == mood ? .bold : .medium))
                                            .lineLimit(1).minimumScaleFactor(0.74)
                                        Capsule().fill(name == mood ? Color.pink : .clear).frame(width: 18, height: 3)
                                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityAddTraits(mood == name ? .isSelected : [])
                            }
                        }
                    }.journalPanel()
                    VStack(alignment: .leading, spacing: 17) {
                        HStack {
                            Label("Water", systemImage: "drop.fill").font(.headline)
                            Spacer()
                            Button { waterAdjustment -= 1 } label: {
                                Image(systemName: "minus.circle.fill").font(.title2).frame(width: 44, height: 44)
                            }.disabled(waterCount == 0).accessibilityLabel("Remove one cup")
                            Text(String(waterCount)).font(.title3.bold()).monospacedDigit()
                                .accessibilityIdentifier("draftWaterCount")
                            Button { waterAdjustment += 1 } label: {
                                Image(systemName: "plus.circle.fill").font(.title2).frame(width: 44, height: 44)
                            }.accessibilityLabel("Add one cup")
                        }.tint(.cyan)
                        WaterMarks(cups: waterCount, target: data.goals.cups)
                        Text("目标 \(data.goals.cups) 杯 · 已记约 \(waterCount * data.goals.milliliters) mL")
                            .font(.footnote).foregroundStyle(.secondary)
                        Divider()
                        duration("Last night’s sleep", icon: "bed.double.fill", amount: $sleep, tint: .blue)
                        Divider()
                        duration("Study time", icon: "book.fill", amount: $study, tint: .mint)
                    }.journalPanel()
                    Button {
                        data.refreshToday()
                        guard draftDay == data.today else { loadToday(); return }
                        guard data.updateFromCheckin(sleep: sleep, study: study, water: waterCount, mood: mood) else { return }
                        waterAdjustment = 0
                        saved.toggle()
                        onSave()
                    } label: {
                        Text(data.hasRecordedToday ? "Update check-in" : "Save check-in")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 40)
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .accessibilityIdentifier("saveCheckin").sensoryFeedback(.success, trigger: saved)
                }.journalPage()
            }.background(Color(.systemGroupedBackground)).navigationTitle("Check-in")
                .onAppear { data.refreshToday(); loadToday() }
                .onChange(of: data.today) { loadToday() }
                .onChange(of: data.water) {
                    // An independent decrement must not leave a hidden negative draft.
                    waterAdjustment = max(-data.water, waterAdjustment)
                }
        }
    }

    private func duration(_ title: String, icon: String, amount: Binding<Double>, tint: Color) -> some View {
        VStack(spacing: 10) {
            HStack {
                Label(title, systemImage: icon).font(.headline)
                Spacer()
                Text("\(amount.wrappedValue.formatted()) h").font(.headline.monospacedDigit())
            }
            Slider(value: amount, in: 0...24, step: 0.25).tint(tint).accessibilityLabel(title)
        }
    }

    private func loadToday() {
        guard draftDay != data.today else { return }
        draftDay = data.today
        waterAdjustment = 0
        sleep = data.todayRecord?.sleep ?? 7.5
        study = data.todayRecord?.study ?? 6
        mood = data.todayRecord?.mood ?? "OK"
    }
}
