import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// RequestBuilderFactory that binds every generated request to a client-scoped
/// `URLSession` configured with `BardiyaOptions.timeout` (and optional custom
/// `URLProtocol` classes for transport testing).
final class BardiyaURLSessionRequestBuilderFactory: RequestBuilderFactory, @unchecked Sendable {
    let sessionConfiguration: URLSessionConfiguration
    let session: URLSession

    init(timeout: TimeInterval, protocolClasses: [AnyClass]? = nil) {
        let config = URLSessionConfiguration.default
        let clamped = max(0.001, timeout)
        config.timeoutIntervalForRequest = clamped
        config.timeoutIntervalForResource = clamped
        if let protocolClasses, !protocolClasses.isEmpty {
            config.protocolClasses = protocolClasses
        }
        self.sessionConfiguration = config
        self.session = URLSession(configuration: config)
    }

    func getNonDecodableBuilder<T>() -> RequestBuilder<T>.Type {
        BardiyaURLSessionRequestBuilder<T>.self
    }

    func getBuilder<T: Decodable>() -> RequestBuilder<T>.Type {
        BardiyaURLSessionDecodableRequestBuilder<T>.self
    }
}

final class BardiyaURLSessionRequestBuilder<T: Sendable>: URLSessionRequestBuilder<T>, @unchecked Sendable {
    override func createURLSession() -> URLSessionProtocol {
        if let factory = apiConfiguration.requestBuilderFactory as? BardiyaURLSessionRequestBuilderFactory {
            return factory.session
        }
        return super.createURLSession()
    }
}

final class BardiyaURLSessionDecodableRequestBuilder<T: Decodable & Sendable>: URLSessionDecodableRequestBuilder<T>, @unchecked Sendable {
    override func createURLSession() -> URLSessionProtocol {
        if let factory = apiConfiguration.requestBuilderFactory as? BardiyaURLSessionRequestBuilderFactory {
            return factory.session
        }
        return super.createURLSession()
    }
}
