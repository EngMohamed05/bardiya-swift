import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Transport behaviour layered over the generated request builders.
///
/// * Rewrites GET tracking/webhook reads to the read plane.
/// * Retries transient failures for safe operations only.
/// * Leaves error mapping to `BardiyaClient`, which sees the final response.
final class BardiyaInterceptor: OpenAPIInterceptor, @unchecked Sendable {
    private let baseURL: URL?
    private let readBaseURL: URL?
    private let timeout: TimeInterval
    private let maxRetries: Int
    private let baseDelay: TimeInterval
    private let maxRetryAfter: TimeInterval
    private let retryPostComputations: Bool
    private let lock = NSLock()
    private var attempts: [ObjectIdentifier: Int] = [:]
    private var fallbackToWritePlane: Set<ObjectIdentifier> = []

    init(
        baseURL: URL? = nil,
        readBaseURL: URL?,
        timeout: TimeInterval = 15,
        maxRetries: Int,
        baseDelay: TimeInterval,
        maxRetryAfter: TimeInterval,
        retryPostComputations: Bool = false
    ) {
        self.baseURL = baseURL
        self.readBaseURL = readBaseURL
        self.timeout = max(0.001, timeout)
        self.maxRetries = max(0, maxRetries)
        self.baseDelay = max(0, baseDelay)
        self.maxRetryAfter = max(0, maxRetryAfter)
        self.retryPostComputations = retryPostComputations
    }

    func intercept<T>(
        urlRequest: URLRequest,
        urlSession: URLSessionProtocol,
        requestBuilder: RequestBuilder<T>,
        completion: @Sendable @escaping (Result<URLRequest, Error>) -> Void
    ) {
        var request = urlRequest
        request.timeoutInterval = timeout

        let key = ObjectIdentifier(requestBuilder)
        let fallenBack = lock.bardiyaWithLock { fallbackToWritePlane.contains(key) }
        guard
            !fallenBack,
            let readBaseURL,
            let url = request.url,
            BardiyaRetryPolicy.shouldUseReadPlane(
                method: request.httpMethod ?? requestBuilder.method,
                path: url.path
            ),
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let target = URLComponents(url: readBaseURL, resolvingAgainstBaseURL: false)
        else {
            completion(.success(request))
            return
        }

        components.scheme = target.scheme
        components.host = target.host
        components.port = target.port

        guard let rewritten = components.url else {
            completion(.success(request))
            return
        }
        request.url = rewritten
        completion(.success(request))
    }

    func retry<T>(
        urlRequest: URLRequest,
        urlSession: URLSessionProtocol,
        requestBuilder: RequestBuilder<T>,
        data: Data?,
        response: URLResponse?,
        error: Error,
        completion: @Sendable @escaping (OpenAPIInterceptorRetry) -> Void
    ) {
        if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
            completion(.dontRetry)
            return
        }

        let key = ObjectIdentifier(requestBuilder)
        let method = urlRequest.httpMethod ?? requestBuilder.method
        let path = urlRequest.url?.path ?? ""

        if let http = response as? HTTPURLResponse,
           let readBaseURL,
           readBaseURL != baseURL,
           BardiyaRetryPolicy.shouldUseReadPlane(method: method, path: path) {
            let canFallback = lock.bardiyaWithLock { !fallbackToWritePlane.contains(key) }
            if canFallback,
               BardiyaRetryPolicy.isBillingPlaneRefusal(
                statusCode: http.statusCode,
                billingPlaneHeader: http.value(forHTTPHeaderField: "X-Billing-Plane"),
                body: data
               ) {
                lock.bardiyaWithLock { _ = fallbackToWritePlane.insert(key) }
                completion(.retry)
                return
            }
        }

        let attempt = lock.bardiyaWithLock { () -> Int in
            let next = attempts[key, default: 0] + 1
            attempts[key] = next
            return next - 1
        }

        guard attempt < maxRetries else {
            lock.bardiyaWithLock { attempts[key] = nil }
            completion(.dontRetry)
            return
        }

        let hasIdempotencyKey = urlRequest.value(forHTTPHeaderField: "Idempotency-Key") != nil
        guard BardiyaRetryPolicy.isRetryableOperation(
            method: method,
            path: path,
            hasIdempotencyKey: hasIdempotencyKey,
            retryPostComputations: retryPostComputations
        ) else {
            completion(.dontRetry)
            return
        }

        if (response as? HTTPURLResponse) != nil,
           method.uppercased() == "POST",
           BardiyaRetryPolicy.idempotentPostPaths.contains(path) {
            // The HTTP response is definitive for a chargeable computation;
            // only a transport failure (no response) is ambiguous.
            completion(.dontRetry)
            return
        }

        var retryAfter: Int?
        if let http = response as? HTTPURLResponse {
            let status = http.statusCode
            if status == 429,
               http.value(forHTTPHeaderField: "X-Billing-Plane")?.trimmingCharacters(in: .whitespaces).lowercased() == "write" {
                completion(.dontRetry)
                return
            }
            guard BardiyaRetryPolicy.isTransient(status) else {
                completion(.dontRetry)
                return
            }
            retryAfter = BardiyaRetryPolicy.retryAfterSeconds(
                http.value(forHTTPHeaderField: "Retry-After")
            )
            let credits = http.value(forHTTPHeaderField: "X-Free-Sandbox-Credits-Remaining")
            if status == 429, retryAfter == nil, credits?.trimmingCharacters(in: .whitespaces) == "0" {
                // Terminal sandbox exhaustion: the balance never refills.
                completion(.dontRetry)
                return
            }
        } else {
            // Transport failure before a response arrived.
            retryAfter = nil
        }

        let wait = BardiyaRetryPolicy.delay(
            attempt: attempt,
            retryAfterSeconds: retryAfter,
            baseDelay: baseDelay,
            maxRetryAfter: maxRetryAfter
        )
        if wait <= 0 {
            completion(.retry)
            return
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + wait) {
            completion(.retry)
        }
    }

    /// Clears the per-request attempt counter and fallback marker on completion.
    func didComplete<T>(
        urlRequest: URLRequest,
        urlSession: URLSessionProtocol,
        requestBuilder: RequestBuilder<T>,
        data: Data?,
        response: URLResponse?,
        result: Result<T, Error>
    ) {
        let key = ObjectIdentifier(requestBuilder)
        lock.bardiyaWithLock {
            attempts[key] = nil
            fallbackToWritePlane.remove(key)
        }
    }
}

extension NSLock {
    fileprivate func bardiyaWithLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
