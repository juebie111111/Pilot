import SwiftUI

struct MainView: View {
    var body: some View {
        TabView {
            Tab("对话", systemImage: "bubble.left.and.text.bubble.right") {
                NavigationStack {
                    ChatView()
                }
            }
            Tab("设置", systemImage: "gearshape") {
                NavigationStack {
                    SettingsView()
                }
            }
        }
    }
}
