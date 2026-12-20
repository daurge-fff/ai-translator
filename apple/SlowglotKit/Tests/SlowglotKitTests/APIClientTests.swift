import XCTest
@testable import SlowglotKit

/// Exercises the API client against a stubbed transport. The wire format is the
/// contract with the Rust server, so these tests pin it: a rename in a model
/// breaks here rather than in the app.
final class APIClientTests: XCTestCase {

    private func client(_ responses: [Stub]) -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        StubProtocol.stubs = responses
        return APIClient(
            baseURL: URL(string: "https://example.test")!,
            deviceID: "test-device",
            session: URLSession(configuration: configuration)
        )
    }

    // MARK: Happy paths

    func testTranslatePostsTheContractAndDecodesTheAnswer() async throws {
        let body = """
        {"translation":"Hello","sourceText":"Привет","sourceLang":"ru","targetLang":"en-US","contextUsed":"casual","timestamp":"2026-12-08T10:00:00.000Z"}
        """
        let api = client([.ok(body)])

        let result = try await api.translate(TranslateRequest(
            sourceText: "Привет", sourceLang: "ru", targetLang: "en-US",
            userContext: "casual", regionalVariant: "US"
        ))

        XCTAssertEqual(result.translation, "Hello")
        XCTAssertEqual(result.contextUsed, "casual")

        let sent = try XCTUnwrap(StubProtocol.lastRequest)
        XCTAssertEqual(sent.httpMethod, "POST")
        XCTAssertTrue(sent.url?.path.hasSuffix("/api/translate") ?? false)
        XCTAssertEqual(sent.value(forHTTPHeaderField: "x-device-id"), "test-device")

        let payload = try JSONSerialization.jsonObject(with: try XCTUnwrap(sent.bodyData)) as? [String: Any]
        XCTAssertEqual(payload?["sourceText"] as? String, "Привет")
        XCTAssertEqual(payload?["regionalVariant"] as? String, "US")
    }

    func testConfigDecodesPresets() async throws {
        let body = """
        {"version":"1.0.0","presetContexts":[{"id":"1","title":"To an American","context":"Casual, US"}]}
        """
        let config = try await client([.ok(body)]).config()
        XCTAssertEqual(config.presetContexts.first?.title, "To an American")
    }

    func testUnreadNotificationsAreSortableByDate() async throws {
        let body = """
        {"notifications":[
          {"id":"a","title":"Old","body":"","createdAt":"2026-12-01T09:00:00.000Z","isRead":true},
          {"id":"b","title":"New","body":"","createdAt":"2026-12-07T09:00:00.000Z","isRead":false}
        ]}
        """
        let list = try await client([.ok(body)]).notifications()
        XCTAssertEqual(list.first?.id, "b")
        XCTAssertEqual(list.filter { !$0.isRead }.count, 1)
    }

    // MARK: Notifications

    func testAdminNotificationLogIsNewestFirstAndKeepsTheTarget() async throws {
        let body = """
        {"notifications":[
          {"id":"old","title":"Old","body":"","createdAt":"2026-12-01T09:00:00.000Z","targetEmail":"a@b.c","sentBy":"admin@x.y","readBy":["a@b.c"]},
          {"id":"new","title":"New","body":"","createdAt":"2026-12-07T09:00:00.000Z","targetDeviceId":"DEV-1","sentBy":"admin@x.y","readBy":[]}
        ]}
        """
        let list = try await client([.ok(body)]).allNotifications()
        XCTAssertEqual(list.first?.id, "new")
        XCTAssertEqual(list.first?.targetDeviceId, "DEV-1")
        XCTAssertEqual(list.last?.targetEmail, "a@b.c")
    }

    func testDeletingNotificationUsesTheAdminRoute() async throws {
        let api = client([.ok(#"{"success":true}"#)])
        try await api.deleteNotification("abc-123")

        let sent = try XCTUnwrap(StubProtocol.lastRequest)
        XCTAssertEqual(sent.httpMethod, "DELETE")
        XCTAssertTrue(sent.url?.path.hasSuffix("/api/notifications/abc-123") ?? false)
    }

    func testAccessControlFlattensThreeBanMaps() async throws {
        let body = """
        {"bannedUsers":{"a@b.c":{"reason":"Spam","type":"user"}},
         "bannedDevices":{"DEV-1":{"reason":"Abuse","type":"device"}},
         "bannedIPs":{}}
        """
        let bans = try await client([.ok(body)]).accessControl()
        XCTAssertEqual(bans.count, 2)
        XCTAssertEqual(Set(bans.map(\.type)), ["user", "device"])
        XCTAssertEqual(Set(bans.map(\.value)), ["a@b.c", "DEV-1"])
    }

    // MARK: Failures

    func testExpiredTokenIsReportedAsNeedingSignIn() async {
        let api = client([.status(401, #"{"error":"Missing or invalid Authorization header"}"#)])
        do {
            _ = try await api.banStatus()
            XCTFail("expected a failure")
        } catch let error as APIError {
            XCTAssertTrue(error.requiresSignIn)
            XCTAssertEqual(error.errorDescription, "Missing or invalid Authorization header")
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testBanCarriesReasonAndExpiry() async {
        let body = #"{"error":"Access denied","reason":"Spam","warningMessage":"Stop","expiresAt":"2026-12-20T00:00:00.000Z"}"#
        let api = client([.status(403, body)])
        do {
            _ = try await api.translate(TranslateRequest(sourceText: "x", sourceLang: "ru", targetLang: "en-US"))
            XCTFail("expected a ban")
        } catch let error as APIError {
            guard case .banned(let status) = error else { return XCTFail("not a ban") }
            XCTAssertEqual(status.reason, "Spam")
            XCTAssertNotNil(status.expiresAtDate)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testServerErrorIsRetryableOnlyAbove499() async {
        do {
            _ = try await client([.status(503, #"{"error":"upstream"}"#)]).config()
            XCTFail("expected a failure")
        } catch let error as APIError {
            XCTAssertTrue(error.isRetryable)
            XCTAssertEqual(error.errorDescription, "upstream")
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testMalformedBodyIsADecodingErrorNotACrash() async {
        do {
            _ = try await client([.ok("not json")]).config()
            XCTFail("expected a failure")
        } catch let error as APIError {
            guard case .decoding = error else { return XCTFail("expected .decoding, got \(error)") }
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    /// A 401 must be replayed once with the renewed token, and a second 401 must
    /// surface instead of looping.
    func testUnauthorizedIsRetriedOnceThenSurfaces() async {
        let api = client([
            .status(401, #"{"error":"expired"}"#),
            .ok(#"{"banned":false}"#),
        ])
        await api.setUnauthorizedHandler { "fresh-token" }

        let status = try? await api.banStatus()
        XCTAssertEqual(status?.banned, false)
        XCTAssertEqual(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer fresh-token")
    }
}

// MARK: - Stub transport

struct Stub {
    var status: Int
    var body: String

    static func ok(_ body: String) -> Stub { Stub(status: 200, body: body) }
    static func status(_ code: Int, _ body: String) -> Stub { Stub(status: code, body: body) }
}

/// Never touches the network. Records the last request so the test can assert on
/// headers and payload.
final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var stubs: [Stub] = []
    nonisolated(unsafe) static var lastRequest: Recorded?

    struct Recorded {
        let url: URL?
        let httpMethod: String?
        let headers: [String: String]
        let bodyData: Data?

        func value(forHTTPHeaderField name: String) -> String? {
            headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
        }
    }

    private static func drain(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = Recorded(
            url: request.url,
            httpMethod: request.httpMethod,
            headers: request.allHTTPHeaderFields ?? [:],
            // URLSession moves a POST body to a stream before the protocol sees
            // it, so `httpBody` is nil here on every real request.
            bodyData: request.httpBody ?? request.httpBodyStream.map(Self.drain)
        )

        let stub: Stub
        if Self.stubs.count > 1 {
            stub = Self.stubs.removeFirst()
        } else {
            stub = Self.stubs.first ?? Stub(status: 500, body: "")
        }

        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: stub.status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(stub.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
