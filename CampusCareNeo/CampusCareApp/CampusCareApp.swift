import SwiftUI

@main
struct CampusCareApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("hasLaunchedBefore") private var hasLaunchedBefore = false
    
    @AppStorage("darkModeEnabled") private var darkMode = false
    @ObservedObject private var data = HealthDataModel.shared
    @StateObject private var steps = StepReader()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if hasLaunchedBefore {
                    ContentView().modifier(SourcePrompts(model: data))
                } else {
                    WelcomeView()
                }
            }
            .environmentObject(steps)
            .onChange(of: data.plan.rules) { WaterConnection.shared.publishWater() }
            .onChange(of: data.goals) { WaterConnection.shared.publishWater() }
            .onChange(of: data.steps) { WaterConnection.shared.publishWater() }
            .onChange(of: data.water) { WaterConnection.shared.publishWater() }
            .onChange(of: data.today) { WaterConnection.shared.publishWater() }
            .preferredColorScheme(darkMode ? .dark : nil)
            .safeAreaInset(edge: .top) {
                if let error = data.storageError {
                    HStack {
                        Text(error).font(.footnote)
                        Button("Retry") { data.restore() }
                    }.padding().background(.regularMaterial)
                }
            }
            .task(id: phase) {
                guard phase == .active else { return }
                ZeppLink.shared.resume()
                let model = HealthDataModel.shared
                WaterConnection.shared.publishWater()
                steps.onSamples = model.receiveSteps
                steps.onVitals = { date, values in
                    func metric(_ id: String) -> Int? {
                        guard let reading = values[id], Calendar.current.isDate(reading.date, inSameDayAs: date)
                        else { return nil }
                        return Int(reading.value.rounded())
                    }
                    model.rememberExtras(values.filter { Calendar.current.isDate($0.value.date, inSameDayAs: date) }.mapValues { $0.value }, at:date)
                    let sample = SensorDay(captured: date, pulse: metric("pulse"), oxygen: metric("oxygen"),
                                           sleep: metric("sleep"), exercise: metric("exercise"))
                    if sample.pulse != nil || sample.oxygen != nil || sample.sleep != nil || sample.exercise != nil {
                        model.recordSensors(sample, fromZepp: false)
                    }
                }
                while !Task.isCancelled {
                    model.refreshToday()
                    await steps.refresh()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
        }
    }
}
