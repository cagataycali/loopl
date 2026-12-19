import XCTest
#if canImport(LooplApp)
@testable import Loopl
@testable import LooplApp
import LooplAppleTools

@MainActor final class SharingConsentTests: XCTestCase {
    typealias Replay = HFHubClientTests.ReplayTransport

    private func prepare() async throws -> (HubShare, Replay) {
        let t = Replay()
        t.on("GET", "/api/whoami-v2", text: #"{"name":"me","type":"user","auth":{"accessToken":{"role":"write"}}}"#)
        t.on("GET", "/api/datasets", text: """
            [{"id":"me/private","private":true,"tags":["loopl-conversations"]},
             {"id":"me/public","private":false},{"id":"other/private","private":true}]
            """)
        t.on("GET", "/datasets/me/private/resolve/main/README.md", text: "A private dataset")
        t.on("GET", "/api/datasets/me/private", text: #"{"id":"me/private","private":true}"#)
        t.on("POST", "/api/datasets/me/private/commit/main", text: """
            {"commitOid":"abc","commitUrl":"https://huggingface.co/datasets/me/private/commit/abc"}
            """)
        let account = HFAccount(store: HFMemoryTokenStore())
        try account.setToken("hf_example_in_memory_only")
        let thread = SavedConversation(id: UUID(), title: "Trip", updated: Date(), modelName: "Local", items: [
            .user("Review https://example.org/personal"),
            .tool(name: "current_time", args: [:], result: "private result", isError: false, ms: 1),
            .assistant("OK")
        ])
        let share = HubShare(conversations: [thread], account: account, transport: t)
        await share.proceed()
        XCTAssertEqual(share.stage, .repo)
        XCTAssertEqual(share.datasets.map(\.id), ["me/private"])
        XCTAssertEqual(share.targetRepo, "me/private")
        XCTAssertTrue(share.redaction.stripImages && share.redaction.stripToolResults && share.redaction.anonymiseURLs)
        return (share, t)
    }

    func testFullExportOmitsLocalRecordingPathsHeadersAndUnfinishedMedia() throws {
        let path = "/private/local device/a.attachments/clip.m4a"
        let thread = SavedConversation(id: UUID(), title: "Audio", updated: Date(), modelName: "Local", items: [
            .user("Transcribe this\n[audio attached: \(path) (1.3 s) — call transcribe with this path to hear it]"),
            .tool(name: "transcribe", args: ["path": .string(path)], result: "Read \(path)", isError: false, ms: 1),
            .tool(name: "http", args: ["headers": ["Cookie": "privatecookie"], "url": "HTTPS://PRIVATE.EXAMPLE/info"],
                  result: "ok", isError: false, ms: 1),
            .assistant("I read \(URL(fileURLWithPath: path).absoluteString)"),
            .user("No answer yet", images: nil, videos: [.init(path: "/unfinished.mov", duration: 1)])
        ])
        let row = try ConversationExport.record(thread.exportThread(), options: .init(redaction: .init(anonymiseURLs: true)))
        for value in ["clip.m4a", "privatecookie", "PRIVATE.EXAMPLE", "unfinished.mov", "No answer yet"] {
            XCTAssertFalse(row.line.contains(value), value)
        }
        XCTAssertTrue(row.line.contains("[recording]"))
        XCTAssertTrue(row.line.contains("Transcribe this"))
    }

    func testOnlyExplicitApprovalCanSendAReviewedPayloadOnce() async throws {
        let (share, t) = try await prepare()
        share.reviewUpload()
        let first = try XCTUnwrap(share.pending)
        XCTAssertFalse(first.shard.jsonl.contains("private result"))
        XCTAssertFalse(first.shard.jsonl.contains("example.org/personal"))
        share.cancelUpload()
        await share.approveUpload(first.id)
        share.reviewUpload()
        let second = try XCTUnwrap(share.pending)
        await share.approveUpload(first.id)
        XCTAssertTrue(t.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
        await share.approveUpload(second.id)
        await share.approveUpload(second.id)
        guard case .done(_, 1, 0) = share.stage else { return XCTFail("Expected one upload") }
        XCTAssertEqual(t.requests.filter { $0.httpMethod == "POST" }.count, 1)
        XCTAssertEqual(t.requests.dropLast().last?.url?.path, "/api/datasets/me/private")
        let body = try XCTUnwrap(t.last.httpBody)
        XCTAssertTrue(String(decoding: body, as: UTF8.self).contains(Data(second.shard.jsonl.utf8).base64EncodedString()))
    }

    func testChangingSettingsOrDestinationInvalidatesPermission() async throws {
        let (share, t) = try await prepare()
        share.reviewUpload()
        let approval = try XCTUnwrap(share.pending)
        share.redaction.stripImages = false
        await share.approveUpload(approval.id)
        XCTAssertNil(share.pending)
        share.reviewUpload()
        let moved = try XCTUnwrap(share.pending)
        share.chosenRepo = "me/elsewhere"
        await share.approveUpload(moved.id)
        XCTAssertTrue(t.requests.allSatisfy { $0.httpMethod == "GET" })
    }

    func testNeverCommitAfterVisibilityChangeOrNameCollision() async throws {
        let (share, t) = try await prepare()
        share.reviewUpload()
        t.on("GET", "/api/datasets/me/private", text: #"{"id":"me/private","private":false}"#)
        let first = try XCTUnwrap(share.pending)
        await share.approveUpload(first.id)
        guard case .failed = share.stage else { return XCTFail("Public dataset accepted") }
        share.retry()
        share.chosenRepo = nil
        t.on("POST", "/api/repos/create", status: 409, text: #"{"error":"already exists"}"#)
        share.reviewUpload()
        let second = try XCTUnwrap(share.pending)
        await share.approveUpload(second.id)
        guard case .failed = share.stage else { return XCTFail("Existing repo accepted") }
        XCTAssertFalse(t.requests.contains { $0.url?.path.contains("/commit/") == true })
    }

    func testOfflineLocationStaysLocalIfConnectivityChangesWhileWaitingForAFix() async throws {
        let previous = NetworkPolicy.isOffline
        defer { NetworkPolicy.setOffline(previous) }
        let hooks = HookRegistry()
        hooks.addHook(AppApprovalPolicy())
        let use = ToolUse(toolUseId: "fix", name: "location", input: [:])
        NetworkPolicy.setOffline(true)
        let offline = try await hooks.invoke(BeforeToolCallEvent(toolUse: use, selectedTool: LocationTool()))
        NetworkPolicy.setOffline(false)
        XCTAssertNil(offline.approval)
        XCTAssertFalse(try XCTUnwrap(offline.selectedTool as? LocationTool).allowPlaceLookup)
        let online = try await hooks.invoke(BeforeToolCallEvent(toolUse: use, selectedTool: LocationTool()))
        XCTAssertTrue(try XCTUnwrap(online.approval).title.contains("Apple"))
        XCTAssertTrue(try XCTUnwrap(online.selectedTool as? LocationTool).allowPlaceLookup)
        XCTAssertFalse(LocationTool().allowPlaceLookup)
    }

    func testEveryWebRequestAndAppLinkNeedsExplicitConsent() async throws {
        let hooks = HookRegistry()
        hooks.addHook(AppApprovalPolicy())
        for method in HttpTool.methods {
            let use = ToolUse(toolUseId: method, name: "http", input: [
                "url": "https://example.com/path?q=personal", "method": .string(method),
                "headers": ["Authorization": "secret"]
            ])
            let event = try await hooks.invoke(BeforeToolCallEvent(toolUse: use, selectedTool: HttpTool()))
            let card = try XCTUnwrap(event.approval)
            XCTAssertEqual(card.host, "example.com")
            XCTAssertEqual(card.url, "https://example.com/path?q=personal")
            XCTAssertEqual(card.headers["Authorization"], "•••")
            XCTAssertGreaterThanOrEqual(card.risk, .medium)
        }
        let link = ToolUse(toolUseId: "open", name: "open_app", input: [
            "url": "maps://", "params": ["q": "home"], "fallback_url": "https://example.org/map"
        ])
        let event = try await hooks.invoke(BeforeToolCallEvent(toolUse: link, selectedTool: OpenAppTool()))
        let card = try XCTUnwrap(event.approval)
        XCTAssertTrue(card.url?.contains("q=home") == true)
        XCTAssertTrue(card.detail?.contains("https://example.org/map") == true)
    }
}
#endif
