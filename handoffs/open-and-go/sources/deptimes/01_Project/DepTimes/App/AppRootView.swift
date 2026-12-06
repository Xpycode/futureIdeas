import SwiftUI

struct AppRootView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Your Berlin departures",
                systemImage: "tram.fill",
                description: Text("Your pinned stations will appear here.")
            )
            .navigationTitle("DepTimes")
        }
    }
}

#Preview {
    AppRootView()
}
