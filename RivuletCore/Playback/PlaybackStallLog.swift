// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// What was true the moment playback stalled. Plain values only, so this file needs neither the
/// engine nor AVFoundation and the cause rules below can be unit-tested.
nonisolated struct StallSnapshot: Equatable {
    /// Playhead position the viewer sees, in seconds.
    var positionSeconds: Double
    /// AVPlayer's own `reasonForWaitingToPlay`, already worded for display. nil when it gave none.
    var waitingReason: String?
    /// AVPlayerItem.isPlaybackBufferEmpty at the moment of the stall.
    var playerBufferEmpty: Bool?
    /// AVPlayer's loaded range ahead of the playhead (the details menu's "Buffer" row).
    var playerBufferSeconds: Double?
    /// The engine's contiguous read-ahead: `bufferedPosition` minus the playhead.
    var readAheadSeconds: Double?
    /// Software route only: seconds of decoded video queued ahead of the clock.
    var displayCushionSeconds: Double? = nil
    /// Software route only: bytes the source reader holds ahead of the demuxer.
    var readerWindowAheadBytes: Int? = nil
    /// Rate the source link delivered at while delivering, in Mbps.
    var throughputMbps: Double?
    /// Bitrate of the media being played, in Mbps.
    var bitrateMbps: Double?
    /// Producer restarts since the previous stall (or since the session began).
    var producerRestartsSinceLast: Int
    /// A seek was in flight or had just landed.
    var afterSeek: Bool
    /// The first wait of a session, before anything had played.
    var isStartup: Bool
}

/// One stall, from the wait beginning to the picture moving again.
nonisolated struct PlaybackStall: Equatable {
    var snapshot: StallSnapshot
    /// nil while the stall is still going on.
    var durationSeconds: TimeInterval?
    /// One line naming the most likely cause. A reading of the numbers in `snapshot`, not a certainty.
    var cause: String
}

/// Stalls seen this session. A startup wait and a wait that follows a seek are recorded but not
/// counted: the question this answers is "why did it run dry in the middle of playback".
nonisolated struct PlaybackStallLog: Equatable {
    private(set) var count = 0
    private(set) var totalSeconds: TimeInterval = 0
    private(set) var last: PlaybackStall?

    private var startedAt: Date?
    private var producerRestartBaseline: Int?
    private var lastWasCounted = false

    /// Playback began waiting. `producerRestarts` is the engine's running total for the session.
    mutating func began(_ observed: StallSnapshot, producerRestarts: Int?, now: Date = Date()) {
        var snapshot = observed
        if let total = producerRestarts {
            snapshot.producerRestartsSinceLast = max(0, total - (producerRestartBaseline ?? 0))
            producerRestartBaseline = total
        }
        startedAt = now
        lastWasCounted = !snapshot.isStartup && !snapshot.afterSeek
        if lastWasCounted { count += 1 }
        last = PlaybackStall(snapshot: snapshot, durationSeconds: nil, cause: Self.likelyCause(for: snapshot))
    }

    /// Playback is moving again.
    mutating func ended(now: Date = Date()) {
        guard let startedAt, var stall = last, stall.durationSeconds == nil else { return }
        let waited = max(0, now.timeIntervalSince(startedAt))
        stall.durationSeconds = waited
        last = stall
        if lastWasCounted { totalSeconds += waited }
        self.startedAt = nil
    }

    /// Reads the snapshot top to bottom and stops at the first rule that fits.
    static func likelyCause(for s: StallSnapshot) -> String {
        if s.isStartup {
            return String(localized: "Startup: waiting for the first segments")
        }
        if s.afterSeek {
            return String(localized: "Seek: the engine rebuilt the stream at the new position")
        }
        if s.producerRestartsSinceLast > 0 {
            return String(localized: "Engine producer restarted, so the stream had to be re-cut")
        }
        let readAhead = s.readAheadSeconds
        // Software route: the picture is decoded by the app, so an empty decoded queue while
        // compressed data is waiting means the decoder (Profile 7 FEL decodes two layers) fell behind.
        if let cushion = s.displayCushionSeconds, cushion < 0.5,
           (readAhead ?? 0) >= 3 || (s.readerWindowAheadBytes ?? 0) >= 4_000_000 {
            return String(localized: "Decoder fell behind: data was waiting but decoded frames ran out")
        }
        // AVPlayer's own loaded range exists only on the native route.
        if let readAhead, readAhead >= 8, let playerBuffer = s.playerBufferSeconds, playerBuffer <= 1 {
            return String(localized: "Data was cached locally but AVPlayer ran dry: loopback delivery or AVPlayer's own wait, not the network")
        }
        if let readAhead, readAhead < 3 {
            if let throughput = s.throughputMbps, let bitrate = s.bitrateMbps, bitrate > 0, throughput < bitrate * 1.1 {
                let link = String(format: "%.0f", throughput)
                let media = String(format: "%.0f", bitrate)
                return String(localized: "Source too slow: \(link) Mbps arriving for a \(media) Mbps stream")
            }
            return String(localized: "Read-ahead ran out: the source or network did not keep up")
        }
        if s.playerBufferEmpty == false {
            return String(localized: "AVPlayer chose to wait although data was buffered (stall avoidance)")
        }
        return String(localized: "Unclear: compare the figures in At Stall")
    }
}
