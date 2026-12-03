import Foundation
import Testing
@testable import LampionKit

@Suite("Sendspin: Uhr")
struct SendspinClockTests {
    @Test func sampleFromFourTimestamps() {
        let sample = SendspinTimeFilter.Sample(clientTransmitted: 1000, serverReceived: 5_001_100, serverTransmitted: 5_001_150, clientReceived: 1250)
        #expect(sample.measurement == 5_000_000)
        #expect(sample.maxError == 100)
        #expect(sample.timeAdded == 1250)
    }

    @Test func sampleDivisionTruncatesTowardZero() {
        let sample = SendspinTimeFilter.Sample(clientTransmitted: 10, serverReceived: 4, serverTransmitted: 5, clientReceived: 14)
        #expect(sample.measurement == -7)
        #expect(sample.maxError == 1)
    }

    @Test func firstSamplesSetOffsetAndDrift() {
        var filter = SendspinTimeFilter()
        let accepted1 = filter.update(.init(measurement: 5_000_000, maxError: 100, timeAdded: 1250))
        #expect(accepted1)
        #expect(filter.count == 1)
        #expect(filter.offset == 5_000_000)
        #expect(filter.offsetVariance == 2500)
        #expect(filter.error == 50)
        #expect(filter.mapping == SendspinClockMapping(offset: 5_000_000, drift: 0, lastUpdate: 1250))

        let accepted2 = filter.update(.init(measurement: 5_000_010, maxError: 100, timeAdded: 1_001_250))
        #expect(accepted2)
        #expect(filter.count == 2)
        #expect(filter.offset == 5_000_010)
        #expect(filter.drift == 10.0 / 1_000_000)
        #expect(filter.driftVariance == 5000.0 / 1e12)
        #expect(filter.useDrift == false)
        #expect(filter.mapping.drift == 0)
    }

    @Test func thirdSampleRunsTheKalmanStep() {
        var filter = SendspinTimeFilter()
        filter.update(.init(measurement: 5_000_000, maxError: 100, timeAdded: 1250))
        filter.update(.init(measurement: 5_000_010, maxError: 100, timeAdded: 1_001_250))
        let accepted3 = filter.update(.init(measurement: 5_000_060, maxError: 100, timeAdded: 2_001_250))
        #expect(accepted3)
        // Predicted 5 000 020 with variance 7500; the gain is 7500 / 10 000 on a residual of 40.
        #expect(filter.count == 3)
        #expect(abs(filter.offset - 5_000_050) < 1e-6)
        #expect(abs(filter.drift - 3e-5) < 1e-12)
        #expect(abs(filter.offsetVariance - 1875) < 1e-6)
        #expect(abs(filter.covariance - 1.25e-3) < 1e-9)
        #expect(abs(filter.driftVariance - 2.5e-9) < 1e-13)
        #expect(filter.useDrift == false)
        #expect(filter.lastUpdate == 2_001_250)
    }

    @Test func staleOrImpossibleSamplesAreDiscarded() {
        var filter = SendspinTimeFilter()
        let accepted4 = filter.update(.init(measurement: 1, maxError: 0, timeAdded: 10))
        #expect(accepted4 == false)
        let accepted5 = filter.update(.init(measurement: 1, maxError: 5, timeAdded: 10))
        #expect(accepted5)
        let accepted6 = filter.update(.init(measurement: 9, maxError: 5, timeAdded: 10))
        #expect(accepted6 == false)
        let accepted7 = filter.update(.init(measurement: 9, maxError: 5, timeAdded: 9))
        #expect(accepted7 == false)
        #expect(filter.offset == 1)
        #expect(filter.count == 1)
    }

    @Test func mappingConvertsBothWays() {
        let plain = SendspinClockMapping(offset: 1000, drift: 0, lastUpdate: 0)
        #expect(plain.serverTime(forClient: 5) == 1005)
        #expect(plain.clientTime(forServer: 1005) == 5)
        let drifting = SendspinClockMapping(offset: 500, drift: 1e-4, lastUpdate: 1_000_000)
        #expect(drifting.serverTime(forClient: 2_000_000) == 2_000_600)
        #expect(drifting.clientTime(forServer: 2_000_600) == 2_000_000)
        let behind = SendspinClockMapping(offset: -250.4, drift: 0, lastUpdate: 0)
        #expect(behind.serverTime(forClient: 1000) == 750)
        #expect(behind.clientTime(forServer: 750) == 1000)
    }

    @Test func hostTimeUsesTheSameClockAsNow() {
        let before = SendspinClock.now()
        let host = SendspinClock.micros(hostTime: mach_absolute_time())
        let after = SendspinClock.now()
        #expect(host >= before)
        #expect(host <= after)
    }
}

@Suite("Sendspin: Rahmen")
struct SendspinFramingTests {
    @Test func audioChunkHeader() throws {
        let body = Data([0, 0, 0, 0, 0, 0x0f, 0x42, 0x40, 0, 0, 0x01, 0xf4, 1, 2, 3, 4])
        let chunk = try #require(SendspinAudioChunk(body: body))
        #expect(chunk.timestamp == 1_000_000)
        #expect(chunk.sendAhead == 500)
        #expect(chunk.audio == Data([1, 2, 3, 4]))
        #expect(SendspinAudioChunk(body: Data(count: 11)) == nil)
        #expect(SendspinAudioChunk(body: Data(repeating: 0xff, count: 12))?.timestamp == -1)
    }

    @Test func audioChunkFromASlice() throws {
        let message = Data([4, 0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 0, 0, 9])
        let chunk = try #require(SendspinAudioChunk(body: message.dropFirst()))
        #expect(chunk.timestamp == 7)
        #expect(chunk.audio == Data([9]))
    }

    @Test func wholeMessagePassesThrough() throws {
        var reassembler = SendspinReassembler()
        let message = try #require(try reassembler.receive(Data([0, 0x7b, 0x7d])))
        #expect(message.type == 0)
        #expect(message.body == Data([0x7b, 0x7d]))
    }

    @Test func fragmentsAreJoined() throws {
        var reassembler = SendspinReassembler()
        let pending8 = try reassembler.receive(Data([1, 0x02, 4, 10, 11]))
        #expect(pending8 == nil)
        let pending9 = try reassembler.receive(Data([1, 0x00, 12]))
        #expect(pending9 == nil)
        let message = try #require(try reassembler.receive(Data([1, 0x01, 13, 14])))
        #expect(message.type == 4)
        #expect(message.body == Data([10, 11, 12, 13, 14]))
        let single = try #require(try reassembler.receive(Data([1, 0x03, 0, 1])))
        #expect(single.type == 0)
        #expect(single.body == Data([1]))
    }

    @Test func brokenFragmentSequencesAreRefused() {
        var orphan = SendspinReassembler()
        #expect(throws: SendspinError.protocolViolation("fragment without a start")) { try orphan.receive(Data([1, 0x01, 5])) }
        var reserved = SendspinReassembler()
        #expect(throws: SendspinError.protocolViolation("reserved fragment flag")) { try reserved.receive(Data([1, 0x06, 0, 5])) }
        var interleaved = SendspinReassembler()
        _ = try? interleaved.receive(Data([1, 0x02, 0, 5]))
        #expect(throws: SendspinError.protocolViolation("message inside a fragmented message")) { try interleaved.receive(Data([0, 5])) }
        var restarted = SendspinReassembler()
        _ = try? restarted.receive(Data([1, 0x02, 0, 5]))
        #expect(throws: SendspinError.protocolViolation("fragmented message restarted")) { try restarted.receive(Data([1, 0x02, 0, 5])) }
        var nested = SendspinReassembler()
        #expect(throws: SendspinError.protocolViolation("fragment of a fragment")) { try nested.receive(Data([1, 0x02, 1, 5])) }
        var empty = SendspinReassembler()
        #expect(throws: SendspinError.protocolViolation("empty binary message")) { try empty.receive(Data()) }
    }

    @Test func smallMessageIsNotSplit() {
        #expect(SendspinReassembler.split(type: 0, body: Data([1, 2])) == [Data([0, 1, 2])])
        #expect(SendspinReassembler.split(type: 0, body: Data(count: 65_518)).count == 1)
    }

    @Test func largeMessageIsSplitAtTheNoiseLimit() throws {
        let body = Data((0..<70_000).map { UInt8($0 % 251) })
        let parts = SendspinReassembler.split(type: 0, body: body)
        #expect(parts.map(\.count) == [65_519, 4486])
        #expect(parts[0].prefix(3) == Data([1, 0x02, 0]))
        #expect(parts[1].prefix(2) == Data([1, 0x01]))
        var reassembler = SendspinReassembler()
        let pending10 = try reassembler.receive(parts[0])
        #expect(pending10 == nil)
        let message = try #require(try reassembler.receive(parts[1]))
        #expect(message.type == 0)
        #expect(message.body == body)
    }
}

@Suite("Sendspin: Wiedergabepuffer")
struct SendspinPlayoutTests {
    /// Stereo frames whose left sample is the frame number and whose right sample is its negative.
    private func pcm(frames: Range<Int>) -> Data {
        var data = Data()
        for frame in frames {
            for value in [Int16(frame), Int16(-frame)] {
                withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    private func buffer() -> SendspinPlayoutBuffer {
        var buffer = SendspinPlayoutBuffer(sampleRate: 48_000, channels: 2, capacityFrames: 4800)
        buffer.clock = SendspinClockMapping(offset: 0, drift: 0, lastUpdate: 0)
        return buffer
    }

    private func render(_ buffer: inout SendspinPlayoutBuffer, frames: Int, at time: Int64) -> (left: [Float], right: [Float]) {
        var left = [Float](repeating: 9, count: frames)
        var right = [Float](repeating: 9, count: frames)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                buffer.render(frames: frames, outputTime: time, left: l.baseAddress!, right: r.baseAddress!)
            }
        }
        return (left, right)
    }

    @Test func playsOnTimeSampleForSample() {
        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<480))
        #expect(buffer.bufferedFrames == 480)
        let out = render(&buffer, frames: 480, at: 1_000_000)
        #expect(out.left[0] == 0)
        #expect(out.left[1] == 1.0 / 32_768)
        #expect(out.left[479] == 479.0 / 32_768)
        #expect(out.right[479] == -479.0 / 32_768)
        #expect(buffer.bufferedFrames == 0)
        #expect(buffer.statistics.droppedFrames == 0)
        #expect(buffer.statistics.insertedFrames == 0)
        #expect(buffer.statistics.lastErrorMicros == 0)
    }

    @Test func waitsInSilenceForAudioThatIsNotDueYet() {
        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<480))
        let out = render(&buffer, frames: 480, at: 995_000)
        #expect(out.left[239] == 0)
        #expect(out.left[240] == 0)
        #expect(out.left[241] == 1.0 / 32_768)
        #expect(out.left[479] == 239.0 / 32_768)
        #expect(buffer.bufferedFrames == 240)
        #expect(buffer.statistics.lastErrorMicros == 5000)
    }

    @Test func skipsAudioThatIsAlreadyLate() {
        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<480))
        let out = render(&buffer, frames: 240, at: 1_002_500)
        #expect(out.left[0] == 120.0 / 32_768)
        #expect(out.left[239] == 359.0 / 32_768)
        #expect(buffer.statistics.droppedFrames == 120)
        #expect(buffer.bufferedFrames == 120)
    }

    @Test func outputLatencyMovesTheTimeline() {
        var buffer = buffer()
        buffer.outputLatencyMicros = 2500
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<480))
        let out = render(&buffer, frames: 240, at: 1_000_000)
        #expect(out.left[0] == 120.0 / 32_768)
        #expect(buffer.statistics.droppedFrames == 120)
    }

    @Test func smallErrorIsCorrectedByOneFrame() {
        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<480))
        buffer.append(timestamp: 1_010_000, pcm16: pcm(frames: 480..<1440))
        _ = render(&buffer, frames: 480, at: 1_000_000)
        let late = render(&buffer, frames: 480, at: 1_010_500)
        #expect(late.left[0] == 481.0 / 32_768)
        #expect(buffer.statistics.droppedFrames == 1)
        #expect(buffer.statistics.resynchronisations == 0)
        // 961 frames are consumed, so the next block is due 21 µs after the on-time mark.
        let early = render(&buffer, frames: 240, at: 1_019_500)
        #expect(early.left[0] == 961.0 / 32_768)
        #expect(early.left[1] == 961.0 / 32_768)
        #expect(early.left[2] == 962.0 / 32_768)
        #expect(buffer.statistics.insertedFrames == 1)
    }

    @Test func largeErrorSnapsBackToTheTimeline() {
        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<4800))
        _ = render(&buffer, frames: 480, at: 1_000_000)
        let out = render(&buffer, frames: 480, at: 1_050_000)
        #expect(out.left[0] == 2400.0 / 32_768)
        #expect(buffer.statistics.resynchronisations == 1)
        #expect(buffer.statistics.droppedFrames == 1920)
    }

    @Test func silenceWithoutClockOrAudio() {
        var unsynced = SendspinPlayoutBuffer(sampleRate: 48_000, channels: 2, capacityFrames: 4800)
        unsynced.append(timestamp: 0, pcm16: pcm(frames: 1..<100))
        #expect(render(&unsynced, frames: 4, at: 0).left == [0, 0, 0, 0])
        #expect(unsynced.bufferedFrames == 99)

        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 1..<241))
        let out = render(&buffer, frames: 480, at: 1_000_000)
        #expect(out.left[239] == 240.0 / 32_768)
        #expect(out.left[240] == 0)
        #expect(out.right[479] == 0)
        #expect(buffer.statistics.underruns == 1)
        // Running dry counts once, not for every silent block after it.
        _ = render(&buffer, frames: 480, at: 1_010_000)
        #expect(buffer.statistics.underruns == 1)
    }

    @Test func clearDropsEverythingOrOnlyTheTail() {
        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<480))
        buffer.append(timestamp: 1_010_000, pcm16: pcm(frames: 480..<960))
        buffer.clear(from: 1_015_000)
        #expect(buffer.bufferedFrames == 720)
        buffer.clear(from: 1_000_000)
        #expect(buffer.bufferedFrames == 0)
        buffer.append(timestamp: 2_000_000, pcm16: pcm(frames: 0..<480))
        buffer.clear()
        #expect(buffer.bufferedFrames == 0)
        #expect(render(&buffer, frames: 4, at: 2_000_000).left == [0, 0, 0, 0])
    }

    @Test func fullBufferRefusesTheChunk() {
        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<4800))
        buffer.append(timestamp: 1_100_000, pcm16: pcm(frames: 0..<1))
        #expect(buffer.bufferedFrames == 4800)
        #expect(buffer.statistics.overflowedChunks == 1)
    }

    @Test func ringWrapsAround() {
        var buffer = buffer()
        buffer.append(timestamp: 1_000_000, pcm16: pcm(frames: 0..<3600))
        _ = render(&buffer, frames: 3600, at: 1_000_000)
        buffer.append(timestamp: 1_075_000, pcm16: pcm(frames: 3600..<6000))
        let out = render(&buffer, frames: 2400, at: 1_075_000)
        #expect(out.left[0] == 3600.0 / 32_768)
        #expect(out.left[2399] == 5999.0 / 32_768)
        #expect(buffer.statistics.droppedFrames == 0)
    }

    @Test func monoFillsBothOutputChannels() {
        var buffer = SendspinPlayoutBuffer(sampleRate: 48_000, channels: 1, capacityFrames: 480)
        buffer.clock = SendspinClockMapping(offset: 0, drift: 0, lastUpdate: 0)
        var data = Data()
        for value in [Int16(16_384), Int16(-32_768)] { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        buffer.append(timestamp: 0, pcm16: data)
        let out = render(&buffer, frames: 2, at: 0)
        #expect(out.left == [0.5, -1])
        #expect(out.right == [0.5, -1])
    }

    @Test func queueFollowsTheStream() {
        let queue = SendspinPlayoutQueue()
        queue.append(SendspinAudioChunk(timestamp: 0, sendAhead: 0, audio: pcm(frames: 0..<10)))
        #expect(queue.bufferedFrames == 0)
        queue.apply(.clock(SendspinClockMapping(offset: 0, drift: 0, lastUpdate: 0)), seconds: 1)
        queue.apply(.streamStarted(.pcm()), seconds: 1)
        queue.append(SendspinAudioChunk(timestamp: 1_000_000, sendAhead: 0, audio: pcm(frames: 0..<480)))
        #expect(queue.bufferedFrames == 480)
        var left = [Float](repeating: 9, count: 2)
        var right = [Float](repeating: 9, count: 2)
        queue.render(frames: 2, outputTime: 1_000_000, left: &left, right: &right)
        #expect(left == [0, 1.0 / 32_768])
        #expect(right == [0, -1.0 / 32_768])
        queue.apply(.streamCleared(from: 1_005_000), seconds: 1)
        #expect(queue.bufferedFrames == 238)
        queue.apply(.streamEnded, seconds: 1)
        #expect(queue.bufferedFrames == 0)
        queue.release()
        queue.render(frames: 2, outputTime: 0, left: &left, right: &right)
        #expect(left == [0, 0])
    }
}
