import Foundation

/// Maps between the server's clock and the local one; a snapshot of the time filter.
public struct SendspinClockMapping: Sendable, Equatable {
    public let offset: Double
    public let drift: Double
    public let lastUpdate: Int64

    public init(offset: Double, drift: Double, lastUpdate: Int64) {
        self.offset = offset
        self.drift = drift
        self.lastUpdate = lastUpdate
    }

    /// Server time for a local time, both in microseconds.
    public func serverTime(forClient time: Int64) -> Int64 {
        time + Int64((offset + drift * Double(time - lastUpdate)).rounded(.toNearestOrAwayFromZero))
    }

    /// Local time for a server time, both in microseconds.
    public func clientTime(forServer time: Int64) -> Int64 {
        Int64(((Double(time) - offset + drift * Double(lastUpdate)) / (1 + drift)).rounded(.toNearestOrAwayFromZero))
    }
}

/// The two-dimensional Kalman filter of the specification, tracking clock offset and drift in microseconds.
public struct SendspinTimeFilter: Sendable, Equatable {
    public struct Parameters: Sendable, Equatable {
        public var processStdDev = 0.0
        public var driftProcessStdDev = 1e-11
        public var forgetFactor = 2.0
        public var adaptiveCutoff = 3.0
        public var minSamples = 100
        public var driftSignificanceThreshold = 2.0
        public var maxErrorScale = 0.5

        public init() {}
    }

    public let parameters: Parameters
    public private(set) var offset = 0.0
    public private(set) var drift = 0.0
    public private(set) var offsetVariance = Double.infinity
    public private(set) var covariance = 0.0
    public private(set) var driftVariance = 0.0
    public private(set) var lastUpdate: Int64 = 0
    public private(set) var count = 0
    public private(set) var useDrift = false

    public init(parameters: Parameters = Parameters()) {
        self.parameters = parameters
    }

    /// One exchange: client transmit, server receive, server transmit, client receive.
    public struct Sample: Sendable, Equatable {
        public let measurement: Int64
        public let maxError: Int64
        public let timeAdded: Int64

        public init(measurement: Int64, maxError: Int64, timeAdded: Int64) {
            self.measurement = measurement
            self.maxError = maxError
            self.timeAdded = timeAdded
        }

        /// Integer division truncates toward zero, as the specification asks.
        public init(clientTransmitted t1: Int64, serverReceived t2: Int64, serverTransmitted t3: Int64, clientReceived t4: Int64) {
            measurement = ((t2 - t1) + (t3 - t4)) / 2
            maxError = ((t4 - t1) - (t3 - t2)) / 2
            timeAdded = t4
        }
    }

    /// Feeds one measurement; returns false when it is discarded.
    @discardableResult
    public mutating func update(_ sample: Sample) -> Bool {
        guard sample.timeAdded > lastUpdate, sample.maxError > 0 else { return false }
        let dt = Double(sample.timeAdded - lastUpdate)
        lastUpdate = sample.timeAdded
        let measurement = Double(sample.measurement)
        let maxError = Double(sample.maxError)
        let r = (parameters.maxErrorScale * maxError) * (parameters.maxErrorScale * maxError)
        if count == 0 {
            offset = measurement
            offsetVariance = r
            drift = 0
            count = 1
            return true
        }
        if count == 1 {
            drift = (measurement - offset) / dt
            driftVariance = (offsetVariance + r) / (dt * dt)
            offset = measurement
            offsetVariance = r
            count = 2
            return true
        }
        let predictedOffset = offset + drift * dt
        var pOO = offsetVariance + 2 * covariance * dt + driftVariance * dt * dt
            + parameters.processStdDev * parameters.processStdDev * dt
        var pOD = covariance + driftVariance * dt
        var pDD = driftVariance + parameters.driftProcessStdDev * parameters.driftProcessStdDev * dt
        let residual = measurement - predictedOffset
        if count < parameters.minSamples {
            count += 1
        } else if abs(residual) > parameters.adaptiveCutoff * maxError {
            let factor = parameters.forgetFactor * parameters.forgetFactor
            pOO *= factor
            pOD *= factor
            pDD *= factor
        }
        let s = pOO + r
        let gainOffset = pOO / s
        let gainDrift = pOD / s
        offset = predictedOffset + gainOffset * residual
        drift += gainDrift * residual
        offsetVariance = pOO - gainOffset * pOO
        covariance = pOD - gainDrift * pOO
        driftVariance = pDD - gainDrift * pOD
        useDrift = drift * drift > parameters.driftSignificanceThreshold * parameters.driftSignificanceThreshold * driftVariance
        return true
    }

    /// The current mapping; drift only counts once it is significant.
    public var mapping: SendspinClockMapping {
        SendspinClockMapping(offset: offset, drift: useDrift ? drift : 0, lastUpdate: lastUpdate)
    }

    /// Standard deviation of the offset estimate in microseconds.
    public var error: Double { offsetVariance.squareRoot() }
}

/// The local monotonic clock, in the same time base as audio host times.
public enum SendspinClock {
    /// Microseconds since boot, not counting sleep.
    public static func now() -> Int64 {
        Int64(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000)
    }

    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// Converts an audio host time in ticks to microseconds on the same clock as `now()`.
    public static func micros(hostTime: UInt64) -> Int64 {
        let (high, low) = hostTime.multipliedFullWidth(by: UInt64(timebase.numer))
        let (nanos, _) = UInt64(timebase.denom).dividingFullWidth((high, low))
        return Int64(nanos / 1000)
    }
}
