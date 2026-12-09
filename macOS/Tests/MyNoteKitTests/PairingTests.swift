import XCTest
@testable import MyNoteKit

final class PairingCodecTests: XCTestCase {

    func testMakeCodeIsUniqueBase64Url43Chars() throws {
        let a = try PairingCodec.makeCode()
        let b = try PairingCodec.makeCode()
        XCTAssertEqual(a.count, PairingCodec.codeLength)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(a.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    }

    func testPayloadRoundTrip() throws {
        let code = try PairingCodec.makeCode()
        XCTAssertEqual(PairingCodec.code(fromPayload: PairingCodec.payload(code: code)), code)
        XCTAssertTrue(PairingCodec.payload(code: code).hasPrefix("https://syuhadak27.github.io/Notes-Desktop/pairing.html?code="))
        XCTAssertEqual(PairingCodec.code(fromPayload: "mynote-pair:\(code)"), code) // payload app lama
        XCTAssertEqual(PairingCodec.code(fromPayload: "https://example.com/p?x=1&code=\(code)&lagi=2"), code)
        XCTAssertEqual(PairingCodec.code(fromPayload: "  \(code)\n"), code)
        XCTAssertNil(PairingCodec.code(fromPayload: "mynote-pair:terlalu-pendek"))
        XCTAssertNil(PairingCodec.code(fromPayload: String(repeating: "a", count: 42) + "/"))
        XCTAssertNil(PairingCodec.code(fromPayload: ""))
    }

    private func nodeData(_ dict: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: dict)
    }

    func testParsePendingNode() {
        let node = PairingCodec.parseNode(data: nodeData([
            "status": "pending", "expiresAt": 10_000, "createdAt": 5_000, "device": "MacBook"
        ]))
        XCTAssertEqual(node?.status, "pending")
        XCTAssertEqual(node?.expiresAt, 10_000)
        XCTAssertEqual(node?.createdAt, 5_000)
        XCTAssertEqual(node?.device, "MacBook")
        XCTAssertNil(node?.googleIdToken)
    }

    func testParseNullOrGarbageIsNil() {
        XCTAssertNil(PairingCodec.parseNode(data: Data("null".utf8)))
        XCTAssertNil(PairingCodec.parseNode(data: Data("bukan-json".utf8)))
        XCTAssertNil(PairingCodec.parseNode(data: nodeData(["status": "pending"]))) // tanpa expiresAt
    }

    func testClassifyPendingThenExpired() {
        let node = PairingNode(status: "pending", expiresAt: 1_000, createdAt: 0)
        XCTAssertEqual(PairingCodec.classify(node: node, nowMs: 999),
                       .pending(node))
        XCTAssertEqual(PairingCodec.classify(node: node, nowMs: 1_001), .expired)
        XCTAssertEqual(PairingCodec.classify(node: nil, nowMs: 0), .gone)
    }

    func testClassifyClaimedNeedsTokenAndBeatsExpiry() {
        var claimed = PairingNode(status: "claimed", expiresAt: 1_000, createdAt: 0,
                                  googleIdToken: "token-google", claimedUid: "uid1")
        XCTAssertEqual(PairingCodec.classify(node: claimed, nowMs: 500), .claimed(claimed))
        // Token sudah ditulis HP sebelum kedaluwarsa; token Google berlaku 1 jam,
        // jadi klaim tetap diterima walau dibaca sedikit melewati expiresAt.
        XCTAssertEqual(PairingCodec.classify(node: claimed, nowMs: 2_000), .claimed(claimed))
        claimed.googleIdToken = ""
        XCTAssertEqual(PairingCodec.classify(node: claimed, nowMs: 500), .pending(claimed))
    }

    func testPairingConfiguredNeedsOnlyFirebaseKey() {
        var config = AuthConfiguration()
        XCTAssertFalse(config.isPairingConfigured)
        config.firebaseAPIKey = "AIza-contoh"
        XCTAssertTrue(config.isPairingConfigured)
        XCTAssertFalse(config.isConfigured) // OAuth langsung tetap butuh client ID Google
    }
}
