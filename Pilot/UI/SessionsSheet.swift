import SwiftUI

struct SessionsSheet: View {
    @EnvironmentObject private var bridge: TraeBridge
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if bridge.sessions.isEmpty {
                    ContentUnavailableView {
                        Label("没有读取到会话列表", systemImage: "list.bullet.rectangle")
                    } description: {
                        Text("当前版本直接操作电脑上已经打开的对话")
                    }
                } else {
                    List {
                        ForEach(Array(bridge.sessions.enumerated()), id: \.element.id) { index, session in
                            Button {
                                Task {
                                    await bridge.selectSession(at: index)
                                    dismiss()
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(session.title)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if !session.subtitle.isEmpty {
                                        Text(session.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .listRowBackground(session.isActive ? Color.accentColor.opacity(0.12) : nil)
                        }
                    }
                    .refreshable {
                        await bridge.refreshSessions()
                    }
                }
            }
            .navigationTitle("会话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
