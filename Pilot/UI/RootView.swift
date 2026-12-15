import SwiftUI

struct RootView: View {
    @StateObject private var bridge = TraeBridge()

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            switch bridge.state {
            case .connected:
                HomeView()
            case .connecting:
                ConnectingView()
            default:
                ConnectView()
            }
        }
        .environmentObject(bridge)
        .preferredColorScheme(.light)
        .animation(.smooth(duration: 0.25), value: bridge.state)
        .task {
            if bridge.state == .disconnected, !bridge.normalizedHost.isEmpty {
                await bridge.connect()
            }
        }
    }
}

#Preview {
    RootView()
}
