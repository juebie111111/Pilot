import Foundation
import Speech
import AVFoundation

/// 使用 iOS 自带的语音识别，把说的话实时变成输入框文字。
/// 识别任务结束时自动续接，不会说一半就停；文字更新做了节流，滚动更顺。
@MainActor
final class VoiceInput: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var transcript = ""
    @Published private(set) var errorText: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var committedText = ""
    private var latestPartial = ""
    private var shouldRun = false
    private var restarting = false
    private var lastUpdate = Date.distantPast
    private var beginTime = Date.distantPast
    private var fastFailures = 0

    func start() async {
        guard !isRecording else { return }
        guard await requestPermission() else {
            errorText = "需要麦克风和语音识别权限，请在系统设置里打开"
            return
        }

        shouldRun = true
        committedText = ""
        latestPartial = ""
        transcript = ""
        errorText = nil

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement,
                                         options: [.duckOthers, .allowBluetoothHFP])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.request?.append(buffer)
            }
            engine.prepare()
            try engine.start()
            isRecording = true
            beginRecognition()
        } catch {
            errorText = "麦克风启动失败：\(error.localizedDescription)"
            cleanup()
        }
    }

    func stop() {
        guard shouldRun || isRecording else { return }
        shouldRun = false
        isRecording = false

        // 先把界面立刻切回来，音频资源的收尾放到后台，避免点停止后卡一下。
        let currentEngine = engine
        let currentRequest = request
        let currentTask = task
        request = nil
        task = nil

        DispatchQueue.global(qos: .userInitiated).async {
            if currentEngine.isRunning {
                currentEngine.stop()
            }
            currentEngine.inputNode.removeTap(onBus: 0)
            currentRequest?.endAudio()
            currentTask?.cancel()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func clearError() {
        errorText = nil
    }

    private func beginRecognition() {
        guard shouldRun else { return }
        let newRequest = SFSpeechAudioBufferRecognitionRequest()
        newRequest.shouldReportPartialResults = true
        newRequest.taskHint = .dictation
        if #available(iOS 16.0, *) {
            newRequest.addsPunctuation = true
        }
        if recognizer?.supportsOnDeviceRecognition == true {
            newRequest.requiresOnDeviceRecognition = true
        }
        request = newRequest
        beginTime = Date()

        task = recognizer?.recognitionTask(with: newRequest) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.shouldRun else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    if result.isFinal {
                        self.commit(text)
                        self.restart()
                    } else {
                        self.publish(text)
                    }
                }
                if error != nil {
                    self.restart()
                }
            }
        }
    }

    private func publish(_ partial: String) {
        let now = Date()
        guard now.timeIntervalSince(lastUpdate) > 0.16 else { return }
        lastUpdate = now
        latestPartial = partial
        let combined = (committedText + partial).trimmingCharacters(in: .whitespacesAndNewlines)
        if combined != transcript {
            transcript = combined
        }
    }

    private func commit(_ finalText: String) {
        let piece = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !piece.isEmpty {
            committedText += piece
        }
        latestPartial = ""
        transcript = committedText
    }

    /// 识别服务会在一句话结束后自动收尾，这里立刻续接一个新任务，保持连续说话不中断。
    private func restart() {
        guard shouldRun, !restarting else { return }

        if Date().timeIntervalSince(beginTime) < 0.5 {
            fastFailures += 1
        } else {
            fastFailures = 0
        }
        if fastFailures > 8 {
            shouldRun = false
            cleanup()
            errorText = "语音识别反复中断，请重新点一次麦克风"
            return
        }

        restarting = true

        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard self.shouldRun else { return }
            self.restarting = false
            self.beginRecognition()
        }
    }

    private func cleanup() {
        isRecording = false
        if engine.isRunning {
            engine.stop()
        }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func requestPermission() async -> Bool {
        let speechGranted = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speechGranted else { return false }

        return await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}
