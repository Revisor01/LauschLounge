import Foundation

/// A URL session that refuses new tasks once closed, because Foundation aborts the app on a task in an invalidated session.
@MainActor
public final class ClosableSession {
    public let session: URLSession
    public private(set) var isClosed = false

    public init(_ session: URLSession) {
        self.session = session
    }

    /// Nil once closed; work of a profile that was left may still ask for one.
    public func downloadTask(with request: URLRequest) -> URLSessionDownloadTask? {
        isClosed ? nil : session.downloadTask(with: request)
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        session.invalidateAndCancel()
    }
}
