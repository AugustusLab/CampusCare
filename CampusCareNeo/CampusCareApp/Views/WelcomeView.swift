import SwiftUI

struct WelcomeView: View {
    @AppStorage("hasLaunchedBefore") private var hasLaunchedBefore = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: -14) {
                    MoodFlower(mood: "Great").frame(width: 92).rotationEffect(.degrees(-12))
                    MoodFlower(mood: "Good").frame(width: 140)
                    MoodFlower(mood: "OK").frame(width: 92).rotationEffect(.degrees(12))
                }.frame(maxWidth: .infinity).padding(.vertical, 28)
                VStack(alignment: .leading, spacing: 8) {
                    Text("CampusCare").font(.largeTitle.bold())
                    Text("A journal for your student day.").font(.title3).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 22) {
                    Label("Check in with your mood, sleep and study time.", systemImage: "square.and.pencil")
                    Label("Log water on your phone or Apple Watch.", systemImage: "drop")
                    Label("Connect Apple Health for step totals when you’re ready.", systemImage: "figure.walk")
                }.labelStyle(.titleAndIcon).journalPanel()
                Button { hasLaunchedBefore = true } label: {
                    Text("Get Started").font(.headline).frame(maxWidth: .infinity, minHeight: 42)
                }.buttonStyle(.borderedProminent).tint(.pink)
            }.journalPage().padding(.top, 25)
        }.background(Color(.systemGroupedBackground))
    }
}
