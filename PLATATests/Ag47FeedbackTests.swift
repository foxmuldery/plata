import XCTest
@testable import PLATA

private final class FeedbackStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        XCTAssertEqual(request.url, Ag47Feedback.endpoint)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        guard let key = request.value(forHTTPHeaderField: "X-Test-Status"), let code = Int(key), code > 0 else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if code != 204 {
            client?.urlProtocol(self, didLoad: Data((code == 202 ? #"{"ok":false}"# : #"{"ok":true,"forwarded":true}"#).utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor final class Ag47FeedbackTests: XCTestCase {
    func testPrivateDraftAndMail() throws {
        let draft = Ag47Feedback(origin: .restore, category: .billing, text: "A+&?# 中文\nB", email: " ", includeDevice: false)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String:String])
        XCTAssertEqual(json, ["app_id":"ag47","category":"billing","message":draft.message])
        let url = try XCTUnwrap(draft.mailURL)
        XCTAssertEqual(url.scheme,"mailto")
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.last?.value, draft.message)
        XCTAssertFalse(url.absoluteString.contains("restore_purchase"))
    }

    func testBoundsAndOptIn() throws {
        for n in [3,4,2000,2001] {
            let draft = Ag47Feedback(origin: .photoWrite, category: .bug, text: String(repeating: "字", count:n), email: "qa+1@example.org", includeDevice: true)
            XCTAssertEqual(draft.valid,(4...2000).contains(n))
            XCTAssertEqual(draft.diagnostics?["context"],"photo_write")
            XCTAssertTrue(try XCTUnwrap(draft.mailURL).absoluteString.contains("qa%2B1"))
        }
        XCTAssertFalse(Ag47Feedback(origin: .settings, category: .other, text:"Test",email:"hello\nbcc:a@example.org",includeDevice:false).valid)
    }

    func testRelayAndOfflineKeepDraft() async {
        let draft = Ag47Feedback(origin: .settings, category: .idea, text: "test draft",email:"",includeDevice:false)
        for code in [200,204,202,400,429,502,0] {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [FeedbackStub.self]
            config.httpAdditionalHeaders = ["X-Test-Status":String(code)]
            let ok = await draft.submit(using: config)
            XCTAssertEqual(ok,code == 200 || code == 204,"status \(code)")
            XCTAssertEqual(draft.message,"test draft")
        }
    }
}
