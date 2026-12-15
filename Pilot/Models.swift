import Foundation

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case failed(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var isBusy: Bool {
        if case .connecting = self { return true }
        return false
    }
}

struct ChatMessage: Identifiable, Equatable {
    enum Role {
        case user
        case assistant
    }

    let id: String
    var role: Role
    var text: String
    var images: [String] = []
}

struct TraeSession: Identifiable, Equatable {
    let id: String
    var title: String
    var subtitle: String
    var isActive: Bool
}
