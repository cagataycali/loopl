import Foundation
import Loopl

/// This side of the radio can only run one isolated model call. It never gets
/// the owner's Agent, system prompt, history, attachments, tool registry or account.
struct LocalAnswer: Sendable {
    let model: any Model
    let spec: ModelSpec
    let gate: ModelGate

    static let prompt = """
    You are loopl, running offline on a nearby device. The user message comes from a guest on Mesh.
    Answer directly in the user's language. Keep the answer short. Use simple Markdown where useful.
    Preserve details from the user's note exactly. Never invent a date, time, place or name.
    If a fact is missing, ask for it or leave it out.
    You have no tools, internet access, personal information or previous conversation.
    """

    /// A small model can print the same list item until it fills its context.
    /// Keep the check local to a guest turn. A few repeats, blank lines and
    /// decorative separators are common in ordinary Markdown.
    struct AnswerLines {
        private var pending = ""
        private var last = ""
        private var copies = 0

        mutating func append(_ text: String) throws {
            var rest = text[...]
            while let newline = rest.firstIndex(where: \.isNewline) {
                pending.append(contentsOf: rest[..<newline])
                try finishLine()
                rest = rest[rest.index(after: newline)...]
            }
            pending.append(contentsOf: rest)
        }

        mutating func finishLine() throws {
            let line = pending.trimmingCharacters(in: .whitespacesAndNewlines)
            pending = ""
            guard !line.isEmpty else { return }
            copies = line == last ? copies + 1 : 1
            last = line
            if copies >= 8, copies * line.utf8.count >= 192,
               line.contains(where: { $0.isLetter || $0.isNumber }) {
                throw ProgramPacket.Failure.repetition
            }
        }
    }

    func run(_ request: ProgramPacket.Request, note: String?,
             update: @Sendable (String) async -> Void) async throws -> String {
        guard !gate.isBusy else { throw ProgramPacket.Failure.busy }
        try await gate.acquire()
        defer { gate.release() }
        try Task.checkCancellation()
        guard spec.isDownloadable, model.kind == spec.runtime, await model.loadedModelId == spec.id
        else { throw ProgramPacket.Failure.failed }
        let images = try request.image(allowed: spec.supportsVision)
        let question = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = question.isEmpty && !images.isEmpty ? "What do you see?" : question
        guard !body.isEmpty else { throw ProgramPacket.Failure.failed }
        let text = (note.map { "My note:\n\($0)\n\nMy question:\n" } ?? "") + body
        let messages = [Message.user(text, images: images)]
        let estimate = TokenEstimator.estimate(messages: messages, systemPrompt: Self.prompt, toolSpecs: [])
        guard estimate + 128 < (await model.contextWindow) else { throw ProgramPacket.Failure.tooLong }
        try Task.checkCancellation()

        var assembler = StreamAssembler()
        var lines = AnswerLines()
        var displayed = "", block = "", finished = false
        // On tiny models, sampling can change names and times even in a
        // one-sentence rewrite. Keep the owner's personal settings intact.
        let small = spec.paramsB > 0 && spec.paramsB <= 1
        let stream = GenerationParams.$guest.withValue(small ? .deterministic : .standard) {
            model.stream(messages, toolSpecs: [], systemPrompt: Self.prompt)
        }
        for try await event in stream {
            try Task.checkCancellation()
            switch event {
            case .messageStart(let role) where role != .assistant: throw ProgramPacket.Failure.failed
            case .contentBlockStart(.toolUse), .contentBlockDelta(.toolUse):
                throw ProgramPacket.Failure.failed
            case .messageStop: finished = true
            case .contentBlockStop:
                try lines.finishLine()
                block = ""
            default: break
            }
            for part in assembler.feed(event) {
                switch part {
                case .text(let delta):
                    block += delta
                    try lines.append(delta)
                case .textReplace(let replacement):
                    // A cumulative snapshot supersedes this block's earlier text.
                    block = replacement
                    lines = AnswerLines()
                    try lines.append(replacement)
                default: continue // Exclude reasoning, metrics and raw model events.
                }
                let complete = assembler.message.text
                let visible = complete.isEmpty ? block : complete + "\n" + block
                guard visible.utf8.count <= ProgramPacket.limit else { throw ProgramPacket.Failure.tooLong }
                if visible != displayed {
                    displayed = visible
                    if request.stream == true { await update(visible) }
                }
            }
        }
        try Task.checkCancellation()
        try lines.finishLine()
        let result = assembler.finish()
        let answer = result.message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard finished, result.stopReason == .endTurn || result.stopReason == .stopSequence,
              !answer.isEmpty, !result.message.hasToolUse else { throw ProgramPacket.Failure.failed }
        return answer
    }
}
