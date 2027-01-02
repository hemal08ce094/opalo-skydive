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

/// The steps for starting without Wi-Fi, in order.
enum AwayStep: Int, Comparable {
    case start = 1, airplaneOn, airplaneOff
    static func < (a: AwayStep, b: AwayStep) -> Bool { a.rawValue < b.rawValue }
}

/// Words for the wait between Start and a live session.
enum StartWait {
    case connecting, airplaneOn, airplaneWait, airplaneOff

    /// `asking` is true once the local VPN is up: it can’t start in Airplane Mode, so nobody is asked sooner.
    static func now(reached: Bool, asking: Bool, wifi: Bool, mobile: Bool) -> StartWait {
        if reached { return .airplaneOff }
        guard asking, !wifi else { return .connecting }
        return mobile ? .airplaneOn : .airplaneWait
    }
    var title: String {
        switch self {
        case .connecting: "Getting ready…"
        case .airplaneOn: "Turn on Airplane Mode"
        case .airplaneWait: "Connecting…"
        case .airplaneOff: "Turn off Airplane Mode"
        }
    }
    var detail: String {
        switch self {
        case .connecting: "Keep your iPhone upright while Opalo connects."
        case .airplaneOn: "Swipe down from the top right corner to open Control Center. Joining Wi-Fi works too."
        case .airplaneWait: "Leave Airplane Mode on for a moment."
        case .airplaneOff: "Opalo is connected. Your session starts when you’re back online."
        }
    }
    var step: AwayStep { self == .airplaneOff ? .airplaneOff : .airplaneOn }
}
