import SwiftUI

struct ConnectView: View {
    @EnvironmentObject private var bridge: TraeBridge
    @State private var isScanning = false
    @State private var scanMessage: String?
    @FocusState private var hostFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 32)

            VStack(spacing: 12) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 46, weight: .light))
                    .symbolRenderingMode(.hierarchical)
                Text("Pilot")
                    .font(.largeTitle.bold())
                Text("在手机上遥控电脑里的 TRAE")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 34)

            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "desktopcomputer")
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                    TextField("电脑 IP，例如 192.168.1.8", text: $bridge.host)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($hostFocused)
                        .submitLabel(.go)
                        .onSubmit { Task { await bridge.connect() } }
                }

                Divider()

                HStack(spacing: 12) {
                    Image(systemName: "number")
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                    TextField("端口 9222", text: $bridge.port)
                        .keyboardType(.numberPad)
                }
            }
            .padding(18)
            .pilotGlass(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, 22)

            VStack(spacing: 8) {
                Button {
                    hostFocused = false
                    Task { await bridge.connect() }
                } label: {
                    Text("连接")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(bridge.normalizedHost.isEmpty)

                Button {
                    Task { await autoFind() }
                } label: {
                    HStack(spacing: 6) {
                        if isScanning {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(isScanning ? "正在同一 Wi-Fi 内查找…" : "自动查找电脑")
                            .font(.subheadline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .disabled(isScanning)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)

            VStack(spacing: 8) {
                if case .failed(let message) = bridge.state {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                if let scanMessage {
                    Text(scanMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 16)

            Spacer()

            Text("先在电脑上双击「启动遥控模式.bat」，手机与电脑保持同一个 Wi-Fi")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
                .padding(.bottom, 16)
        }
    }

    private func autoFind() async {
        isScanning = true
        scanMessage = nil
        let hits = await LanScanner.scan(port: bridge.portValue)
        isScanning = false
        if let first = hits.first {
            bridge.host = first
            scanMessage = "找到 \(first)，正在连接"
            await bridge.connect()
        } else {
            scanMessage = "没有找到电脑。请确认遥控模式已启动，且手机和电脑在同一个 Wi-Fi"
        }
    }
}

struct ConnectingView: View {
    @EnvironmentObject private var bridge: TraeBridge

    var body: some View {
        VStack(spacing: 18) {
            ProgressView()
                .controlSize(.large)
            Text("正在连接 \(bridge.normalizedHost)")
                .font(.headline)
            Text("首次连接时请允许 Pilot 访问本地网络")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("取消") {
                bridge.disconnect()
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .padding(24)
    }
}
