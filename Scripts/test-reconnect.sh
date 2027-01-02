#!/bin/bash
# Copyright © 2026 Hemal Modi. All rights reserved.
set -eu
# Starting a display stream has coincided with system-wide mic silence.
# Require explicit screenshots at every app-side client construction site.
calls=$(grep -h 'NativeSessionClient.deviceHubLive(' Examples/CellUseDemo/*.swift)
test -n "$calls"
if echo "$calls" | grep -vF 'NativeSessionClient.deviceHubLive(probeScreenshots: true)'; then
    echo "Unexpected screen transport" >&2
    exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Compile the production coordinator against a deterministic phone and tunnel.
sed -e '/^import DeviceHub/d' -e '/^import NetworkExtension/d' -e 's/UserDefaults.standard/MockDefaults.shared/g' Examples/CellUseDemo/GlideReconnect.swift > "$tmp/reconnect.swift"
cat > "$tmp/test.swift" <<'SWIFT'
import Foundation
@MainActor final class MockDefaults {
    static let shared = MockDefaults()
    var values = [String:Any]()
    func string(forKey key:String) -> String? { values[key] as? String }
    func set(_ value:Any,forKey key:String) { values[key] = value }
}
struct DeviceSummary {
    struct ID: Equatable { let rawValue:String }
    enum State { case reachable, unavailable }
    let id:ID
    var reachability:State = .reachable
}
struct Frame {
    struct Metadata {
        enum Orientation { case portrait, landscape }
        var receivedAt = Date()
        var orientation = Orientation.portrait
    }
    var metadata = Metadata()
    var isUpright:Bool { metadata.orientation == .portrait }
}
enum SessionTrace { static func add(_ line: String) {} }
enum NEVPNStatus: Int { case connected = 3, disconnected = 1, disconnecting = 5 }
@MainActor final class Tunnel {
    var calls = 0
    var status = NEVPNStatus.connected
    var stops = 0
    func disconnect() { stops += 1 }
    func connect(displayName:String) async throws { calls += 1 }
}
@MainActor final class ProbeModel {
    struct Agent { var active = false }
    var agentRun:Agent?
    var latestFrame:Frame?
    var hasSession = false, pairing = false, connecting = false, closing = false
    var initialized = false, backgrounded = false, canStart = true, discoveryActive = false
    var phoneReady:Bool { hasSession && latestFrame?.isUpright == true }
    let localConnection = Tunnel()
    var devices = [DeviceSummary(id:.init(rawValue:"one"))]
    var opened:String?
    var fail = false
    var awayFromWiFi = false
    var status = NEVPNStatus.connected
    var stops = 0
    /// Attempts that fail before one works, checks the phone turns down, and a picture that never comes.
    var failures = 0, refusing = false, refused = 0, person = false, attempts = 0, searches = 0
    var needsPerson:Bool { person }
    func pairingMark() async -> Int { refused }
    func pairingRefusals(after mark:Int) async -> Int { refused-mark }
    func restartDiscovery() async { searches += 1; discoveryActive = true; if refusing { refused += 1 } }
    func stop() async { stops += 1; discoveryActive = false; hasSession = false; latestFrame = nil }
    func prepare() async { initialized = true }
    func startDiscovery() { discoveryActive = true }
    func connect(to device:DeviceSummary) {
        opened = device.id.rawValue
        attempts += 1
        if failures > 0 { failures -= 1; return }
        if !fail { hasSession = true; latestFrame = Frame() }
    }
}
@main struct Test {
    @MainActor static func main() async throws {
        // A phone on its side is turned away. Both Duo screens work either way up.
        assert(ScreenShape.isUpright(width:1206,height:2622) && !ScreenShape.isUpright(width:2622,height:1206))
        for (w,h) in [(1398,2034),(2034,1398),(2007,2853),(2853,2007)] { assert(ScreenShape.isUpright(width:w,height:h)) }
        assert(!ScreenShape.isUpright(width:0,height:0))
        assert(ScreenShape.canvas(CGSize(width:1206,height:2622)) == CGSize(width:720,height:1566))
        let whole = CGRect(x:0,y:0,width:1,height:1), square = ScreenShape.canvas(CGSize(width:2853,height:2007))
        assert(square == CGSize(width:1440,height:1440) && square == ScreenShape.canvas(CGSize(width:1398,height:2034)))
        assert(ScreenShape.place(CGSize(width:1206,height:2622),on:CGSize(width:720,height:1566)) == whole)
        for (w,h) in [(1398.0,2034.0),(2034,1398),(2007,2853),(2853,2007)] {
            let place = ScreenShape.place(CGSize(width:w,height:h),on:square)
            assert(abs(place.width/place.height-w/h) < 0.001 && max(place.width,place.height) == 1)
            assert(abs(place.midX-0.5) < 1e-9 && abs(place.midY-0.5) < 1e-9)
        }
        let model = ProbeModel()
        try await model.restorePhone()
        precondition(model.opened == "one" && model.readyToStream)
        try await model.restorePhone()
        precondition(model.localConnection.calls == 1)
        model.latestFrame = nil
        Task { @MainActor in model.latestFrame = Frame() }
        try await model.restorePhone()
        precondition(model.localConnection.calls == 1)
        model.latestFrame?.metadata.receivedAt = .distantPast
        model.devices.insert(.init(id:.init(rawValue:"two")),at:0)
        try await model.restorePhone()
        precondition(model.localConnection.calls == 2 && model.opened == "one")
        await model.stop()
        model.opened = nil
        model.devices.removeLast()
        do { try await model.restorePhone(); fatalError() } catch GlideReconnectError.choose {}
        precondition(model.opened == nil)
        MockDefaults.shared.values = [:]
        model.devices.append(.init(id:.init(rawValue:"three")))
        do { try await model.restorePhone(); fatalError() } catch GlideReconnectError.choose {}
        model.devices.removeLast()
        model.devices[0].reachability = .unavailable
        let task = Task { try await model.restorePhone() }
        try await Task.sleep(for:.milliseconds(70))
        task.cancel()
        do { try await task.value; fatalError() } catch is CancellationError {}
        precondition(model.opened == nil)
        model.devices[0].reachability = .reachable
        model.fail = true
        do { try await model.restorePhone(); fatalError() } catch GlideReconnectError.unavailable {}
        model.devices = []
        do { try await model.restorePhone(); fatalError() } catch GlideReconnectError.pairing {}
        let idle = ProbeModel()
        idle.initialized = true
        idle.discoveryActive = false
        try await idle.restorePhone()
        precondition(idle.stops == 0 && idle.readyToStream)
        await idle.stop()
        try await idle.restorePhone()
        precondition(idle.readyToStream && idle.opened == "one")
        // Two failed connections, then one that works.
        let shaky = ProbeModel()
        shaky.failures = 2
        try await shaky.restorePhone()
        precondition(shaky.readyToStream && shaky.attempts == 3 && shaky.searches == 2)
        // A problem only the person can solve isn’t retried.
        let locked = ProbeModel()
        locked.fail = true; locked.person = true
        do { try await locked.restorePhone(); fatalError() } catch GlideReconnectError.unavailable {}
        precondition(locked.attempts == 1)
        // A pairing the phone turns down twice needs a new code, and soon.
        let old = ProbeModel()
        old.devices[0].reachability = .unavailable
        old.refusing = true
        let begun = ContinuousClock.now
        do { try await old.restorePhone(); fatalError() } catch GlideReconnectError.pairing {}
        precondition(old.attempts == 0 && begun.duration(to:.now) < .seconds(15))
        precondition(old.localConnection.stops == 1)
        // Off Wi-Fi, the VPN is left running: it may not start again without a network.
        let away = ProbeModel()
        away.awayFromWiFi = true
        away.devices[0].reachability = .unavailable
        let search = Task { try await away.restorePhone() }
        try await Task.sleep(for:.seconds(7))
        precondition(away.searches == 1 && away.localConnection.stops == 0)
        away.devices[0].reachability = .reachable
        try await search.value
        precondition(away.readyToStream)
        // The words follow the network, and never ask for Airplane Mode on Wi-Fi.
        func wait(_ reached: Bool, _ asking: Bool, _ wifi: Bool, _ mobile: Bool) -> StartWait { .now(reached:reached,asking:asking,wifi:wifi,mobile:mobile) }
        precondition(wait(false,false,false,true) == .connecting)
        precondition(wait(false,true,false,true) == .airplaneOn)
        precondition(wait(false,true,false,false) == .airplaneWait)
        precondition(wait(false,true,true,true) == .connecting)
        precondition(wait(true,true,false,false) == .airplaneOff)
        precondition(AwayStep.start < wait(false,true,false,true).step && wait(false,true,false,false).step < wait(true,true,false,false).step)
        print("Reconnect, cancellation and repeated screenshot sessions passed")
    }
}
SWIFT
swiftc -swift-version 6 "$tmp/reconnect.swift" Examples/CellUseDemo/ScreenShape.swift Examples/CellUseDemo/PhoneNetwork.swift "$tmp/test.swift" -o "$tmp/test"
"$tmp/test"
