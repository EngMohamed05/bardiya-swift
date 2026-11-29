import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A live `text/event-stream` of one tracking session.
///
/// ```swift
/// for try await frame in try client.streamSession(sessionId) {
///     if frame.type == "location" { ... }
/// }
/// ```
///
/// The connection is opened when iteration starts and is cancelled when the
/// consuming task is cancelled or the sequence is released. The platform does not
/// support `Last-Event-ID` resume: reconnect and re-read the snapshot.
///
/// The transport is delegate based rather than `URLSession.bytes(for:)` because
/// swift-corelibs-foundation does not expose the async byte sequence, and the
/// SDK must build and test on Linux.
public struct TrackingStream: AsyncSequence, @unchecked Sendable {
    public typealias Element = SseFrame

    private let configuration: URLSessionConfiguration
    private let request: URLRequest

    init(configuration: URLSessionConfiguration, request: URLRequest) {
        self.configuration = configuration
        self.request = request
    }

    public func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(stream: open())
    }

    public struct AsyncIterator: AsyncIteratorProtocol {
        private var iterator: AsyncThrowingStream<SseFrame, Error>.AsyncIterator

        init(stream: AsyncThrowingStream<SseFrame, Error>) {
            iterator = stream.makeAsyncIterator()
        }

        public mutating func next() async throws -> SseFrame? {
            try await iterator.next()
        }
    }

    private func open() -> AsyncThrowingStream<SseFrame, Error> {
        AsyncThrowingStream { continuation in
            let delegate = BardiyaSseDelegate(continuation: continuation)
            let session = URLSession(
                configuration: configuration,
                delegate: delegate,
                delegateQueue: nil
            )
            let task = session.dataTask(with: request)
            continuation.onTermination = { _ in
                task.cancel()
                session.invalidateAndCancel()
            }
            task.resume()
        }
    }
}

/// Receives raw chunks, splits them into SSE lines and dispatches frames.
///
/// All mutable state is touched only on the session's serial delegate queue.
private final class BardiyaSseDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let continuation: AsyncThrowingStream<SseFrame, Error>.Continuation
    private var parser = SseParser()
    private var buffer = Data()
    private var statusCode: Int?
    private var contentType: String?
    private var requestId: String?
    private var isEventStream = false
    private var errorBody = Data()

    init(continuation: AsyncThrowingStream<SseFrame, Error>.Continuation) {
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            continuation.finish(
                throwing: BardiyaError(
                    statusCode: 0,
                    code: "protocol_error",
                    message: "The stream response was not HTTP."
                )
            )
            session.invalidateAndCancel()
            return
        }

        statusCode = http.statusCode
        requestId = http.value(forHTTPHeaderField: "X-Bardiya-Request-Id")
        contentType = http.value(forHTTPHeaderField: "Content-Type")
        isEventStream = (200..<300).contains(http.statusCode)
            && (contentType?.lowercased().contains("text/event-stream") ?? false)

        // Always allow the body: a non-2xx envelope must be read before the
        // typed error can be built, and the body is capped below.
        completionHandler(.allow)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        if isEventStream {
            consume(data)
        } else if errorBody.count < 65_536 {
            errorBody.append(contentsOf: data.prefix(65_536 - errorBody.count))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        defer { session.finishTasksAndInvalidate() }

        if let error {
            if (error as? URLError)?.code == .cancelled {
                continuation.finish()
                return
            }
            continuation.finish(
                throwing: BardiyaError(
                    statusCode: 0,
                    code: "transport_error",
                    message: "The stream failed at the transport layer: \(error.localizedDescription)",
                    causeDescription: error.localizedDescription
                )
            )
            return
        }

        if isEventStream {
            if let frame = parser.finish() {
                continuation.yield(frame)
            }
            continuation.finish()
            return
        }

        let status = statusCode ?? 0
        if (200..<300).contains(status) {
            continuation.finish(
                throwing: BardiyaError(
                    statusCode: status,
                    code: "protocol_error",
                    message: "Expected text/event-stream, got \"\(contentType ?? "none")\".",
                    requestId: requestId
                )
            )
            return
        }

        continuation.finish(
            throwing: BardiyaError(
                ErrorResponse.error(
                    status,
                    errorBody,
                    task.response,
                    URLError(.badServerResponse)
                )
            )
        )
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        var lineStart = buffer.startIndex
        var index = lineStart

        while index < buffer.endIndex {
            let byte = buffer[index]
            if byte == 0x0A {
                emitLine(buffer[lineStart..<index])
                lineStart = buffer.index(after: index)
            } else if byte == 0x0D {
                let next = buffer.index(after: index)
                if next == buffer.endIndex {
                    // The LF of a CRLF pair may arrive in the next chunk.
                    break
                }
                emitLine(buffer[lineStart..<index])
                if buffer[next] == 0x0A {
                    lineStart = buffer.index(after: next)
                    index = next
                } else {
                    lineStart = next
                }
            }
            index = buffer.index(after: index)
        }

        if lineStart == buffer.endIndex {
            buffer.removeAll(keepingCapacity: true)
        } else {
            buffer = Data(buffer[lineStart...])
        }
    }

    private func emitLine(_ slice: Data.SubSequence) {
        let line = String(decoding: slice, as: UTF8.self)
        if let frame = parser.consume(line) {
            continuation.yield(frame)
        }
    }
}
