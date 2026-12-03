import Foundation
import os

/// Holds decoded audio by server timestamp and hands it to the audio output in sync with the server clock.
///
/// Audio arrives ahead of time. Each render call asks which frame is due at the moment its first frame is heard,
/// then drops or repeats single frames to stay there, or jumps when the distance is too large for that.
public struct SendspinPlayoutBuffer: Sendable {
    /// Counters for diagnostics.
    public struct Statistics: Sendable, Equatable {
        public var underruns = 0
        public var droppedFrames = 0
        public var insertedFrames = 0
        public var overflowedChunks = 0
        public var resynchronisations = 0
        /// Distance between the buffer and the clock at the last render, positive when the audio is early.
        public var lastErrorMicros: Int64 = 0

        public init() {}
    }

    private struct Segment {
        var timestamp: Int64
        var start: Int
        var frames: Int
    }

    public let sampleRate: Int
    public let channels: Int
    public let capacityFrames: Int
    /// Below this distance nothing is corrected.
    public var deadBandMicros: Int64 = 100
    /// Beyond this distance playback jumps instead of nudging; 0.5 % of speed closes it within ten seconds.
    public var resyncThresholdMicros: Int64 = 30_000
    /// Time between handing a frame to the output and hearing it.
    public var outputLatencyMicros: Int64 = 0
    public var clock: SendspinClockMapping?
    public private(set) var statistics = Statistics()

    private var storage: [Int16]
    private var segments: [Segment] = []
    private var head = 0
    private var readIndex = 0
    private var writeIndex = 0
    private var synchronised = false

    public init(sampleRate: Int, channels: Int, capacityFrames: Int) {
        self.sampleRate = sampleRate
        self.channels = max(1, min(channels, 2))
        self.capacityFrames = capacityFrames
        storage = [Int16](repeating: 0, count: capacityFrames * max(1, min(channels, 2)))
        segments.reserveCapacity(64)
    }

    /// Frames waiting to be played.
    public var bufferedFrames: Int { writeIndex - readIndex }

    private func micros(forFrames frames: Int) -> Int64 {
        Int64(frames) * 1_000_000 / Int64(sampleRate)
    }

    private func frames(forMicros micros: Int64) -> Int {
        Int((Double(micros) * Double(sampleRate) / 1_000_000).rounded())
    }

    /// Adds one chunk of little-endian 16-bit interleaved audio.
    public mutating func append(timestamp: Int64, pcm16: Data) {
        let count = pcm16.count / (2 * channels)
        guard count > 0 else { return }
        guard bufferedFrames + count <= capacityFrames else {
            statistics.overflowedChunks += 1
            return
        }
        if head > 32 {
            segments.removeFirst(head)
            head = 0
        }
        pcm16.withUnsafeBytes { raw in
            for frame in 0..<count {
                let slot = ((writeIndex + frame) % capacityFrames) * channels
                for channel in 0..<channels {
                    let offset = (frame * channels + channel) * 2
                    storage[slot + channel] = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: Int16.self))
                }
            }
        }
        // A chunk that continues the last one extends it, so the timeline stays one piece.
        if let last = segments.indices.last, last >= head,
           abs(segments[last].timestamp + micros(forFrames: segments[last].frames) - timestamp) <= 50 {
            segments[last].frames += count
        } else {
            segments.append(Segment(timestamp: timestamp, start: writeIndex, frames: count))
        }
        writeIndex += count
    }

    /// Drops everything, or only audio due at or after a server time.
    public mutating func clear(from timestamp: Int64? = nil) {
        guard let timestamp else {
            segments.removeAll(keepingCapacity: true)
            head = 0
            readIndex = writeIndex
            synchronised = false
            return
        }
        while let last = segments.indices.last, last >= head {
            let segment = segments[last]
            if segment.timestamp >= timestamp {
                segments.removeLast()
                writeIndex = max(readIndex, segment.start)
                continue
            }
            let keep = min(segment.frames, max(0, frames(forMicros: timestamp - segment.timestamp)))
            segments[last].frames = keep
            writeIndex = max(readIndex, segment.start + keep)
            break
        }
        if head >= segments.count {
            segments.removeAll(keepingCapacity: true)
            head = 0
        }
    }

    /// Fills `frames` frames for output. `outputTime` is the local time in microseconds at which the first frame
    /// leaves the device, before `outputLatencyMicros`. `right` is nil for mono output.
    public mutating func render(
        frames count: Int, outputTime: Int64, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?
    ) {
        var produced = 0
        var corrected = false
        func silence(_ from: Int, _ to: Int) {
            for index in from..<to {
                left[index] = 0
                right?[index] = 0
            }
        }
        guard let clock else {
            silence(0, count)
            return
        }
        let heardAt = outputTime + outputLatencyMicros
        while produced < count {
            while head < segments.count, readIndex >= segments[head].start + segments[head].frames { head += 1 }
            guard head < segments.count else {
                if synchronised { statistics.underruns += 1 }
                synchronised = false
                silence(produced, count)
                return
            }
            let segment = segments[head]
            if readIndex < segment.start { readIndex = segment.start }
            let due = clock.clientTime(forServer: segment.timestamp + micros(forFrames: readIndex - segment.start))
            let error = due - (heardAt + micros(forFrames: produced))
            if produced == 0 { statistics.lastErrorMicros = error }
            let errorFrames = frames(forMicros: error)
            if !synchronised || abs(error) > resyncThresholdMicros {
                if synchronised { statistics.resynchronisations += 1 }
                synchronised = false
                if errorFrames > 0 {
                    let gap = min(count - produced, errorFrames)
                    silence(produced, produced + gap)
                    produced += gap
                    if gap < errorFrames { return }
                } else if errorFrames < 0 {
                    let skip = min(-errorFrames, segment.start + segment.frames - readIndex)
                    readIndex += skip
                    statistics.droppedFrames += skip
                    if skip < -errorFrames { continue }
                }
                synchronised = true
                corrected = true
            } else if !corrected, abs(error) > deadBandMicros {
                corrected = true
                // At most 0.5 % of the frames of one call, so the pitch stays put.
                let limit = max(1, count / 200)
                let step = abs(error) > 1000 ? min(limit, abs(errorFrames)) : 1
                if error < 0 {
                    let skip = min(step, segment.start + segment.frames - readIndex - 1)
                    if skip > 0 {
                        readIndex += skip
                        statistics.droppedFrames += skip
                    }
                } else {
                    let repeats = min(step, count - produced)
                    let slot = (readIndex % capacityFrames) * channels
                    for index in produced..<(produced + repeats) {
                        left[index] = Float(storage[slot]) / 32_768
                        right?[index] = Float(storage[slot + channels - 1]) / 32_768
                    }
                    produced += repeats
                    statistics.insertedFrames += repeats
                    if produced == count { return }
                }
            }
            let run = min(count - produced, segment.start + segment.frames - readIndex)
            for index in 0..<run {
                let slot = ((readIndex + index) % capacityFrames) * channels
                left[produced + index] = Float(storage[slot]) / 32_768
                right?[produced + index] = Float(storage[slot + channels - 1]) / 32_768
            }
            produced += run
            readIndex += run
            // The next segment is measured against the clock again, in case it does not continue this one.
            if readIndex >= segment.start + segment.frames, head + 1 < segments.count {
                let next = segments[head + 1]
                if abs(next.timestamp - (segment.timestamp + micros(forFrames: segment.frames))) > deadBandMicros {
                    synchronised = false
                }
            }
        }
    }
}

/// A playout buffer shared between the network side and the audio thread.
public final class SendspinPlayoutQueue: Sendable {
    private struct State {
        var buffer: SendspinPlayoutBuffer?
        var clock: SendspinClockMapping?
        var outputLatencyMicros: Int64 = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    /// Replaces the buffer for a new stream format; clock and latency carry over.
    public func configure(sampleRate: Int, channels: Int, seconds: Double) {
        state.withLock { state in
            var buffer = SendspinPlayoutBuffer(sampleRate: sampleRate, channels: channels, capacityFrames: Int(Double(sampleRate) * seconds))
            buffer.clock = state.clock
            buffer.outputLatencyMicros = state.outputLatencyMicros
            state.buffer = buffer
        }
    }

    /// Releases the audio memory when no stream is active.
    public func release() {
        state.withLock { $0.buffer = nil }
    }

    /// Follows the stream: a start makes room in its format, a clear or an end drops what is buffered.
    public func apply(_ event: SendspinSession.Event, seconds: Double) {
        switch event {
        case .clock(let mapping): setClock(mapping)
        case .streamStarted(let format): configure(sampleRate: format.sampleRate, channels: format.channels, seconds: seconds)
        case .streamCleared(let timestamp): clear(from: timestamp)
        case .streamEnded: clear()
        default: break
        }
    }

    public func append(_ chunk: SendspinAudioChunk) {
        state.withLock { $0.buffer?.append(timestamp: chunk.timestamp, pcm16: chunk.audio) }
    }

    public func clear(from timestamp: Int64? = nil) {
        state.withLock { $0.buffer?.clear(from: timestamp) }
    }

    public func setClock(_ clock: SendspinClockMapping?) {
        state.withLock { state in
            state.clock = clock
            state.buffer?.clock = clock
        }
    }

    public func setOutputLatency(micros: Int64) {
        state.withLock { state in
            state.outputLatencyMicros = micros
            state.buffer?.outputLatencyMicros = micros
        }
    }

    public var statistics: SendspinPlayoutBuffer.Statistics? {
        state.withLock { $0.buffer?.statistics }
    }

    public var bufferedFrames: Int {
        state.withLock { $0.buffer?.bufferedFrames ?? 0 }
    }

    /// Called on the audio thread; writes silence while there is no stream.
    public func render(frames: Int, outputTime: Int64, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?) {
        // The pointers are only used inside the call, which the lock's Sendable check cannot see.
        nonisolated(unsafe) let left = left
        nonisolated(unsafe) let right = right
        state.withLock { state in
            if state.buffer == nil {
                for index in 0..<frames {
                    left[index] = 0
                    right?[index] = 0
                }
            } else {
                state.buffer?.render(frames: frames, outputTime: outputTime, left: left, right: right)
            }
        }
    }
}
