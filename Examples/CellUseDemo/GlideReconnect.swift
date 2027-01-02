// Copyright © 2026 Hemal Modi. All rights reserved.
// Includes parts of cell-use by Raynan Wuyep and contributors, Apache License 2.0.

import Foundation
import DeviceHubCore
import DeviceHubMedia
import NetworkExtension

enum GlideReconnectError: Error {
    case tunnel, unavailable, choose, pairing, network, portrait, busy
}

@MainActor extension ProbeModel {
    var readyToStream: Bool {
        guard phoneReady, let frame = latestFrame else { return false }
        return (0...1.5).contains(-frame.metadata.receivedAt.timeIntervalSinceNow)
    }

    // Called only following an explicit Start. Never start pairing here.
    func restorePhone() async throws {
        try Task.checkCancellation()
        if readyToStream { return }
        guard agentRun?.active != true, !pairing else { throw GlideReconnectError.busy }
        // Allow a returning foreground session to deliver its next frame.
        for _ in 0..<10 where closing || hasSession || connecting {
            try await Task.sleep(for:.milliseconds(150))
            if readyToStream { return }
        }
        guard !closing else { throw GlideReconnectError.busy }
        // Stop already closed the transport. Keep the idle paired client.
        if hasSession || connecting || discoveryActive { await stop() }
        try Task.checkCancellation()
        do { try await localConnection.connect(displayName:"Opalo") }
        catch { try Task.checkCancellation(); throw GlideReconnectError.tunnel }
        try Task.checkCancellation()
        await prepare()
        try Task.checkCancellation()
        guard initialized else { throw GlideReconnectError.network }
        startDiscovery()
        let saved = UserDefaults.standard.string(forKey:"glide.lastPhone")
        for _ in 0..<60 where devices.isEmpty {
            try await Task.sleep(for:.milliseconds(40))
        }
        try Task.checkCancellation()
        guard !devices.isEmpty else { throw GlideReconnectError.pairing }
        let selected: DeviceSummary
        if let saved, let match = devices.first(where:{ $0.id.rawValue == saved }) {
            selected = match
        } else if saved == nil && devices.count == 1 {
            // Upgrade from builds that saved only the connected-once flag.
            selected = devices[0]
        } else {
            throw GlideReconnectError.choose
        }
        do {
            try await waitForPhone(selected)
        } catch {
            if !closing && (hasSession || connecting) { await stop() }
            throw error
        }
    }

    /// Find the phone, connect and wait for its picture, starting over when a step stalls.
    func waitForPhone(_ selected: DeviceSummary) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by:.seconds(45))
        let mark = await pairingMark()
        var search = clock.now.advanced(by:.seconds(6))
        var opened: ContinuousClock.Instant?
        var tries = 0, refusals = 0, searches = 0
        while clock.now < deadline {
            try Task.checkCancellation()
            // The previous session can still be closing the VPN. Start it again as soon as it stops.
            if opened == nil, localConnection.status == .disconnected || localConnection.status == .disconnecting {
                SessionTrace.add("vpn stopped, starting it again")
                try? await localConnection.connect(displayName:"Opalo")
                try await Task.sleep(for:.milliseconds(300))
                await restartDiscovery()
                search = clock.now.advanced(by:.seconds(3))
            }
            if tries > 0 && readyToStream {
                UserDefaults.standard.set(selected.id.rawValue,forKey:"glide.lastPhone")
                UserDefaults.standard.set(true,forKey:"glide.connectedOnce")
                return
            }
            if let since = opened {
                let turned = hasSession && latestFrame.map { !$0.isUpright } == true
                let ended = !connecting && !hasSession
                let silent = !turned && since.duration(to:clock.now) > .seconds(14)
                if ended || silent {
                    if needsPerson || tries >= 3 { break }
                    if silent { await stop() }
                    try await Task.sleep(for:.milliseconds(500))
                    await restartDiscovery()
                    search = clock.now.advanced(by:.seconds(6))
                    opened = nil
                }
            } else if !backgrounded, canStart, discoveryActive,
                      let target = devices.first(where:{ $0.id == selected.id && $0.reachability == .reachable }) {
                connect(to:target)
                opened = clock.now
                tries += 1
            } else {
                // Ask twice before giving up on a saved pairing.
                let refused = await pairingRefusals(after:mark)
                if refused >= 2 { throw GlideReconnectError.pairing }
                if refused > refusals || clock.now > search {
                    if refused == refusals {
                        // Right after another session the local VPN can look connected while it is
                        // going away. Start it afresh once, then check it on every search.
                        searches += 1
                        SessionTrace.add("search \(searches) found no phone, vpn \(localConnection.status.rawValue)")
                        // A VPN stopped without a network may not start again.
                        if searches == 1 && !awayFromWiFi { localConnection.disconnect() }
                        try? await localConnection.connect(displayName:"Opalo")
                    }
                    refusals = refused
                    await restartDiscovery()
                    search = clock.now.advanced(by:.seconds(6))
                }
            }
            try await Task.sleep(for:.milliseconds(40))
        }
        if hasSession, let frame = latestFrame, !frame.isUpright {
            throw GlideReconnectError.portrait
        }
        throw GlideReconnectError.unavailable
    }
}
