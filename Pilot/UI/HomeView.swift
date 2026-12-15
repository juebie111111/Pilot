import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var bridge: TraeBridge
    @StateObject private var voice = VoiceInput()
    @State private var draft = ""
    @State private var showDrawer = false
    @State private var showSettings = false
    @State private var sendError: String?
    @State private var isSending = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Color(.systemBackground)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                conversation
            }
            .safeAreaInset(edge: .bottom) {
                composer
            }

            drawer
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showSettings = false }
                        }
                    }
            }
        }
        .alert("发送失败", isPresented: Binding(
            get: { sendError != nil },
            set: { if !$0 { sendError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(sendError ?? "")
        }
        .onChange(of: voice.transcript) { _, newValue in
            if !newValue.isEmpty {
                draft = newValue
            }
        }
        .onChange(of: voice.errorText) { _, newValue in
            if let newValue {
                sendError = newValue
            }
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack {
            Button {
                closeKeyboard()
                withAnimation(.smooth(duration: 0.28)) {
                    showDrawer.toggle()
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(.plain)
            .pilotGlass(Circle(), interactive: true)
            .accessibilityLabel("会话记录")

            Spacer()

            Button {
                showSettings = true
            } label: {
                VStack(spacing: 0) {
                    Text(bridge.credits.isEmpty ? "—" : bridge.credits)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("积分")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 46, height: 46)
            }
            .buttonStyle(.plain)
            .pilotGlass(Circle(), interactive: true)
            .accessibilityLabel("积分")
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    // MARK: - 对话

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if bridge.messages.isEmpty {
                        ContentUnavailableView {
                            Label("还没有对话", systemImage: "bubble.left.and.text.bubble.right")
                        } description: {
                            Text("在下面说一句话，实时发到电脑上的 TRAE")
                        }
                        .padding(.top, 80)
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
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: bridge.messages.last?.text) { _, _ in
                scrollDown(proxy)
            }
            .onChange(of: bridge.messages.count) { _, _ in
                scrollDown(proxy)
            }
        }
    }

    private func scrollDown(_ proxy: ScrollViewProxy) {
        withAnimation(.smooth(duration: 0.2)) {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    // MARK: - 输入

    private var composer: some View {
        VStack(spacing: 8) {
            if voice.isRecording {
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .symbolEffect(.variableColor.iterative, isActive: true)
                    Text("正在听…")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            }

            GlassEffectContainerIfAvailable(spacing: 12) {
                HStack(alignment: .bottom, spacing: 12) {
                    TextField("给 TRAE 发指令…", text: $draft, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($inputFocused)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 15)
                        .disabled(isSending)
                        .pilotGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))

                    Button {
                        primaryAction()
                    } label: {
                        Image(systemName: primaryIcon)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 54, height: 54)
                    }
                    .buttonStyle(.plain)
                    .pilotGlass(Circle(), interactive: true)
                    .disabled(!canPrimary)
                    .accessibilityLabel(primaryIcon == "mic.fill" ? "语音输入" : "发送")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
    }

    private var primaryIcon: String {
        if voice.isRecording { return "stop.fill" }
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "mic.fill" }
        return "arrow.up"
    }

    private var canPrimary: Bool {
        if voice.isRecording { return true }
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return !isSending && bridge.state.isConnected
    }

    private func primaryAction() {
        if voice.isRecording {
            voice.stop()
            return
        }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            closeKeyboard()
            Task { await voice.start() }
            return
        }
        send()
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        closeKeyboard()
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

    private func closeKeyboard() {
        inputFocused = false
    }

    // MARK: - 抽屉

    @ViewBuilder
    private var drawer: some View {
        if showDrawer {
            Color.black.opacity(0.14)
                .ignoresSafeArea()
                .transition(.opacity)
                .onTapGesture {
                    withAnimation(.smooth(duration: 0.28)) {
                        showDrawer = false
                    }
                }

            DrawerPanel(
                onClose: {
                    withAnimation(.smooth(duration: 0.28)) {
                        showDrawer = false
                    }
                },
                onSettings: {
                    withAnimation(.smooth(duration: 0.28)) {
                        showDrawer = false
                    }
                    showSettings = true
                }
            )
            .transition(.move(edge: .leading))
        }
    }
}

private struct DrawerPanel: View {
    @EnvironmentObject private var bridge: TraeBridge
    var onClose: () -> Void
    var onSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("会话记录")
                    .font(.title3.bold())
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .pilotGlass(Circle(), interactive: true)
            }
            .padding(.horizontal, 18)
            .padding(.top, 22)
            .padding(.bottom, 10)

            if bridge.sessions.isEmpty {
                ContentUnavailableView {
                    Label("没有读取到会话", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("先操作电脑上已经打开的对话")
                }
            } else {
                List {
                    ForEach(Array(bridge.sessions.enumerated()), id: \.element.id) { index, session in
                        Button {
                            Task {
                                await bridge.selectSession(at: index)
                                onClose()
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(session.title)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if !session.subtitle.isEmpty {
                                    Text(session.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .listRowBackground(session.isActive ? Color.accentColor.opacity(0.12) : Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }

            Spacer(minLength: 0)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Label(bridge.normalizedHost, systemImage: "desktopcomputer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("设置", action: onSettings)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    Button("刷新会话") {
                        Task { await bridge.refreshSessions() }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }
            }
            .padding(18)
        }
        .frame(width: 312)
        .frame(maxHeight: .infinity)
        .pilotGlass(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(.leading, 10)
        .padding(.vertical, 10)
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
