import Foundation

enum CDPError: LocalizedError {
    case badURL
    case notConnected
    case timeout
    case rpc(String)
    case encode

    var errorDescription: String? {
        switch self {
        case .badURL:
            return "地址格式不正确"
        case .notConnected:
            return "与电脑的连接已断开"
        case .timeout:
            return "电脑没有响应，请确认遥控模式仍在运行"
        case .rpc(let message):
            return message
        case .encode:
            return "指令编码失败"
        }
    }
}

/// 通过 Chrome DevTools Protocol 与电脑上的 TRAE 通信。
/// 只依赖 URLSessionWebSocketTask，不需要电脑端安装任何软件。
final class CDPClient: NSObject {
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var nextID = 0
    private var pending: [Int: (Result<Any?, Error>) -> Void] = [:]
    private var openWaiter: ((Result<Void, Error>) -> Void)?
    private let lock = NSLock()
    private var closed = false

    var onDisconnect: ((Error?) -> Void)?
    var onEvent: ((String, [String: Any]) -> Void)?

    var isOpen: Bool {
        task?.state == .running
    }

    func connect(to url: URL) async throws {
        disconnect()
        closed = false

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        let newSession = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        session = newSession

        let newTask = newSession.webSocketTask(with: url)
        task = newTask

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock()
            openWaiter = { continuation.resume(with: $0) }
            lock.unlock()
            newTask.resume()
            receiveLoop()
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) { [weak self] in
                self?.finishOpen(.failure(CDPError.timeout))
            }
        }

        _ = try? await send("Runtime.enable", timeout: 5)
    }

    func disconnect() {
        closed = true
        let oldTask = task
        let oldSession = session
        task = nil
        session = nil
        oldTask?.cancel(with: .normalClosure, reason: nil)
        oldSession?.invalidateAndCancel()
        finishOpen(.failure(CDPError.notConnected))
        failAll(CDPError.notConnected)
    }

    func send(_ method: String, _ params: [String: Any] = [:], timeout: TimeInterval = 20) async throws -> Any? {
        guard let currentTask = task, currentTask.state == .running, !closed else {
            throw CDPError.notConnected
        }

        lock.lock()
        nextID += 1
        let id = nextID
        lock.unlock()

        let payload: [String: Any] = ["id": id, "method": method, "params": params]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else {
            throw CDPError.encode
        }

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any?, Error>) in
            lock.lock()
            pending[id] = { continuation.resume(with: $0) }
            lock.unlock()

            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.complete(id, .failure(CDPError.timeout))
            }

            currentTask.send(.string(text)) { [weak self] error in
                if let error {
                    self?.complete(id, .failure(error))
                }
            }
        }
    }

    // MARK: - Private

    private func receiveLoop() {
        guard let currentTask = task else { return }
        currentTask.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.finishOpen(.failure(error))
                self.failAll(error)
                self.notifyDisconnect(error)
            case .success(let message):
                switch message {
                case .string(let text):
                    self.handle(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        self.handle(text)
                    }
                @unknown default:
                    break
                }
                if self.task != nil, !self.closed {
                    self.receiveLoop()
                }
            }
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        if let id = object["id"] as? Int {
            if let error = object["error"] as? [String: Any] {
                let message = error["message"] as? String ?? "电脑返回了未知错误"
                complete(id, .failure(CDPError.rpc(message)))
            } else {
                complete(id, .success(object["result"]))
            }
            return
        }

        if let method = object["method"] as? String {
            let params = object["params"] as? [String: Any] ?? [:]
            onEvent?(method, params)
        }
    }

    private func complete(_ id: Int, _ result: Result<Any?, Error>) {
        lock.lock()
        let callback = pending.removeValue(forKey: id)
        lock.unlock()
        callback?(result)
    }

    private func failAll(_ error: Error) {
        lock.lock()
        let callbacks = pending
        pending.removeAll()
        lock.unlock()
        for callback in callbacks.values {
            callback(.failure(error))
        }
    }

    private func finishOpen(_ result: Result<Void, Error>) {
        lock.lock()
        let waiter = openWaiter
        openWaiter = nil
        lock.unlock()
        waiter?(result)
    }

    private func notifyDisconnect(_ error: Error?) {
        guard !closed else { return }
        closed = true
        DispatchQueue.main.async { [weak self] in
            self?.onDisconnect?(error)
        }
    }
}

extension CDPClient: URLSessionWebSocketDelegate {
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        finishOpen(.success(()))
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        let error = CDPError.rpc("电脑端的遥控连接已关闭")
        finishOpen(.failure(error))
        failAll(error)
        notifyDisconnect(error)
    }
}
