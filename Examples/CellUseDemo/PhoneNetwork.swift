// Copyright © 2026 Hemal Modi. All rights reserved.

import Network
import Observation

/// What the phone is online with. iOS turns its own control service away on mobile data
/// alone, but answers in Airplane Mode, and an open session can outlive the switch back.
@MainActor @Observable final class PhoneNetwork {
    static let shared = PhoneNetwork()
    private(set) var wifi = true { didSet { if wifi != oldValue { SessionTrace.add("network is now \(word)") } } }
    private(set) var mobile = false { didSet { if mobile != oldValue { SessionTrace.add("network is now \(word)") } } }
    var online: Bool { wifi || mobile }
    var onlyMobile: Bool { mobile && !wifi }
    /// One fixed word, for anonymous statistics.
    var word: String { wifi ? "wifi" : mobile ? "mobile" : "offline" }
    @ObservationIgnored private let monitors = [NWPathMonitor(requiredInterfaceType:.wifi),NWPathMonitor(requiredInterfaceType:.cellular)]

    private init() {
        monitors[0].pathUpdateHandler = { path in let up = path.status == .satisfied; Task { @MainActor in PhoneNetwork.shared.wifi = up } }
        monitors[1].pathUpdateHandler = { path in let up = path.status == .satisfied; Task { @MainActor in PhoneNetwork.shared.mobile = up } }
        monitors.forEach { $0.start(queue:.main) }
    }
}

/// Words for the wait between Start and a live session.
enum StartWait {
    case connecting, airplaneOn, airplaneOff

    static func now(reached: Bool, slow: Bool, onlyMobile: Bool) -> StartWait {
        reached ? .airplaneOff : slow && onlyMobile ? .airplaneOn : .connecting
    }
    var title: String {
        switch self {
        case .connecting: "Getting ready…"
        case .airplaneOn: "Turn on Airplane Mode"
        case .airplaneOff: "Turn off Airplane Mode"
        }
    }
    var detail: String {
        switch self {
        case .connecting: "Keep your iPhone upright while Opalo connects."
        case .airplaneOn: "iOS blocks phone control while you’re on mobile data. Turn on Airplane Mode in Control Center for a moment, or join Wi-Fi."
        case .airplaneOff: "Opalo is connected to this iPhone. It needs the internet to start."
        }
    }
}
