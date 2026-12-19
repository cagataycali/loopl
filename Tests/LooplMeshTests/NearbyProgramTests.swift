import BluetoothMessaging
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Foundation
import Loopl
import LooplRuntimes
import XCTest
@testable import LooplMesh

private actor TestModel: Model {
    nonisolated let kind: RuntimeKind
    let loadedModelId: String?
    var params = GenerationParams()
    struct Input: Sendable {
        let messages: [Message]
        let toolCount: Int
        let prompt: String?
        let temperature: Float
        let guest: GenerationParams.Guest?
    }
    private(set) var calls: [Input] = []
    private(set) var cancelledRepeat = false
    private func stoppedRepeating() { cancelledRepeat = true }

    init(vision: Bool = false) { kind = vision ? .mlx : .gguf; loadedModelId = "demo" }
    func load(_ spec: ModelSpec, from directory: URL?, progress: @Sendable @escaping (Double) -> Void) async throws {}
    func unload() async {}
    func updateConfig(_ params: GenerationParams) { self.params = params }
    static func availability() -> RuntimeAvailability { .ok }

    private func record(_ input: Input) { calls.append(input) }
    nonisolated func stream(_ messages: [Message], toolSpecs: [ToolSpec], systemPrompt: String?) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let work = Task {
                let settings = await params.forRequest
                await record(Input(messages: messages, toolCount: toolSpecs.count, prompt: systemPrompt,
                                   temperature: settings.temperature, guest: GenerationParams.guest))
                continuation.yield(.messageStart(role: .assistant))
                continuation.yield(.contentBlockStart(.reasoning))
                continuation.yield(.contentBlockDelta(.reasoning("HIDDEN")))
                continuation.yield(.contentBlockStop)
                let command = messages.first?.text
                if command == "hang" { try? await Task.sleep(for: .seconds(60)) }
                if command == "repeat" {
                    continuation.yield(.contentBlockStart(.text))
                    for _ in 0..<100 {
                        continuation.yield(.contentBlockDelta(.text("- **Bilgi:** ")))
                        continuation.yield(.contentBlockDelta(.text("– colon, separator\n")))
                        do { try await Task.sleep(for: .milliseconds(30)) }
                        catch { await stoppedRepeating(); return }
                    }
                    continuation.yield(.contentBlockStop)
                    continuation.yield(.messageStop(.endTurn))
                    continuation.finish()
                    return
                }
                if command == "correct" {
                    continuation.yield(.contentBlockStart(.text))
                    for i in 1...12 {
                        continuation.yield(.contentBlockDelta(.textReplace("Here is the time and place.\nDraft \(i)")))
                    }
                    continuation.yield(.contentBlockDelta(.textReplace("Meet at Gate 8.")))
                    continuation.yield(.contentBlockStop)
                    continuation.yield(.messageStop(.endTurn))
                    continuation.finish()
                    return
                }
                if command == "tool" {
                    continuation.yield(.contentBlockStart(.toolUse(toolUseId: "id", name: "secret")))
                    continuation.yield(.contentBlockDelta(.toolUse(input: "INTERNAL")))
                    continuation.yield(.contentBlockStop)
                    continuation.yield(.messageStop(.toolUse))
                } else {
                    continuation.yield(.contentBlockStart(.text))
                    for fragment in ["**Hello", " from", " loopl**", " 🌍"] {
                        if Task.isCancelled { break }
                        continuation.yield(.contentBlockDelta(.text(fragment)))
                        try? await Task.sleep(for: .milliseconds(command == "slow" ? 390 : 22))
                    }
                    continuation.yield(.contentBlockStop)
                    continuation.yield(.messageStop(.endTurn))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }
}

@MainActor
private final class Network {
    let program = NearbyProgram()
    let gate = ModelGate()
    let phone, stranger: Messenger
    let near, far: Messenger
    let hostRadio = LoopbackTransport()
    let phoneRadio = LoopbackTransport()
    let a = LoopbackTransport(), b = LoopbackTransport(), c = LoopbackTransport()
    var hostID: PeerID { PeerID(program.address.replacingOccurrences(of: " ", with: ""))! }
    var announcements: [String] = []
    var frames: [StreamPacket] = []
    struct Reply: Decodable {
        let v: Int
        let path: [String]
        let type, id, text: String
        let seq: Int?
    }
    var replies: [Reply] = []
    var watcher: Task<Void, Never>?
    var strangerWatcher: Task<Void, Never>?
    var leaked = false

    init() throws {
        phone = try Messenger(identity: Identity(), name: "Guest", transport: phoneRadio)
        near = try Messenger(identity: Identity(), name: "Relay 1", transport: a)
        far = try Messenger(identity: Identity(), name: "Relay 2", transport: b)
        stranger = try Messenger(identity: Identity(), name: "Guest", transport: c)
        try phone.subscribe("agents/*")
        watcher = Task { [weak self, events = phone.events] in
            for await event in events {
                guard let self, self.program.isRunning else { return }
                switch event {
                case .published(let from, _, let topic, let data, _):
                    if from == hostID, topic == "agents/" + from.hex {
                        announcements.append(String(decoding: data, as: UTF8.self))
                    }
                case .stream(let from, let packet) where from == hostID:
                    frames.append(packet)
                case .message(let message) where message.from == hostID && message.mime == ProgramPacket.mime:
                    guard case .data(let bytes) = message.payload,
                          let r = try? JSONDecoder().decode(Reply.self, from: bytes),
                          r.v == 1, r.path == [hostID.hex] else { XCTFail("Invalid reply"); return }
                    replies.append(r)
                default: break
                }
            }
        }
        strangerWatcher = Task { [weak self, events = stranger.events] in
            for await event in events {
                switch event { case .message, .stream: self?.leaked = true; default: break }
            }
        }
    }

    func connect(_ model: any Model, spec: ModelSpec? = nil) async throws {
        let s = spec ?? ModelSpec(id: "demo", name: "Private checkpoint", repo: "my/private", runtime: model.kind, family: .hermes,
                                  paramsB: 1, sizeBytes: 1, ctxNominal: 4096, ctxUsable8GB: 4096, minRAMGB: 3,
                                  vision: model.kind == .mlx)
        program.start(model: model, spec: s, gate: gate, transport: hostRadio)
        for mesh in [phone, near, far, stranger] { mesh.start() }
        LoopbackTransport.connect(hostRadio, a)
        LoopbackTransport.connect(a, b)
        LoopbackTransport.connect(b, phoneRadio)
        LoopbackTransport.connect(a, c)
        try await wait { self.program.phase == .inviting && self.phone.peers.contains { $0.id == self.hostID && $0.hops == 2 } }
    }

    func pair() async throws {
        XCTAssertTrue(announcements.isEmpty)
        let invitation = program.phrase
        XCTAssertFalse(invitation.isEmpty)
        try phone.send(text: invitation, to: hostID)
        try await wait { if case .confirming = self.program.phase { return true }; return false }
        guard case .confirming(let g) = program.phase else { return XCTFail("No confirmation") }
        XCTAssertEqual(g.address, phone.localID.grouped)
        XCTAssertTrue(announcements.isEmpty)
        program.allow(g)
        try await wait { !self.announcements.isEmpty }
        XCTAssertFalse(announcements[0].contains("private"))
        XCTAssertTrue(announcements[0].contains(program.name))
        XCTAssertTrue(announcements[0].contains("Runs offline"))
        XCTAssertTrue(program.phrase.isEmpty)
        XCTAssertFalse(announcements[0].contains(invitation))
        XCTAssertLessThanOrEqual(announcements[0].utf8.count, 320)
    }

    func send(_ question: String, id: Int, type: String = "ask", sender: Messenger? = nil, jpeg: String? = nil,
              stream: Bool = true, live: String? = "text-v1", path: [String]? = nil, mime: String = ProgramPacket.mime) throws {
        let device = sender ?? phone
        var obj: [String: Any] = ["v": 1, "id": String(format: "%016llx", id), "type": type, "text": question,
                                  "path": path ?? [device.localID.hex], "stream": stream]
        if let live { obj["live"] = live }
        if let jpeg { obj["jpeg"] = jpeg }
        try device.send(JSONSerialization.data(withJSONObject: obj), mime: mime, to: hostID)
    }

    func wait(_ seconds: Int = 10, file: StaticString = #filePath, line: UInt = #line,
              _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !condition() {
            guard ContinuousClock.now < end else {
                XCTFail("Timed out. Host phase \(program.phase) activity \(program.activity) replies \(replies.count)", file: file, line: line)
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func close() {
        watcher?.cancel()
        strangerWatcher?.cancel()
        program.stop()
        for mesh in [phone, near, far, stranger] { mesh.stop() }
    }
}

@MainActor
final class NearbyProgramTests: XCTestCase {
    func testGuestCodeComparesTheWholePendingIdentityWithoutGrantingAccess() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        try await net.connect(model)
        let invitation = net.program.phrase
        try net.phone.send(text: invitation, to: net.hostID)
        try await net.wait { if case .confirming = net.program.phase { return true }; return false }
        guard case .confirming(let guest) = net.program.phase else { return XCTFail() }
        let expected = "btm:" + net.phone.localID.hex
        let different = String(expected.dropLast()) + (expected.last == "f" ? "0" : "f")
        for code in [invitation, "btm:" + net.hostID.hex, "btm:" + net.stranger.localID.hex,
                     different, "btm:" + net.phone.localID.short, expected + "\n", expected + "?share", ""] {
            XCTAssertFalse(net.program.matchesGuestCode(code, for: guest))
        }
        XCTAssertTrue(net.program.matchesGuestCode(expected, for: guest))
        try net.send("before approval", id: 100)
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertEqual(net.program.phase, .confirming(guest))
        XCTAssertTrue(net.announcements.isEmpty)
        let calls = await model.calls
        XCTAssertTrue(calls.isEmpty)
        net.program.allow(guest)
        try await net.wait { !net.announcements.isEmpty }
        XCTAssertFalse(net.program.matchesGuestCode(expected, for: guest))
        net.program.stop()
        XCTAssertFalse(net.program.matchesGuestCode(expected, for: guest))
    }

    func testInviteOnlyThroughTwoRelays() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        try await net.connect(model)
        try net.phone.publish(Data(net.program.phrase.utf8), topic: "chat")
        try net.phone.send(text: "wrong phrase", to: net.hostID)
        try net.send("before", id: 1)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(net.program.phase, .inviting)
        XCTAssertEqual(net.program.verificationCode, "btm:" + net.hostID.hex)
        try await net.pair()
        XCTAssertNil(net.program.verificationCode)
        try net.phone.send(text: "this is not a program request", to: net.hostID)
        try net.send("from someone else", id: 2, sender: net.stranger)
        try net.send("spoofed", id: 3, sender: net.stranger, path: [net.phone.localID.hex])
        try net.send("incorrect type", id: 4, mime: "text/plain")
        try net.send("unrelated", id: 5, type: "answer")
        try net.send("slow", id: 6)
        try net.send("duplicate", id: 6)
        try await net.wait { net.program.delivered == 1 }
        let calls = await model.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.messages, [.user("slow")])
        XCTAssertEqual(calls.first?.toolCount, 0)
        XCTAssertEqual(calls.first?.prompt, LocalAnswer.prompt)
        XCTAssertFalse(net.leaked)
        XCTAssertTrue(net.replies.contains { $0.type == "progress" && $0.seq == 1 })
        XCTAssertTrue(net.replies.allSatisfy { $0.id == "0000000000000006" && !$0.text.contains("HIDDEN") })
        XCTAssertEqual(net.replies.last?.text, "**Hello from loopl** 🌍")
        XCTAssertEqual(net.replies.last?.type, "answer")
        XCTAssertTrue(net.frames.count >= 2)
        XCTAssertTrue(net.frames.allSatisfy {
            $0.stream == 6 && $0.codec == .text && $0.data.starts(with: "0000000000000006:0000:".utf8)
                && !String(decoding: $0.data, as: UTF8.self).contains("HIDDEN")
        })
    }

    func testNotesAndFinalOnlyClients() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        let spec = ModelSpec(id: "demo", name: "Larger model", repo: "local/large", runtime: model.kind,
                             family: .hermes, paramsB: 4, sizeBytes: 1, ctxNominal: 4096, ctxUsable8GB: 4096, minRAMGB: 3)
        try await net.connect(model, spec: spec)
        try await net.pair()
        try net.send("Today is sunny", id: 1, type: "tell")
        try await net.wait { net.program.activity == .noteReceived }
        try net.send("How is the weather?", id: 2, stream: false)
        try await net.wait { net.program.delivered == 1 }
        // Keep the model busy longer than the first reliable update interval.
        try net.send("slow", id: 3, stream: false)
        try await net.wait { net.program.delivered == 2 }
        let calls = await model.calls
        XCTAssertEqual(calls.first?.messages.first?.text, "My note:\nToday is sunny\n\nMy question:\nHow is the weather?")
        XCTAssertEqual(calls.last?.messages, [.user("slow")])
        XCTAssertTrue(calls.allSatisfy { $0.guest == .standard && $0.temperature == GenerationParams().temperature })
        XCTAssertNil(GenerationParams.guest)
        XCTAssertEqual(net.replies.map(\.type), ["answer", "answer"])
        XCTAssertTrue(net.frames.isEmpty)
    }

    func testClientWithoutLiveTextGetsReliableProgressOnly() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        try await net.connect(model)
        try await net.pair()
        try net.send("slow", id: 7, live: nil)
        try await net.wait { net.program.delivered == 1 && net.replies.last?.type == "answer" }
        XCTAssertTrue(net.frames.isEmpty)
        let progress = net.replies.dropLast()
        XCTAssertFalse(progress.isEmpty)
        let answer = try XCTUnwrap(net.replies.last?.text)
        XCTAssertEqual(answer, "**Hello from loopl** 🌍")
        for (index, snapshot) in progress.enumerated() {
            XCTAssertEqual(snapshot.type, "progress")
            XCTAssertEqual(snapshot.seq, index + 1)
            XCTAssertTrue(answer.hasPrefix(snapshot.text))
        }
    }

    func testUTF8Window() throws {
        let text = String(repeating: "🔖merhaba世界", count: 45)
        let packet = try XCTUnwrap(ProgramPacket.preview(text, id: "0123456789abcdef", sequence: 18))
        XCTAssertTrue((309...312).contains(packet.data.count))
        XCTAssertEqual(packet.stream, 0xcdef)
        XCTAssertEqual(packet.sequence, 18)
        let offset = try XCTUnwrap(Int(String(decoding: packet.data[17...20], as: UTF8.self), radix: 16))
        XCTAssertNotNil(String(data: packet.data.dropFirst(22), encoding: .utf8))
        XCTAssertEqual(Data(text.utf8.dropFirst(offset)), packet.data.dropFirst(22))
        let id = "0123456789abcdef"
        let earlier = String(text.dropLast(15))
        XCTAssertNil(ProgramPacket.append(packet, id: id, to: ""))
        XCTAssertNil(ProgramPacket.append(packet, id: id, to: earlier + "x"))
        XCTAssertNil(ProgramPacket.append(packet, id: "1123456789abcdef", to: earlier))
        XCTAssertEqual(ProgramPacket.append(packet, id: id, to: earlier), text)
        XCTAssertNil(ProgramPacket.append(packet, id: id, to: text))
    }
}

extension NearbyProgramTests {
    func testRepeatedAnswerStopsTheProducerAndLeavesTheGuestFreeToAskAgain() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        try await net.connect(model)
        try await net.pair()
        try net.send("repeat", id: 83)
        try await net.wait { net.replies.last?.type == "error" && !net.gate.isBusy }
        XCTAssertEqual(net.program.activity, .repetition)
        XCTAssertEqual(net.replies.last?.text, "failed")
        XCTAssertEqual(net.program.delivered, 0)
        XCTAssertFalse(net.replies.contains { $0.type == "answer" })
        XCTAssertLessThan(net.program.previews, 16)
        for _ in 0..<100 {
            if await model.cancelledRepeat { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let stopped = await model.cancelledRepeat
        XCTAssertTrue(stopped)
        try net.send("correct", id: 84)
        try await net.wait { net.program.delivered == 1 && net.replies.last?.type == "answer" }
        XCTAssertEqual(net.replies.last?.text, "Meet at Gate 8.")
        XCTAssertEqual(net.replies.last?.id, "0000000000000054")
    }

    func testRepeatedLinesIgnoreFormattingAndHandleSplitAndRevisedText() throws {
        var lines = LocalAnswer.AnswerLines()
        try lines.append(String(repeating: "--------------------------------\n", count: 50))
        try lines.append(String(repeating: "OK\n", count: 10))
        let line = "- **Bilgi:** – colon, separator"
        try lines.append(String(repeating: line + "\r\n\n", count: 7))
        try lines.append("A different line\n")
        try lines.append(String(repeating: line + "\n", count: 7))
        try lines.append("  - **Bil")
        try lines.append("gi:** – colon, separator  ")
        XCTAssertThrowsError(try lines.finishLine()) { error in
            XCTAssertEqual(error as? ProgramPacket.Failure, .repetition)
        }
    }

    func testBusyCancellationAndSessionIsolation() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        try await net.connect(model)
        try await net.pair()
        let oldID = net.hostID
        guard case .hosting(let oldGuest) = net.program.phase else { return XCTFail() }
        try net.send("hang", id: 70)
        try await net.wait { net.gate.isBusy }
        try net.send("busy", id: 71)
        try await net.wait { net.replies.last?.text == "busy" }
        net.program.stop()
        try await net.wait { !net.gate.isBusy }
        XCTAssertEqual(net.program.address, "")
        try await net.connect(model)
        XCTAssertNotEqual(oldID, net.hostID)
        net.program.allow(oldGuest)
        XCTAssertEqual(net.program.phase, .inviting)
        try net.phone.send(text: net.program.phrase, to: net.hostID)
        try await net.wait { if case .confirming = net.program.phase { return true }; return false }
        XCTAssertFalse(net.program.matchesGuestCode("btm:" + net.phone.localID.hex, for: oldGuest))
        net.program.allow(oldGuest)
        guard case .confirming = net.program.phase else { return XCTFail("Old approval carried over") }
    }

    func testDeniedPhotoInvalidPathAndNoTools() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        try await net.connect(model)
        try await net.pair()
        try net.send("invalid", id: 54, jpeg: "https://example.com")
        try await net.wait { net.replies.last?.text == "photo" }
        try net.send("loop", id: 55, path: [net.hostID.hex, net.phone.localID.hex])
        try await net.wait { net.replies.last?.text == "loop" }
        try net.send("tool", id: 56)
        try await net.wait { net.replies.last?.text == "failed" }
        let calls = await model.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertTrue(net.frames.isEmpty)
        XCTAssertTrue(net.replies.allSatisfy { $0.type == "error" })
    }

    func testGuestCheckAfterInvitationTimeoutCannotApprove() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        net.program.inviteLifetime = .seconds(3)
        try await net.connect(model)
        try net.phone.send(text: net.program.phrase, to: net.hostID)
        try await net.wait { if case .confirming = net.program.phase { return true }; return false }
        guard case .confirming(let guest) = net.program.phase else { return XCTFail() }
        let code = "btm:" + net.phone.localID.hex
        XCTAssertTrue(net.program.matchesGuestCode(code, for: guest))
        try await net.wait { net.program.phase == .ended(.expired) }
        XCTAssertFalse(net.program.matchesGuestCode(code, for: guest))
        net.program.allow(guest)
        XCTAssertTrue(net.announcements.isEmpty)
        XCTAssertEqual(net.program.phase, .ended(.expired))
    }

    func testExpiryAndGenerationDeadline() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        net.program.answerLifetime = .milliseconds(280)
        net.program.idleLifetime = .seconds(2)
        try await net.connect(model)
        try await net.pair()
        try net.send("hang", id: 1)
        try await net.wait { net.replies.last?.text == "failed" && !net.gate.isBusy }
        try await net.wait { net.program.phase == .ended(.expired) }
        XCTAssertTrue(net.program.phrase.isEmpty)
        XCTAssertTrue(net.program.address.isEmpty)
    }

    func testRealGGUFOverTwoRelays() async throws {
        guard let path = ProcessInfo.processInfo.environment["LOOPL_GGUF_DIR"], GGUFModel.availability().available else {
            throw XCTSkip("Provide LOOPL_GGUF_DIR and the llama runtime for on-device inference.")
        }
        let spec = ModelSpec(id: "qwen3-0.6b-q4_k_m", name: "Qwen3", repo: "unsloth/Qwen3-0.6B-GGUF", runtime: .gguf,
                             family: .hermes, paramsB: 0.6, sizeBytes: 396705472, ctxNominal: 40960, ctxUsable8GB: 4096,
                             minRAMGB: 3, file: "Qwen3-0.6B-Q4_K_M.gguf", temperature: 0,
                             chatTemplateKwargs: ["enable_thinking": .bool(false)])
        let model = GGUFModel()
        try await model.load(spec, from: URL(fileURLWithPath: path)) { _ in }
        let net = try Network()
        defer { net.close() }
        try await net.connect(model, spec: spec)
        try await net.pair()
        try net.send("Name three colors in one short sentence. /no_think", id: 123)
        try await net.wait(105) { net.program.delivered > 0 || net.replies.last?.type == "error" }
        XCTAssertEqual(net.program.delivered, 1)
        XCTAssertEqual(net.replies.last?.type, "answer")
        let final = try XCTUnwrap(net.replies.last?.text)
        XCTAssertFalse(final.isEmpty)
        XCTAssertFalse(final.contains("<think>"))
        XCTAssertGreaterThan(net.frames.count, 0)
        print("Local GGUF across two relays. \(net.frames.count) live text packets and \(final.utf8.count) confirmed bytes. \(final.prefix(96))")
        await model.unload()
    }
}

extension NearbyProgramTests {
    func testWalkthroughUsesRealGuestAndForgetsResult() async throws {
        let net = try Network(), model = TestModel()
        defer { net.close() }
        let spec = ModelSpec(id: "demo", name: "Local", repo: "test/model", runtime: .gguf, family: .hermes,
                             paramsB: 1, sizeBytes: 1, ctxNominal: 4096, ctxUsable8GB: 4096, minRAMGB: 3)
        let host = net.program
        host.startDemo(model: model, spec: spec, gate: net.gate)
        try await net.wait { host.phase == .inviting && host.demoReady }
        XCTAssertEqual(host.verificationCode, "btm:" + net.hostID.hex)
        host.demoStep()
        try await net.wait { if case .confirming = host.phase { return true }; return false }
        guard case .confirming(let guest) = host.phase else { return XCTFail() }
        XCTAssertNil(host.verificationCode)
        XCTAssertFalse(host.matchesGuestCode("btm:" + guest.address.replacingOccurrences(of: " ", with: ""), for: guest))
        host.allow(guest)
        try await net.wait { host.demoReady }
        host.demoStep()
        try await net.wait { host.delivered == 1 && host.demoReady }
        XCTAssertEqual(host.demoAnswer, "**Hello from loopl** 🌍")
        let calls = await model.calls
        XCTAssertEqual(calls.first?.messages.first?.text, NearbyProgram.sample)
        XCTAssertEqual(calls.first?.temperature, 0)
        XCTAssertEqual(calls.first?.guest, .deterministic)
        let settings = await model.params
        XCTAssertEqual(settings, GenerationParams())
        XCTAssertNil(GenerationParams.guest)
        host.stop()
        XCTAssertFalse(host.isDemo)
        XCTAssertNil(host.verificationCode)
        XCTAssertEqual(host.demoAnswer, "")
    }
}

extension NearbyProgramTests {
    private func photo() throws -> String {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 288, height: 288, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 288, height: 288))
        ctx.setFillColor(red: 0.95, green: 0.05, blue: 0.04, alpha: 1)
        ctx.fillEllipse(in: CGRect(x: 24, y: 24, width: 240, height: 240))
        let data = NSMutableData()
        let writer = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, try XCTUnwrap(ctx.makeImage()), [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(writer))
        XCTAssertLessThan(data.length, ProgramPacket.photoLimit)
        return (data as Data).base64EncodedString()
    }

    func testPhotoIsAcceptedOnlyForVisionModels() async throws {
        let net = try Network(), model = TestModel(vision: true)
        defer { net.close() }
        try await net.connect(model)
        try await net.pair()
        XCTAssertTrue(net.announcements[0].contains("jpeg-v1"))
        try net.send("look", id: 1, jpeg: "ZmFrZQ==")
        try await net.wait { net.replies.last?.text == "photo" }
        try net.send("look", id: 2, jpeg: try photo())
        try await net.wait { net.program.delivered == 1 }
        let calls = await model.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.messages.first?.images.first?.width, 288)
        XCTAssertEqual(calls.first?.messages.first?.images.first?.mime, "image/jpeg")
    }

    func testRealVisionOverTwoRelays() async throws {
        guard let path = ProcessInfo.processInfo.environment["LOOPL_VL_DIR"], MLXModel.availability().available else {
            throw XCTSkip("Set TEST_RUNNER_LOOPL_VL_DIR for xcodebuild with a local MLX vision checkpoint.")
        }
        let model = MLXModel()
        let spec = ModelSpec(id: "mesh-vision", name: "Local vision model", repo: "local/checkpoint", runtime: .mlx,
                             family: .hermes, paramsB: 0.8, sizeBytes: 650_000_000, ctxNominal: 32768, ctxUsable8GB: 8192,
                             minRAMGB: 3, chatTemplateKwargs: ["enable_thinking": .bool(false)], vision: true)
        try await model.load(spec, from: URL(fileURLWithPath: path)) { _ in }
        #if canImport(MLXLLM) && canImport(MLXLMCommon) && !targetEnvironment(simulator)
        await model.setTrace { _ in XCTFail("Guest generation reached the personal trace observer.") }
        #endif
        let net = try Network()
        defer { net.close() }
        try await net.connect(model, spec: spec)
        try await net.pair()
        try net.send("What shape and color are in this picture? Answer in one short sentence.", id: 234, jpeg: try photo())
        try await net.wait(105) { net.program.delivered > 0 || net.replies.last?.type == "error" }
        let answer = try XCTUnwrap(net.replies.last?.text)
        print("Local MLX vision across two relays. \(net.frames.count) live text packets. \(answer.prefix(140))")
        XCTAssertEqual(net.program.delivered, 1)
        XCTAssertTrue(answer.lowercased().contains("red"))
        XCTAssertTrue(answer.lowercased().contains("circle") || answer.lowercased().contains("round"))
        XCTAssertGreaterThan(net.frames.count, 0)
        XCTAssertFalse(answer.contains("<think>"))
        await model.unload()
    }
}
