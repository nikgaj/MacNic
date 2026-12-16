import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack {
            Text("Welcome to MacNic")
                .font(.largeTitle)
                .foregroundColor(.primary)
            
            Text("Select an option from the sidebar")
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}