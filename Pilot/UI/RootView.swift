import SwiftUI

struct RootView: View {
    @StateObject private var bridge = TraeBridge()

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            switch bridge.state {
            case .connected:
                MainView()
            case .connecting:
                ConnectingView()
            default:
                ConnectView()
            }
        }
        .environmentObject(bridge)
        .animation(.smooth(duration: 0.25), value: bridge.state)
    }
}

#Preview {
    RootView()
}
