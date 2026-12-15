import Foundation

struct CDPTarget: Decodable {
    let id: String
    let type: String?
    let title: String?
    let url: String?
    let webSocketDebuggerUrl: String?
}

enum TraeDiscovery {
    static func targets(host: String, port: Int) async throws -> [CDPTarget] {
        guard let url = URL(string: "http://\(host):\(port)/json/list") else {
            throw CDPError.badURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw CDPError.rpc("电脑返回 HTTP \(http.statusCode)，请确认遥控模式已启动")
            }
            return try JSONDecoder().decode([CDPTarget].self, from: data)
        } catch let error as CDPError {
            throw error
        } catch {
            throw CDPError.rpc("连不上 \(host):\(port)。请确认手机和电脑在同一个 Wi-Fi，且电脑上已经运行遥控模式")
        }
    }

    static func pick(_ targets: [CDPTarget]) -> CDPTarget? {
        let pages = targets.filter { !($0.webSocketDebuggerUrl ?? "").isEmpty }
        if let workbench = pages.first(where: { ($0.url ?? "").contains("workbench") }) {
            return workbench
        }
        if let trae = pages.first(where: { ($0.title ?? "").localizedCaseInsensitiveContains("trae") }) {
            return trae
        }
        return pages.first
    }
}

@MainActor
final class TraeBridge: ObservableObject {
    @Published private(set) var state: ConnectionState = .disconnected
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var sessions: [TraeSession] = []
    @Published private(set) var isStreaming = false
    @Published private(set) var pageTitle = ""
    @Published private(set) var diagnostics = ""
    @Published private(set) var credits = ""
    @Published var host: String = ""
    @Published var port: String = "9222"

    private let cdp = CDPClient()
    private var pollTask: Task<Void, Never>?
    private var tick = 0
    private var attempt = 0
    private var previousLastText = ""
    private var lastSentPrompt = ""
    private var imageCache: [String: String] = [:]
    private var lastWireMessages: [WireMessage] = []
    private let defaults = UserDefaults.standard

    init() {
        host = defaults.string(forKey: "pilot.host") ?? ""
        port = defaults.string(forKey: "pilot.port") ?? "9222"
        cdp.onDisconnect = { [weak self] error in
            Task { @MainActor in
                guard let self, self.state.isConnected else { return }
                self.stopPolling()
                self.state = .failed(error?.localizedDescription ?? "电脑端的连接已断开")
            }
        }
    }

    // MARK: - 连接

    var normalizedHost: String {
        var value = host.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.replacingOccurrences(of: "http://", with: "")
        value = value.replacingOccurrences(of: "https://", with: "")
        value = value.replacingOccurrences(of: "ws://", with: "")
        if let slash = value.firstIndex(of: "/") {
            value = String(value[value.startIndex..<slash])
        }
        if let colon = value.lastIndex(of: ":"), value.filter({ $0 == ":" }).count == 1 {
            value = String(value[value.startIndex..<colon])
        }
        return value
    }

    var portValue: Int {
        Int(port.trimmingCharacters(in: .whitespaces)) ?? 9222
    }

    func connect() async {
        guard !state.isBusy else { return }
        stopPolling()
        cdp.disconnect()

        attempt += 1
        let current = attempt

        let targetHost = normalizedHost
        guard !targetHost.isEmpty else {
            state = .failed("先填写电脑的 IP 地址")
            return
        }

        saveSettings()
        state = .connecting
        messages = []
        previousLastText = ""
        lastSentPrompt = ""

        do {
            let targets = try await TraeDiscovery.targets(host: targetHost, port: portValue)
            guard attempt == current else { return }
            guard let target = TraeDiscovery.pick(targets) else {
                throw CDPError.rpc("TRAE 已启动，但没有找到可控制的页面")
            }
            guard var wsString = target.webSocketDebuggerUrl, let parsed = URL(string: wsString) else {
                throw CDPError.rpc("没有拿到可用的调试地址")
            }
            if var components = URLComponents(url: parsed, resolvingAgainstBaseURL: false) {
                components.host = targetHost
                components.port = portValue
                wsString = components.url?.absoluteString ?? wsString
            }
            guard let wsURL = URL(string: wsString) else { throw CDPError.badURL }

            try await cdp.connect(to: wsURL)
            guard attempt == current else {
                cdp.disconnect()
                return
            }
            state = .connected
            pageTitle = target.title ?? "TRAE"
            startPolling()
            await refreshState()
        } catch {
            guard attempt == current else { return }
            cdp.disconnect()
            state = .failed(error.localizedDescription)
        }
    }

    func disconnect() {
        attempt += 1
        stopPolling()
        cdp.disconnect()
        state = .disconnected
    }

    func saveSettings() {
        defaults.set(host, forKey: "pilot.host")
        defaults.set(port, forKey: "pilot.port")
    }

    // MARK: - 发送

    func sendPrompt(_ text: String) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard state.isConnected else { throw CDPError.notConnected }

        guard let focusJSON = try await evaluate(TraeJS.focusComposer),
              let focus = decode(FocusResult.self, from: focusJSON),
              focus.ok, let x = focus.x, let y = focus.y else {
            throw CDPError.rpc("没有找到 TRAE 的输入框，请确认电脑上对话面板已经打开")
        }

        let click: [String: Any] = ["x": x, "y": y, "button": "left", "clickCount": 1]
        var press = click; press["type"] = "mousePressed"
        var release = click; release["type"] = "mouseReleased"
        _ = try await cdp.send("Input.dispatchMouseEvent", press, timeout: 5)
        _ = try await cdp.send("Input.dispatchMouseEvent", release, timeout: 5)
        _ = try await cdp.send("Input.insertText", ["text": trimmed], timeout: 5)

        var sent = false
        for _ in 0..<9 {
            try await Task.sleep(nanoseconds: 180_000_000)
            if let json = try? await evaluate(TraeJS.clickSend),
               let data = json.data(using: .utf8),
               let result = try? JSONDecoder().decode(ClickResult.self, from: data),
               result.ok {
                sent = true
                break
            }
            if Task.isCancelled { break }
        }
        if !sent {
            try await pressEnter()
        }

        try await Task.sleep(nanoseconds: 650_000_000)
        if let json = try? await evaluate(TraeJS.composerLength),
           let data = json.data(using: .utf8),
           let result = try? JSONDecoder().decode(ComposerLength.self, from: data),
           result.length > 0 {
            throw CDPError.rpc("消息没有发到电脑上，请再点一次发送")
        }

        lastSentPrompt = trimmed
        messages.append(ChatMessage(id: "local", role: .user, text: trimmed))
        isStreaming = true
        await refreshState()
    }

    func stopGenerating() async {
        guard state.isConnected else { return }
        _ = try? await evaluate(TraeJS.clickStop)
        await refreshState()
    }

    func selectSession(at index: Int) async {
        guard state.isConnected else { return }
        _ = try? await evaluate(TraeJS.clickSession(index: index))
        await refreshState()
        await refreshSessions()
    }

    // MARK: - 轮询

    private func startPolling() {
        stopPolling()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshState()
                self.tick += 1
                if self.tick % 6 == 0 {
                    await self.refreshSessions()
                    await self.refreshCredits()
                }
                try? await Task.sleep(nanoseconds: 900_000_000)
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func refreshState() async {
        guard state.isConnected else { return }
        do {
            guard let json = try await evaluate(TraeJS.readState),
                  let wire = decode(WireState.self, from: json) else { return }
            apply(wire)
            await resolveImages()
        } catch {
            // 单次读取失败不打断连接
        }
    }

    func refreshSessions() async {
        guard state.isConnected else { return }
        guard let json = try? await evaluate(TraeJS.readSessions) else { return }
        guard let wire = decode(WireSessions.self, from: json) else { return }
        sessions = (wire.sessions ?? []).map {
            TraeSession(id: $0.id, title: $0.title, subtitle: $0.subtitle ?? "", isActive: $0.active ?? false)
        }
    }

    func refreshCredits() async {
        guard state.isConnected else { return }
        guard let json = try? await evaluate(TraeJS.readCredits) else { return }
        guard let wire = decode(WireCredits.self, from: json) else { return }
        if let value = wire.credits, !value.isEmpty {
            credits = value
        }
    }

    func runDiagnostics() async {
        do {
            diagnostics = try await evaluate(TraeJS.diagnose) ?? "没有返回内容"
        } catch {
            diagnostics = error.localizedDescription
        }
    }

    private func apply(_ wire: WireState) {
        pageTitle = wire.title ?? pageTitle
        let incoming = wire.messages ?? []
        lastWireMessages = incoming

        messages = incoming.enumerated().map { index, item in
            ChatMessage(
                id: "\(index)",
                role: resolveRole(item),
                text: item.text,
                images: (item.images ?? []).map { imageCache[$0] ?? $0 }
            )
        }

        let lastText = incoming.last?.text ?? ""
        if lastText != previousLastText {
            previousLastText = lastText
            if wire.stop == true { isStreaming = true }
        }
        if wire.stop == true {
            isStreaming = true
        } else if isStreaming && lastText == previousLastText {
            isStreaming = false
        }
    }

    /// 把回答里的图片转成 data URL，这样手机上就能直接显示电脑截图。
    private func resolveImages() async {
        let pending = Set(lastWireMessages.flatMap { $0.images ?? [] })
            .filter { !$0.hasPrefix("data:") && imageCache[$0] == nil }
        guard !pending.isEmpty else { return }

        var fetched = false
        for source in pending {
            if imageCache.count >= 16 { break }
            if let raw = try? await evaluate(TraeJS.fetchImageDataURL(source), timeout: 25),
               let value = raw, value.hasPrefix("data:") {
                imageCache[source] = value
                fetched = true
            }
        }
        guard fetched else { return }

        messages = lastWireMessages.enumerated().map { index, item in
            ChatMessage(
                id: "\(index)",
                role: resolveRole(item),
                text: item.text,
                images: (item.images ?? []).map { imageCache[$0] ?? $0 }
            )
        }
    }

    private func resolveRole(_ item: WireMessage) -> ChatMessage.Role {
        switch item.role {
        case "user":
            return .user
        case "assistant":
            return .assistant
        default:
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !lastSentPrompt.isEmpty && text == lastSentPrompt {
                return .user
            }
            return .assistant
        }
    }

    // MARK: - 底层

    private func evaluate(_ expression: String, timeout: TimeInterval = 8) async throws -> String? {
        let result = try await cdp.send("Runtime.evaluate", [
            "expression": expression,
            "returnByValue": true,
            "awaitPromise": true,
            "userGesture": true
        ], timeout: timeout)

        guard let dict = result as? [String: Any] else { return nil }
        if let exception = dict["exceptionDetails"] as? [String: Any] {
            let text = exception["text"] as? String ?? "页面脚本执行失败"
            throw CDPError.rpc(text)
        }
        return (dict["result"] as? [String: Any])?["value"] as? String
    }

    private func pressEnter() async throws {
        let base: [String: Any] = [
            "windowsVirtualKeyCode": 13,
            "nativeVirtualKeyCode": 13,
            "key": "Enter",
            "code": "Enter"
        ]
        var down = base
        down["type"] = "keyDown"
        down["text"] = "\r"
        down["unmodifiedText"] = "\r"
        var up = base
        up["type"] = "keyUp"
        _ = try await cdp.send("Input.dispatchKeyEvent", down, timeout: 5)
        _ = try await cdp.send("Input.dispatchKeyEvent", up, timeout: 5)
    }

    private func decode<T: Decodable>(_ type: T.Type, from json: String) -> T? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

private struct FocusResult: Decodable {
    let ok: Bool
    let x: Double?
    let y: Double?
}

private struct ClickResult: Decodable {
    let ok: Bool
    let reason: String?
}

private struct ComposerLength: Decodable {
    let length: Int
}

private struct WireMessage: Decodable {
    let id: String
    let role: String
    let text: String
    let images: [String]?
}

private struct WireState: Decodable {
    let messages: [WireMessage]?
    let stop: Bool?
    let title: String?
    let url: String?
    let error: String?
}

private struct WireSessions: Decodable {
    let sessions: [WireSession]?
    let error: String?
}

private struct WireSession: Decodable {
    let id: String
    let title: String
    let subtitle: String?
    let active: Bool?
}

private struct WireCredits: Decodable {
    let credits: String?
}
