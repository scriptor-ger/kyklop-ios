// The single place where requests to the Valetudo API are built and their responses validated.
// Address handling, authentication, timeouts, retries and error mapping are therefore the
// same for every endpoint, including the map and its event stream.

import Foundation

/// Builds, sends and validates HTTP requests to a Valetudo robot.
nonisolated enum ValetudoHTTP {
    /// Timeout for ordinary requests.
    static let defaultTimeout: TimeInterval = 15
    /// Timeout for status requests. Valetudo answers immediately on the home network; a short
    /// limit reveals a lost connection quickly instead of leaving stale state on screen.
    static let statusTimeout: TimeInterval = 5

    /// Dedicated session instead of `URLSession.shared` so redirects can be checked.
    private static let session = URLSession(configuration: .default, delegate: RedirectGuard(), delegateQueue: nil)

    /// Builds a request for `path` relative to the robot address. Addresses without a scheme
    /// default to HTTP; Basic authentication is added when credentials are configured.
    static func request(
        path: String,
        method: String = "GET",
        configuration: RobotConfiguration,
        timeout: TimeInterval = defaultTimeout
    ) throws -> URLRequest {
        let trimmed = configuration.address.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard var components = URLComponents(string: value), let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme), components.host != nil else { throw ValetudoConnectionError.invalidAddress }
        // With a host, the path needs a leading slash; otherwise `components.url` returns nil.
        components.path = "/" + components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = components.url?.appending(path: path) else { throw ValetudoConnectionError.invalidAddress }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !configuration.username.isEmpty || !configuration.password.isEmpty {
            let credentials = Data("\(configuration.username):\(configuration.password)".utf8).base64EncodedString()
            request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    /// Sends a GET request and decodes the JSON response.
    static func get<Response: Decodable>(
        _ path: String,
        configuration: RobotConfiguration,
        timeout: TimeInterval = defaultTimeout
    ) async throws -> Response {
        let data = try await send(request(path: path, configuration: configuration, timeout: timeout))
        return try JSONDecoder().decode(Response.self, from: data)
    }

    /// Sends `body` as JSON and ignores the response body.
    static func sendJSON<Body: Encodable>(_ path: String, method: String, body: Body, configuration: RobotConfiguration) async throws {
        var request = try request(path: path, method: method, configuration: configuration)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await send(request)
    }

    /// Sends the request; a GET is retried once after a brief connection drop.
    static func send(_ request: URLRequest) async throws -> Data {
        do {
            return try await sendOnce(request)
        } catch let error as URLError where request.httpMethod == "GET"
            && [.networkConnectionLost, .cannotConnectToHost].contains(error.code) {
            try Task.checkCancellation()
            return try await sendOnce(request)
        }
    }

    /// Opens a continuous byte stream, for example for server-sent events.
    static func bytes(for request: URLRequest) async throws -> URLSession.AsyncBytes {
        let (bytes, response) = try await session.bytes(for: request)
        try validate(response)
        return bytes
    }

    private static func sendOnce(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        try validate(response)
        return data
    }

    /// Maps non-2xx status codes to connection errors; 401 and 403 mean authentication is required.
    private static func validate(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else { throw ValetudoConnectionError.invalidResponse }
        switch response.statusCode {
        case 200..<300: return
        case 401, 403: throw ValetudoConnectionError.authenticationRequired
        default: throw ValetudoConnectionError.serverError(response.statusCode)
        }
    }
}

/// Follows redirects only within the same host and never from HTTPS to HTTP. Otherwise a device
/// at the robot address could steer the credentials URLSession forwards on a redirect to a
/// foreign server. Valetudo itself never redirects.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let original = task.originalRequest?.url, let target = request.url,
              original.host()?.lowercased() == target.host()?.lowercased(),
              original.scheme?.lowercased() == target.scheme?.lowercased() || target.scheme?.lowercased() == "https"
        else { return completionHandler(nil) }
        completionHandler(request)
    }
}
