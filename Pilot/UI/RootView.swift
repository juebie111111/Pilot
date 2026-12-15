import SwiftUI

struct RootView: View {
    @StateObject private var bridge = TraeBridge()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if bridge.everConnected {
                HomeView()
            } else if bridge.state.isBusy {
                ConnectingView()
            } else {
                ConnectView()
            }
        }
        .environmentObject(bridge)
        .preferredColorScheme(.light)
        .animation(.smooth(duration: 0.22), value: bridge.state)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await bridge.autoReconnect() }
            }
        }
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
