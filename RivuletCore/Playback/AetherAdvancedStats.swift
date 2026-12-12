// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// Full "stats for nerds" snapshot for the Info popup's Advanced tab. An
/// app-side wrapper so the view layer never depends
/// on the engine's own `LiveTelemetry` type. Every field is optional and
/// path-asymmetric: e.g. `observedFps` is nil on the native/AVPlayer path,
/// `droppedFrameCount` / `avSyncGapMs` / `forwardBufferSeconds` are nil on the
/// software path. The Advanced view renders only the non-nil rows.
///
/// The init defaults every field to nil so both the engine mapping and tests
/// can name just the fields they care about.
struct AetherAdvancedStats {
    // Decoder identity (from engine.activeVideoDecoder / activeAudioDecoder).
    let backend: String?
    let audioBridge: String?
    /// How the session's audio reaches the renderer, mapped from the engine's
    /// own `audioDelivery`. Worth a row of its own because `audioBridge` names
    /// a decoder and this names a FATE: "Video only" here is the engine saying
    /// the source has audio it could not deliver, which no decoder label shows.
    let audioDelivery: String?
    // Enthusiast telemetry.
    let instantBitrateMbps: Double?
    let averageBitrateMbps: Double?
    let audioBridgeBitrateMbps: Double?
    let observedFps: Double?
    let droppedFrameCount: Int?
    let forwardBufferSeconds: Double?
    /// The engine's contiguous read-ahead (`bufferedPosition` minus the playhead). Unlike
    /// `forwardBufferSeconds`, which is AVPlayer's own shallow loaded range, this counts what the
    /// engine's segment cache already holds ahead of the picture.
    let readAheadSeconds: Double?
    /// Software route (FFmpeg decode, e.g. Profile 7 FEL): seconds of already-decoded video queued
    /// ahead of the clock. Near zero while the network is fine means the decoder is the bottleneck.
    let displayCushionSeconds: Double?
    /// Software route: bytes the source reader holds ahead of the demuxer.
    let readerWindowAheadBytes: Int?
    /// Software route: total delay accumulated by late frames this session.
    let accumulatedFrameDelaySeconds: Double?
    let cachedBytes: Int64?
    let networkThroughputMbps: Double?
    let networkTransferredBytes: Int64?
    let avSyncGapMs: Double?
    // Engine internals.
    let producerRestartCount: Int?
    let muxedBytesLifetime: Int64?
    let serverBytesSentLifetime: Int64?
    let serverRequestCount: Int?
    let demuxerBytesFetched: Int64?
    let audioBridgeLiveBytes: Int?
    let rssMb: Int?
    // Stalls this session (nil where the player does not track them).
    let stallCount: Int?
    let stallTotalSeconds: TimeInterval?
    let lastStall: PlaybackStall?

    init(
        backend: String? = nil,
        audioBridge: String? = nil,
        audioDelivery: String? = nil,
        instantBitrateMbps: Double? = nil,
        averageBitrateMbps: Double? = nil,
        audioBridgeBitrateMbps: Double? = nil,
        observedFps: Double? = nil,
        droppedFrameCount: Int? = nil,
        forwardBufferSeconds: Double? = nil,
        readAheadSeconds: Double? = nil,
        displayCushionSeconds: Double? = nil,
        readerWindowAheadBytes: Int? = nil,
        accumulatedFrameDelaySeconds: Double? = nil,
        cachedBytes: Int64? = nil,
        networkThroughputMbps: Double? = nil,
        networkTransferredBytes: Int64? = nil,
        avSyncGapMs: Double? = nil,
        producerRestartCount: Int? = nil,
        muxedBytesLifetime: Int64? = nil,
        serverBytesSentLifetime: Int64? = nil,
        serverRequestCount: Int? = nil,
        demuxerBytesFetched: Int64? = nil,
        audioBridgeLiveBytes: Int? = nil,
        rssMb: Int? = nil,
        stallCount: Int? = nil,
        stallTotalSeconds: TimeInterval? = nil,
        lastStall: PlaybackStall? = nil
    ) {
        self.backend = backend
        self.audioBridge = audioBridge
        self.audioDelivery = audioDelivery
        self.instantBitrateMbps = instantBitrateMbps
        self.averageBitrateMbps = averageBitrateMbps
        self.audioBridgeBitrateMbps = audioBridgeBitrateMbps
        self.observedFps = observedFps
        self.droppedFrameCount = droppedFrameCount
        self.forwardBufferSeconds = forwardBufferSeconds
        self.readAheadSeconds = readAheadSeconds
        self.displayCushionSeconds = displayCushionSeconds
        self.readerWindowAheadBytes = readerWindowAheadBytes
        self.accumulatedFrameDelaySeconds = accumulatedFrameDelaySeconds
        self.cachedBytes = cachedBytes
        self.networkThroughputMbps = networkThroughputMbps
        self.networkTransferredBytes = networkTransferredBytes
        self.avSyncGapMs = avSyncGapMs
        self.producerRestartCount = producerRestartCount
        self.muxedBytesLifetime = muxedBytesLifetime
        self.serverBytesSentLifetime = serverBytesSentLifetime
        self.serverRequestCount = serverRequestCount
        self.demuxerBytesFetched = demuxerBytesFetched
        self.audioBridgeLiveBytes = audioBridgeLiveBytes
        self.rssMb = rssMb
        self.stallCount = stallCount
        self.stallTotalSeconds = stallTotalSeconds
        self.lastStall = lastStall
    }

    /// True when every display field is nil (no decoder labels yet AND no
    /// telemetry). The Advanced view shows a single "Gathering stats…" line
    /// in that case rather than a blank tab.
    var isEmpty: Bool {
        backend == nil && audioBridge == nil
            && instantBitrateMbps == nil && averageBitrateMbps == nil
            && audioBridgeBitrateMbps == nil && observedFps == nil
            && droppedFrameCount == nil && forwardBufferSeconds == nil
            && readAheadSeconds == nil && stallCount == nil && lastStall == nil
            && displayCushionSeconds == nil && readerWindowAheadBytes == nil
            && accumulatedFrameDelaySeconds == nil
            && cachedBytes == nil && networkThroughputMbps == nil
            && networkTransferredBytes == nil && avSyncGapMs == nil
            && producerRestartCount == nil && muxedBytesLifetime == nil
            && serverBytesSentLifetime == nil && serverRequestCount == nil
            && demuxerBytesFetched == nil && audioBridgeLiveBytes == nil
            && rssMb == nil
    }
}
