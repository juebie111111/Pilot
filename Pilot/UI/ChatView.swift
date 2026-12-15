import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var bridge: TraeBridge
    @State private var draft = ""
    @State private var showSessions = false
    @State private var sendError: String?
    @State private var isSending = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if bridge.messages.isEmpty {
                        emptyState
                    }
                    ForEach(bridge.messages) { message in
                        MessageRow(message: message)
                            .id(message.id)
                    }
                    if bridge.isStreaming {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("TRAE 正在处理…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.leading, 4)
                        .id("typing")
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: bridge.messages.last?.text) { _, _ in
                withAnimation(.smooth(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: bridge.messages.count) { _, _ in
                withAnimation(.smooth(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .safeAreaInset(edge: .bottom) {
                composer
            }
        }
        .navigationTitle("对话")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(bridge.state.isConnected ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(bridge.normalizedHost)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    if bridge.isStreaming {
                        Button {
                            Task { await bridge.stopGenerating() }
                        } label: {
                            Image(systemName: "stop.circle")
                        }
                        .accessibilityLabel("停止生成")
                    }
                    Button {
                        showSessions = true
                        Task { await bridge.refreshSessions() }
                    } label: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                    .accessibilityLabel("会话列表")
                }
            }
        }
        .sheet(isPresented: $showSessions) {
            SessionsSheet()
        }
        .alert("发送失败", isPresented: Binding(
            get: { sendError != nil },
            set: { if !$0 { sendError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(sendError ?? "")
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("还没有对话", systemImage: "bubble.left.and.text.bubble.right")
        } description: {
            Text("在下面输入指令，会实时发送到电脑上的 TRAE")
        }
        .padding(.top, 60)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("给 TRAE 发指令…", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($inputFocused)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .disabled(isSending)

            Button {
                send()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .padding(.trailing, 4)
            .padding(.bottom, 3)
        }
        .padding(.horizontal, 6)
        .pilotGlass(Capsule(), interactive: true)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending && bridge.state.isConnected
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        isSending = true
        Task {
            do {
                try await bridge.sendPrompt(text)
            } catch {
                sendError = error.localizedDescription
                if draft.isEmpty { draft = text }
            }
            isSending = false
        }
    }
}

private struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.body)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .pilotGlass(Capsule(), interactive: true)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                Label("TRAE", systemImage: "sparkles")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(message.text)
                    .font(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .pilotGlass(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}
