import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var bridge: TraeBridge
    @StateObject private var voice = VoiceInput()
    @State private var draft = ""
    @State private var showDrawer = false
    @State private var showSettings = false
    @State private var sendError: String?
    @State private var isSending = false
    @State private var isNearBottom = true
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Color(.systemBackground)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                if bridge.everConnected && !bridge.state.isConnected {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("正在重新连接电脑…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 6)
                }
                conversation
            }
            .safeAreaInset(edge: .bottom) {
                composer
            }

            drawer
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if !showDrawer, value.startLocation.x < 26, value.translation.width > 70 {
                        withAnimation(.smooth(duration: 0.24)) { showDrawer = true }
                    } else if showDrawer, value.translation.width < -70 {
                        withAnimation(.smooth(duration: 0.24)) { showDrawer = false }
                    }
                }
        )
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
            if voice.isRecording || !newValue.isEmpty {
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
                LazyVStack(alignment: .leading, spacing: 20) {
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
                        .padding(.leading, 2)
                        .id("typing")
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height
                    >= geometry.contentSize.height - 140
            } action: { _, nearBottom in
                isNearBottom = nearBottom
            }
            .overlay(alignment: .bottomTrailing) {
                if !isNearBottom {
                    Button {
                        withAnimation(.smooth(duration: 0.2)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 42, height: 42)
                    }
                    .buttonStyle(.plain)
                    .pilotGlass(Circle(), interactive: true)
                    .padding(.trailing, 18)
                    .padding(.bottom, 12)
                    .transition(.opacity)
                }
            }
            .onChange(of: bridge.messages.last?.text) { _, _ in
                scrollDown(proxy)
            }
            .onChange(of: bridge.messages.count) { _, _ in
                scrollDown(proxy)
            }
        }
    }

    private func scrollDown(_ proxy: ScrollViewProxy) {
        guard isNearBottom else { return }
        withAnimation(.smooth(duration: 0.18)) {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    // MARK: - 输入

    private var composer: some View {
        VStack(spacing: 8) {
            if !bridge.suggestions.isEmpty && !bridge.isStreaming {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(bridge.suggestions.indices, id: \.self) { index in
                            Button {
                                Task { await bridge.clickSuggestion(at: index) }
                            } label: {
                                Text(bridge.suggestions[index])
                                    .font(.system(size: 14))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                            .pilotGlass(Capsule(), interactive: true)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                }
            }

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
        if isSending { return "ellipsis" }
        if bridge.isStreaming { return "stop.fill" }
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "mic.fill" }
        return "arrow.up"
    }

    private var canPrimary: Bool {
        if voice.isRecording { return true }
        if isSending { return false }
        if bridge.isStreaming { return true }
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return bridge.state.isConnected
    }

    private func primaryAction() {
        if voice.isRecording {
            voice.stop()
            return
        }
        if bridge.isStreaming {
            Task { await bridge.stopGenerating() }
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
        guard !text.isEmpty, !isSending else { return }
        closeKeyboard()
        draft = ""
        isSending = true
        Task {
            do {
                try await bridge.sendPrompt(text)
            } catch {
                if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draft = text
                }
                sendError = error.localizedDescription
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
            Color.black.opacity(0.16)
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

// MARK: - 会话抽屉（白底、无玻璃）

private struct FilteredSession: Identifiable {
    let index: Int
    let session: TraeSession
    var id: String { session.id }
}

private struct DrawerPanel: View {
    @EnvironmentObject private var bridge: TraeBridge
    @State private var query = ""
    var onClose: () -> Void
    var onSettings: () -> Void

    private var filtered: [FilteredSession] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return bridge.sessions.enumerated().compactMap { index, session in
            if keyword.isEmpty || session.title.localizedCaseInsensitiveContains(keyword) {
                return FilteredSession(index: index, session: session)
            }
            return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("会话")
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 10)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                TextField("搜索对话内容…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .stroke(Color(.systemGray4), lineWidth: 1)
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            if filtered.isEmpty {
                ContentUnavailableView {
                    Label("没有读取到会话", systemImage: "list.bullet.rectangle")
                } description: {
                    Text(query.isEmpty ? "先在电脑上打开一个对话" : "换个关键词试试")
                }
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(filtered) { item in
                        Button {
                            Task {
                                await bridge.selectSession(at: item.index)
                                onClose()
                            }
                        } label: {
                            Text(item.session.title)
                                .font(.system(size: 16))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .padding(.vertical, 9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }

            Divider()

            HStack(spacing: 12) {
                Image(systemName: "desktopcomputer")
                    .foregroundStyle(.secondary)
                Text(bridge.normalizedHost.isEmpty ? "未连接" : bridge.normalizedHost)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                Button {
                    Task { await bridge.refreshSessions() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .frame(width: UIScreen.main.bounds.width * 0.92)
        .frame(maxHeight: .infinity)
        .background(
            Color(.systemBackground)
                .ignoresSafeArea()
        )
    }
}

// MARK: - 消息（回答纯文字、提问小蓝气泡）

private struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 60)
                Text(message.text)
                    .font(.system(size: 16))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(red: 0.91, green: 0.94, blue: 0.99))
                    )
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.system(size: 16))
                        .foregroundStyle(.primary)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(message.images.indices, id: \.self) { index in
                    if let image = decodeImage(message.images[index]) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func decodeImage(_ source: String) -> UIImage? {
        guard source.hasPrefix("data:"), let comma = source.firstIndex(of: ",") else { return nil }
        let base64 = String(source[source.index(after: comma)...])
        guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else { return nil }
        return UIImage(data: data)
    }
}
