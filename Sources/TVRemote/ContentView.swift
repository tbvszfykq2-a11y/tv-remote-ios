import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "app.badge")
                .font(.largeTitle)
                .foregroundStyle(.tint)
            Text("TV Remote")
                .font(.title2.weight(.semibold))
        }
        .padding()
    }
}
