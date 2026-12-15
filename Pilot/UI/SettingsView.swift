import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var bridge: TraeBridge
    @State private var isScanning = false

    var body: some View {
        Form {
            Section("连接") {
                TextField("电脑 IP", text: $bridge.host)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("端口", text: $bridge.port)
                    .keyboardType(.numberPad)

                LabeledContent("状态") {
                    switch bridge.state {
                    case .connected:
                        Text("已连接")
                            .foregroundStyle(.green)
                    case .connecting:
                        Text("连接中…")
                            .foregroundStyle(.secondary)
                    case .failed(let message):
                        Text(message)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    case .disconnected:
                        Text("未连接")
                            .foregroundStyle(.secondary)
                    }
                }

                Button(isScanning ? "正在查找…" : "自动查找电脑") {
                    Task {
                        isScanning = true
                        let hits = await LanScanner.scan(port: bridge.portValue)
                        isScanning = false
                        if let first = hits.first {
                            bridge.host = first
                        }
                    }
                }
                .disabled(isScanning)

                if bridge.state.isConnected {
                    Button("断开连接", role: .destructive) {
                        bridge.disconnect()
                    }
                } else {
                    Button("重新连接") {
                        Task { await bridge.connect() }
                    }
                    .disabled(bridge.normalizedHost.isEmpty)
                }
            }

            Section("页面") {
                LabeledContent("当前页面", value: bridge.pageTitle.isEmpty ? "未连接" : bridge.pageTitle)
                Button("运行连接诊断") {
                    Task { await bridge.runDiagnostics() }
                }
                if !bridge.diagnostics.isEmpty {
                    Text(bridge.diagnostics)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            Section("关于") {
                LabeledContent("版本", value: "1.0.0")
                Text("Pilot 通过局域网直接读取电脑上 TRAE 的界面，不经过任何服务器，也不会把聊天内容发送到别处。电脑端不需要安装额外软件，退出遥控模式即可完全断开。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}
