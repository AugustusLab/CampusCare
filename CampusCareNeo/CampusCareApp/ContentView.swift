import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0
    
    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView { selectedTab = 1 }
                .tabItem {
                    Label("Home", systemImage: "house.fill")
                }
                .tag(0)
            
            QuickCheckinView { selectedTab = 0 }
                .tabItem {
                    Label("Check-in", systemImage: "square.and.pencil")
                }
                .tag(1)
            
            AnalysisView()
                .tabItem {
                    Label("Analysis", systemImage: "chart.bar.fill")
                }
                .tag(2)
            
            AIAssistantView()
                .tabItem {
                    Label("AI", systemImage: "brain.head.profile")
                }
                .tag(3)
            
            ProfileView()
                .tabItem {
                    Label("Profile", systemImage: "person.fill")
                }
                .tag(4)
        }
        .tint(.pink)
    }
}

#Preview {
    ContentView().environmentObject(StepReader())
}
