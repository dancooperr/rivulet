// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  PlaybackStallLogTests.swift
//  RivuletTests
//
//  Pure tests for the stall log behind the Details pane's STALLS section.
//

import XCTest
@testable import Rivulet

final class PlaybackStallLogTests: XCTestCase {

    private func snapshot(
        position: Double = 600,
        playerBuffer: Double? = 0,
        readAhead: Double? = 0,
        throughput: Double? = nil,
        bitrate: Double? = nil,
        afterSeek: Bool = false,
        startup: Bool = false
    ) -> StallSnapshot {
        StallSnapshot(
            positionSeconds: position, waitingReason: nil, playerBufferEmpty: true,
            playerBufferSeconds: playerBuffer, readAheadSeconds: readAhead,
            throughputMbps: throughput, bitrateMbps: bitrate,
            producerRestartsSinceLast: 0, afterSeek: afterSeek, isStartup: startup)
    }

    func testMidPlaybackStallIsCountedAndTimed() {
        var log = PlaybackStallLog()
        let t0 = Date(timeIntervalSince1970: 1_000)
        log.began(snapshot(), producerRestarts: 0, now: t0)
        XCTAssertNil(log.last?.durationSeconds, "still going on")
        log.ended(now: t0.addingTimeInterval(4.5))
        XCTAssertEqual(log.count, 1)
        XCTAssertEqual(log.totalSeconds, 4.5, accuracy: 0.001)
        XCTAssertEqual(log.last?.durationSeconds ?? 0, 4.5, accuracy: 0.001)
    }

    func testStartupAndSeekWaitsAreRecordedButNotCounted() {
        var log = PlaybackStallLog()
        let t0 = Date(timeIntervalSince1970: 1_000)
        log.began(snapshot(position: 0, startup: true), producerRestarts: 0, now: t0)
        log.ended(now: t0.addingTimeInterval(2))
        log.began(snapshot(afterSeek: true), producerRestarts: 0, now: t0.addingTimeInterval(30))
        log.ended(now: t0.addingTimeInterval(33))
        XCTAssertEqual(log.count, 0)
        XCTAssertEqual(log.totalSeconds, 0)
        XCTAssertNotNil(log.last)
    }

    func testProducerRestartsAreCountedSinceThePreviousStall() {
        var log = PlaybackStallLog()
        log.began(snapshot(), producerRestarts: 1)
        XCTAssertEqual(log.last?.snapshot.producerRestartsSinceLast, 1)
        log.ended()
        log.began(snapshot(), producerRestarts: 1)
        XCTAssertEqual(log.last?.snapshot.producerRestartsSinceLast, 0)
    }

    func testCauseSlowSourceNamesBothRates() {
        let cause = PlaybackStallLog.likelyCause(
            for: snapshot(readAhead: 1, throughput: 18, bitrate: 42))
        XCTAssertTrue(cause.contains("18"))
        XCTAssertTrue(cause.contains("42"))
    }

    func testCauseLocalDataButPlayerDryIsNotBlamedOnTheNetwork() {
        let cause = PlaybackStallLog.likelyCause(
            for: snapshot(playerBuffer: 0, readAhead: 40, throughput: 200, bitrate: 40))
        XCTAssertTrue(cause.localizedCaseInsensitiveContains("cached locally"))
    }

    func testSoftwareRouteWithEmptyDecodedQueueBlamesTheDecoder() {
        var snap = snapshot(playerBuffer: nil, readAhead: 0)
        snap.displayCushionSeconds = 0.1
        snap.readerWindowAheadBytes = 20_000_000
        let cause = PlaybackStallLog.likelyCause(for: snap)
        XCTAssertTrue(cause.localizedCaseInsensitiveContains("decoder"))
        XCTAssertFalse(cause.localizedCaseInsensitiveContains("AVPlayer"))
    }

    func testCauseOrderingPutsSeekAndStartupFirst() {
        XCTAssertEqual(
            PlaybackStallLog.likelyCause(for: snapshot(afterSeek: true, startup: true)),
            PlaybackStallLog.likelyCause(for: snapshot(startup: true)))
        XCTAssertNotEqual(
            PlaybackStallLog.likelyCause(for: snapshot(afterSeek: true)),
            PlaybackStallLog.likelyCause(for: snapshot()))
    }

    func testReadAheadFormatting() {
        XCTAssertEqual(PlayerInfoFormat.readAhead(7.4), "7s")
        XCTAssertEqual(PlayerInfoFormat.readAhead(134), "2m 14s")
        XCTAssertEqual(PlayerInfoFormat.preciseSeconds(4.24), "4.2s")
        XCTAssertEqual(PlayerInfoFormat.preciseSeconds(65), "1m 05s")
    }
}
