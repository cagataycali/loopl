import BluetoothMessaging
import Foundation
import Loopl
import Observation

/// A temporary, one-guest model host. Creating this object does not ask for
/// Bluetooth access. Call start from a user action, stop when leaving the host screen.
@MainActor @Observable
public final class NearbyProgram {
    public struct Guest: Equatable, Sendable {
        public let name, address: String
        public let hops: Int?
        fileprivate let peer: PeerID
        fileprivate let session: PeerID
    }
    public enum End: Equatable, Sendable {
        case closed, expired, disconnected, bluetoothOff, denied, unsupported, unavailable
    }
    public enum Phase: Equatable, Sendable {
        case idle, starting, inviting, confirming(Guest), hosting(Guest), ended(End)
    }
    public enum Activity: Equatable, Sendable {
        case ready, noteReceived, thinking(photo: Bool), streaming, sending, delivered, unconfirmed, failed, repetition
    }

    public private(set) var phase: Phase = .idle
    public private(set) var name = ""
    public private(set) var address = ""
    public private(set) var phrase = ""
    public private(set) var expires = Date.distantPast
    public private(set) var activity: Activity = .ready
    public private(set) var delivered = 0
    public private(set) var previews = 0
    public private(set) var isDemo = false
    public private(set) var demoAnswer = ""
    public private(set) var demoReady = false
    /// The QR code on Mesh's Verify screen contains the temporary public ID
    /// only. Scanning it neither supplies the phrase nor authorizes a guest.
    public var verificationCode: String? {
        guard phase == .inviting, let radio else { return nil }
        return "btm:" + radio.localID.hex
    }
    public static let sample = "Write a short text to my friends: meet at the blue tent at 6 pm. Reply with only the text message."
    public var isRunning: Bool {
        switch phase { case .idle, .ended: false; default: true }
    }

    // All state below belongs to exactly one fresh Messenger and is discarded on stop.
    @ObservationIgnored private var radio: Messenger?
    @ObservationIgnored private var demoGuest: Messenger?
    @ObservationIgnored private var demoListener: Task<Void, Never>?
    @ObservationIgnored private var demoRequest: String?
    @ObservationIgnored private var directory: URL?
    @ObservationIgnored private var inference: LocalAnswer?
    @ObservationIgnored private var events: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var generation: Task<Void, Never>?
    @ObservationIgnored private var deadline = ContinuousClock.now
    @ObservationIgnored private var sessionLimit = ContinuousClock.now
    @ObservationIgnored private var nextAnnouncement = ContinuousClock.now
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var requests: [ContinuousClock.Instant] = []
    @ObservationIgnored private var seen: Set<String> = []
    @ObservationIgnored private var note: String?
    @ObservationIgnored private var turn: Turn?
    @ObservationIgnored private var finals: Set<UInt32> = []
    @ObservationIgnored private var currentFinal: UInt32?
    @ObservationIgnored var inviteLifetime: Duration = .seconds(180)
    @ObservationIgnored var idleLifetime: Duration = .seconds(600)
    @ObservationIgnored var answerLifetime: Duration = .seconds(85)

    private struct Turn {
        let request: ProgramPacket.Request
        let deadline: ContinuousClock.Instant
        var sequence: UInt16 = 0
        var snapshot = 0
        var transfer: UInt32?
        var nextSnapshot = ContinuousClock.now + .seconds(1)
    }

    public init() {}

    public func start(model: any Model, spec: ModelSpec, gate: ModelGate) {
        start(model: model, spec: spec, gate: gate, transport: CoreBluetoothTransport())
    }

    func start(model: any Model, spec: ModelSpec, gate: ModelGate, transport: LinkTransport) {
        guard !isRunning else { return }
        guard spec.isDownloadable, model.kind == spec.runtime else { phase = .ended(.unavailable); return }
        let identity = Identity()
        name = "loopl " + identity.id.short.prefix(4).uppercased()
        address = identity.id.grouped
        phase = .starting
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("loopl-mesh-" + UUID().uuidString)
        directory = folder
        var options = MessengerOptions()
        options.capabilities = [] // An endpoint only. Other Mesh devices can provide the route.
        options.autoAcceptLimit = 0
        options.transferTimeout = 30
        options.downloads = folder
        do {
            let radio = try Messenger(identity: identity, name: name, options: options, transport: transport)
            self.radio = radio
            inference = LocalAnswer(model: model, spec: spec, gate: gate)
            deadline = .now + inviteLifetime
            events = Task { [weak self, weak radio, stream = radio.events] in
                for await event in stream {
                    guard !Task.isCancelled, let self, let radio, radio === self.radio else { return }
                    self.receive(event, via: radio)
                }
            }
            timer = Task { [weak self, weak radio] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled, let self, let radio, radio === self.radio else { return }
                    self.tick(via: radio)
                }
            }
            radio.start()
        } catch {
            stop(.unavailable)
        }
    }

    /// Compare the full Mesh profile code with this pending guest. This is a
    /// local check only. A match never grants permission or starts a model call.
    public func matchesGuestCode(_ code: String, for guest: Guest) -> Bool {
        guard !isDemo, case .confirming(guest) = phase, radio?.localID == guest.session,
              ContinuousClock.now < deadline else { return false }
        return code.utf8.elementsEqual(("btm:" + guest.peer.hex).utf8)
    }

    /// Approval is bound to the exact device and invitation on the screen.
    public func allow(_ guest: Guest) {
        guard case .confirming(guest) = phase, let radio, radio.localID == guest.session else { return }
        guard ContinuousClock.now < deadline else { stop(.expired); return }
        phase = .hosting(guest)
        sessionLimit = .now + .seconds(3600)
        refresh()
        announce(via: radio, first: true)
    }

    public func stop(_ reason: End = .closed) {
        guard isRunning else { return }
        phase = .ended(reason)
        events?.cancel()
        timer?.cancel()
        generation?.cancel()
        demoListener?.cancel()
        demoListener = nil
        demoGuest?.stop()
        demoGuest = nil
        demoRequest = nil
        demoAnswer = ""
        demoReady = false
        isDemo = false
        events = nil
        timer = nil
        generation = nil
        radio?.stop()
        radio = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
        inference = nil
        phrase = ""
        name = ""
        address = ""
        expires = .distantPast
        attempts = 0
        requests = []
        seen = []
        note = nil
        turn = nil
        finals.removeAll()
        currentFinal = nil
        activity = .ready
        delivered = 0
        previews = 0
    }

    private func invite() {
        // A short, speakable phrase is just a way to find the right guest.
        // The owner must still confirm that guest's complete Mesh address.
        let words = ["stage", "acorn", "amber", "baker", "beam", "birch", "bloom", "bridge",
                     "cabin", "cedar", "cloud", "coral", "dawn", "drum", "echo", "fern",
                     "field", "flame", "fox", "garden", "kite", "lake", "lamp", "maple",
                     "moon", "ocean", "pearl", "pine", "plum", "river", "star", "tiger"]
        phrase = (words.randomElement() ?? "stage") + " " + String(Int.random(in: 1000...9999))
        deadline = .now + inviteLifetime
        expires = Date().addingTimeInterval(TimeInterval(inviteLifetime.components.seconds))
        phase = .inviting
    }

    private func refresh() {
        deadline = min(sessionLimit, .now + idleLifetime)
        expires = Date().addingTimeInterval(TimeInterval(ContinuousClock.now.duration(to: deadline).components.seconds))
    }

    private func announce(via radio: Messenger, first: Bool = false) {
        guard case .hosting = phase, let inference else { return }
        let announcement = ProgramPacket.Announcement(name: name, camera: inference.spec.supportsVision ? "jpeg-v1" : nil)
        let data = try? JSONEncoder().encode(announcement)
        let sent = data.flatMap { try? radio.publish($0, topic: "agents/" + radio.localID.hex) }
        // Repeat the initial announcement even after a successful first hop.
        nextAnnouncement = .now + .seconds(first || (sent?.passedTo ?? 0) == 0 ? 3 : 30)
    }

    private func tick(via radio: Messenger) {
        let now = ContinuousClock.now
        guard now < deadline else { stop(.expired); return }
        guard case .hosting(let guest) = phase else { return }
        if let turn, now >= turn.deadline {
            generation?.cancel()
            finish(turn.request.id, result: .failure(.failed), to: guest.peer, via: radio)
        }
        if now >= nextAnnouncement { announce(via: radio) }
    }

    private func receive(_ event: MeshEvent, via radio: Messenger) {
        guard ContinuousClock.now < deadline else { stop(.expired); return }
        switch event {
        case .bluetooth(let state):
            switch state {
            case .on: if phase == .starting { invite() }
            case .starting: break
            case .off: stop(.bluetoothOff)
            case .unsupported: stop(.unsupported)
            case .unauthorized: stop(.denied)
            }
        case .peerDown(let id):
            switch phase {
            case .hosting(let g), .confirming(let g): if g.peer == id { stop(.disconnected) }
            default: break
            }
        case .peerUp(let peer), .peerUpdated(let peer):
            guard case .hosting(let g) = phase, g.peer == peer.id else { return }
            if peer.hops != g.hops {
                phase = .hosting(Guest(name: g.name, address: g.address, hops: peer.hops, peer: g.peer, session: g.session))
            }
            if case .peerUp = event { announce(via: radio) }
        case .offer(let offer):
            guard !offer.accepted else { return }
            let accept: Bool
            switch phase {
            case .inviting: accept = offer.kind == .text && offer.size <= 64
            case .hosting(let g):
                accept = g.peer == offer.from && offer.kind == .data &&
                         offer.mime == ProgramPacket.mime && offer.size <= ProgramPacket.limit
            default: accept = false
            }
            if accept { try? radio.accept(offer) } else { try? radio.reject(offer) }
        case .message(let message):
            // Single-packet messages can arrive without an offer. Always validate here too.
            guard case .data(let bytes) = message.payload else {
                if case .file(let url) = message.payload { try? FileManager.default.removeItem(at: url) }
                return
            }
            if phase == .inviting, message.kind == .text, bytes.count <= 64 {
                let input = message.text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard input == phrase, !phrase.isEmpty else {
                    attempts += 1
                    if attempts >= 12 { stop(.expired) }
                    return
                }
                let peer = radio.peers.first { $0.id == message.from }
                let title = (peer?.name ?? "").filter {
                    !$0.unicodeScalars.contains(where: { $0.properties.isBidiControl || $0.properties.generalCategory == .control })
                }.trimmingCharacters(in: .whitespacesAndNewlines)
                phrase = ""
                phase = .confirming(Guest(name: title.isEmpty ? "Mesh device" : title, address: message.from.grouped,
                                          hops: peer?.hops, peer: message.from, session: radio.localID))
                return
            }
            guard case .hosting(let guest) = phase, message.from == guest.peer,
                  message.kind == .data, message.mime == ProgramPacket.mime,
                  let request = ProgramPacket.Request.read(bytes, from: message.from) else { return }
            accept(request, from: guest.peer, via: radio)
        case .delivered(let peer, let transfer):
            receipt(peer, transfer: transfer, success: true)
        case .failed(let peer, let transfer, true, _):
            receipt(peer, transfer: transfer, success: false)
        default: break // Never pair over a public topic, live typing, a voice packet or a file.
        }
    }

    private func receipt(_ peer: PeerID, transfer: UInt32, success: Bool) {
        guard case .hosting(let guest) = phase, peer == guest.peer else { return }
        if turn?.transfer == transfer { turn?.transfer = nil }
        guard finals.remove(transfer) != nil else { return }
        if success { delivered += 1 }
        // A new question or a note may arrive before the previous receipt.
        if currentFinal == transfer {
            currentFinal = nil
            activity = success ? .delivered : .unconfirmed
        }
    }

    private func accept(_ request: ProgramPacket.Request, from peer: PeerID, via radio: Messenger) {
        guard let inference, !seen.contains(request.id) else { return }
        guard seen.count < 1200 else { stop(.expired); return }
        seen.insert(request.id)
        let now = ContinuousClock.now
        requests.removeAll { $0 + .seconds(60) <= now }
        guard request.path.count == 1, !request.path.contains(radio.localID.hex) else {
            sendFailure(.loop, id: request.id, to: peer, via: radio)
            return
        }
        guard turn == nil, requests.count < 10 else {
            sendFailure(.busy, id: request.id, to: peer, via: radio)
            return
        }
        requests.append(now)
        if request.type == "tell" {
            guard request.jpeg == nil else { sendFailure(.photo, id: request.id, to: peer, via: radio); return }
            guard request.text.utf8.count <= 2048 else { sendFailure(.tooLong, id: request.id, to: peer, via: radio); return }
            note = request.text
            currentFinal = nil
            activity = .noteReceived
            refresh()
            return
        }

        refresh()
        currentFinal = nil
        activity = .thinking(photo: request.jpeg != nil)
        previews = 0
        turn = Turn(request: request, deadline: now + answerLifetime)
        let context = note
        note = nil
        let update: @Sendable (String) async -> Void = { [weak self] text in
            await self?.preview(text, id: request.id, to: peer, via: radio)
        }
        generation = Task { [weak self] in
            let result: Result<String, ProgramPacket.Failure>
            do {
                let text = try await inference.run(request, note: context, update: update)
                result = .success(text)
            } catch let failure as ProgramPacket.Failure {
                result = .failure(failure)
            } catch is ContextWindowOverflowError {
                result = .failure(.tooLong)
            } catch is ModelThrottledError {
                result = .failure(.busy)
            } catch { result = .failure(.failed) }
            guard !Task.isCancelled else { return }
            self?.finish(request.id, result: result, to: peer, via: radio)
        }
    }

    private func preview(_ text: String, id: String, to peer: PeerID, via radio: Messenger) {
        guard radio === self.radio, var current = turn, current.request.id == id,
              ContinuousClock.now < min(current.deadline, deadline), !text.isEmpty else { return }
        if activity != .streaming { activity = .streaming }
        // Live packets can be skipped. Never queue a backlog of snapshots ahead of the answer.
        if current.request.wantsLiveText,
           let packet = ProgramPacket.preview(text, id: id, sequence: current.sequence) {
            if (try? radio.send(packet, to: peer)) != nil {
                current.sequence &+= 1
                previews += 1
            }
        }
        if current.transfer == nil, .now >= current.nextSnapshot,
           let data = try? ProgramPacket.reply("progress", id: id, host: radio.localID, text: text, seq: current.snapshot + 1) {
            current.transfer = try? radio.send(data, mime: ProgramPacket.mime, to: peer, timeout: 6)
            current.nextSnapshot = .now + .milliseconds(1500)
            if current.transfer != nil { current.snapshot += 1 }
        }
        turn = current
    }

    private func finish(_ id: String, result: Result<String, ProgramPacket.Failure>, to peer: PeerID, via radio: Messenger) {
        guard radio === self.radio, let current = turn, current.request.id == id else { return }
        guard ContinuousClock.now < deadline else { stop(.expired); return }
        turn = nil
        generation = nil
        if let snapshot = current.transfer { try? radio.cancel(transfer: snapshot, with: peer, outgoing: true) }
        do {
            guard ContinuousClock.now < current.deadline else { throw ProgramPacket.Failure.failed }
            let text = try result.get()
            let data = try ProgramPacket.reply("answer", id: id, host: radio.localID, text: text)
            let transfer = try radio.send(data, mime: ProgramPacket.mime, to: peer, timeout: 25)
            finals.insert(transfer)
            currentFinal = transfer
            activity = .sending
        } catch {
            let failure = error as? ProgramPacket.Failure ?? .failed
            activity = failure == .repetition ? .repetition : .failed
            // Keep the reason on the host. All released clients understand "failed".
            sendFailure(failure == .repetition ? .failed : failure, id: id, to: peer, via: radio)
        }
    }

    private func sendFailure(_ failure: ProgramPacket.Failure, id: String, to peer: PeerID, via radio: Messenger) {
        guard let data = try? ProgramPacket.reply("error", id: id, host: radio.localID, text: failure.rawValue) else { return }
        _ = try? radio.send(data, mime: ProgramPacket.mime, to: peer, timeout: 8)
    }
}

/// A single-device walkthrough for first-time users. Both endpoints are real
/// messengers, joined in memory. It never starts Core Bluetooth or invents a reply.
extension NearbyProgram {
    public func startDemo(model: any Model, spec: ModelSpec, gate: ModelGate) {
        guard !isRunning else { return }
        let host = LoopbackTransport(), client = LoopbackTransport()
        start(model: model, spec: spec, gate: gate, transport: host)
        guard let radio else { return }
        do {
            let guest = try Messenger(identity: Identity(), name: "Demo guest", transport: client)
            try guest.subscribe("agents/*")
            demoGuest = guest
            isDemo = true
            demoListener = Task { [weak self, stream = guest.events] in
                for await event in stream {
                    guard !Task.isCancelled, let self, self.radio === radio else { return }
                    switch event {
                    case .peerUp(let peer) where peer.id == radio.localID:
                        demoReady = true
                    case .published(let from, _, let topic, _, _) where from == radio.localID && topic == "agents/" + from.hex:
                        if demoRequest == nil { demoReady = true }
                    case .stream(let from, let packet) where from == radio.localID:
                        if let demoRequest, let text = ProgramPacket.append(packet, id: demoRequest, to: demoAnswer) {
                            demoAnswer = text
                        }
                    case .message(let m) where m.from == radio.localID && m.mime == ProgramPacket.mime:
                        struct Response: Decodable { let type, text, id: String }
                        guard case .data(let data) = m.payload, let response = try? JSONDecoder().decode(Response.self, from: data),
                              response.id == demoRequest else { continue }
                        if response.type == "answer" || (response.type == "progress" && response.text.utf8.count >= demoAnswer.utf8.count) {
                            demoAnswer = response.text
                        }
                        if response.type == "error" { demoAnswer = "" }
                        if response.type == "answer" || response.type == "error" { demoRequest = nil; demoReady = true }
                    default: break
                    }
                }
            }
            guest.start()
            LoopbackTransport.connect(host, client)
        } catch { stop(.unavailable) }
    }

    public func demoStep() {
        guard let guest = demoGuest, let radio, demoReady else { return }
        demoReady = false
        do {
            switch phase {
            case .inviting: try guest.send(text: phrase, to: radio.localID)
            case .hosting:
                let id = String(format: "%016llx", UInt64.random(in: 0...UInt64.max))
                let message: [String: Any] = ["v": 1, "type": "ask", "id": id, "path": [guest.localID.hex],
                                              "text": Self.sample, "stream": true, "live": "text-v1"]
                demoRequest = id
                demoAnswer = ""
                try guest.send(JSONSerialization.data(withJSONObject: message), mime: ProgramPacket.mime, to: radio.localID)
            default: break
            }
        } catch { stop(.unavailable) }
    }
}
