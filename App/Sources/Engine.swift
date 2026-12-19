import Foundation
import Observation
import SwiftUI
import Loopl
import LooplRuntimes
import LooplUI
import LooplAppleTools
#if LOOPL_MESH
import LooplMesh
#endif

/// App-wide settings, persisted in UserDefaults. Generation limits are not
/// settings any more: the loop runs until the model stops, the context is the
/// model's recommended window, max new tokens is bounded only by that window.
@MainActor @Observable
public final class AppSettings {
    public var offline: Bool { didSet { NetworkPolicy.setOffline(offline) } }
    public var systemPrompt: String {
        didSet {
            UserDefaults.standard.set(systemPrompt, forKey: "loopl.system")
            // A keystroke in Settings (or Reset to default) is the user's; the agent's writes come through `applyAgentChange`.
            if !applyingAgentChange { systemPromptOrigin = systemPrompt == Self.defaultSystemPrompt ? .default : .user }
        }
    }
    /// Where the current prompt came from — Settings shows "changed by the agent · 00:41" with Revert.
    public var systemPromptOrigin: SystemPromptOrigin { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(systemPromptOrigin), forKey: Self.originKey) } }
    /// The prompts an agent change replaced, newest last — at most `historyLimit`, so Revert is always safe.
    public private(set) var systemPromptHistory: [SystemPromptRevision] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(systemPromptHistory), forKey: Self.historyKey) } }
    private var applyingAgentChange = false
    nonisolated public static let originKey = "loopl.systemOrigin", historyKey = "loopl.systemHistory", historyLimit = 5

    public enum SystemPromptOrigin: Codable, Hashable, Sendable {
        case `default`, user, agent(Date)
        /// For the `get` result and the Settings caption.
        public var label: String {
            switch self {
            case .default: "the app default"
            case .user: "edited by you"
            case .agent(let at): "changed by the agent · " + at.formatted(date: Calendar.current.isDateInToday(at) ? .omitted : .abbreviated, time: .shortened)
            }
        }
    }
    public struct SystemPromptRevision: Codable, Hashable, Sendable {
        public var text: String
        public var origin: SystemPromptOrigin
        public var replacedAt: Date
    }

    /// `system_prompt` wrote: remember what it replaced (5 deep), install the new text, mark the origin.
    public func applyAgentChange(_ change: SystemPromptChange) {
        systemPromptHistory.append(.init(text: systemPrompt, origin: systemPromptOrigin, replacedAt: change.at))
        if systemPromptHistory.count > Self.historyLimit { systemPromptHistory.removeFirst(systemPromptHistory.count - Self.historyLimit) }
        applyingAgentChange = true
        systemPrompt = change.after
        applyingAgentChange = false
        systemPromptOrigin = .agent(change.at)
    }
    /// Settings › System prompt › Revert: the prompt before the agent's last change, with its own origin.
    public func revertSystemPrompt() {
        guard let previous = systemPromptHistory.popLast() else { return }
        applyingAgentChange = true
        systemPrompt = previous.text
        applyingAgentChange = false
        systemPromptOrigin = previous.origin
    }
    public var canRevertSystemPrompt: Bool { !systemPromptHistory.isEmpty }
    public var enabledTools: Set<String> { didSet { UserDefaults.standard.set(Array(enabledTools), forKey: "loopl.tools") } }
    /// Settings › Show performance details — OFF by default; one quiet footer line when on.
    public var showPerformance: Bool { didSet { UserDefaults.standard.set(showPerformance, forKey: "loopl.perf") } }
    /// Settings › Show GGUF builds — OFF by default: the Models tab leads with the MLX models; llama.cpp builds (text only) appear when on.
    /// Downloaded GGUF models always stay listed under "On this device".
    public var showGGUF: Bool { didSet { UserDefaults.standard.set(showGGUF, forKey: "loopl.gguf") } }
    /// Catalog id of the model to load at launch (the last one the user picked).
    public var lastModelId: String? { didSet { UserDefaults.standard.set(lastModelId, forKey: "loopl.lastModel") } }

    /// Settings › Haptics — ON by default; off silences loopl's own feedback (send, tool start/finish, model loaded…).
    public var haptics: Bool { didSet { UserDefaults.standard.set(haptics, forKey: "loopl.haptics"); LooplDesign.hapticsEnabled = haptics } }
    /// Settings › Appearance — follows the system unless the user picks light or dark.
    public var appearance: Appearance { didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "loopl.appearance") } }
    public enum Appearance: String, CaseIterable, Sendable {
        case system, light, dark
        public var colorScheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
        public var label: String { switch self { case .system: "System"; case .light: "Light"; case .dark: "Dark" } }
    }

    /// The default system prompt — yours to edit in Settings; nothing is added in front of it for any model (PR #89).
    /// The memory sentence is MEASURED (MemoryProbeTests, 2026-10-06): without it Qwen3.5-0.8B never calls remember/recall
    /// (0/16 greedy) and loopl-0.8b answers "what is my name?" about itself; with it both reach 8/8. Mirrored in
    /// loopl-train data/system/app-default.md (1.1.0 = directives: manage_tools mount before "I can't", manage_messages stats/compact,
    /// use_agent; measured in ManageToolsMeasurement / ManageMessagesMeasurement, 2026-10-06) — bump its version when this text changes.
    nonisolated public static let defaultSystemPrompt = "You are loopl, a helpful assistant running fully on this device. Use tools when they help; answer concisely. Your only memory between conversations is the remember and recall tools: when the user asks you to remember something, call remember; before answering anything about the user, call recall. If a task needs a tool that is not in your tool list, call manage_tools with action mount and its name before saying you can't — it works on your very next step. When this conversation gets long or you are asked how big it is, call manage_messages (stats to measure, compact to shrink your own context; the user's chat is unchanged). For a side task or a long one, call use_agent with a short system prompt, the task and only the tools it needs; a background agent wakes you when it finishes."
    /// Earlier defaults (build ≤ 9; builds 10–14 = 1.0.1) — an unedited stored prompt equal to one of them is upgraded to the current default on launch.
    public static let legacyDefaultSystemPrompts: Set<String> = ["You are loopl, a helpful assistant running fully on this device. Use tools when they help; answer concisely.",
        "You are loopl, a helpful assistant running fully on this device. Use tools when they help; answer concisely. Your only memory between conversations is the remember and recall tools: when the user asks you to remember something, call remember; before answering anything about the user, call recall."]
    public static let allToolNames = ["current_time", "calculator", "device_info", "remember", "recall", "http", "manage_messages", "use_agent", "system_prompt", "render_ui", AskUserTool.toolName]
    /// Portable tools added after build 12 — switched ON for installs whose saved set predates them (once; a user
    /// who turns one off afterwards stays off because the name is then recorded in `loopl.toolsSeen`).
    public static let laterCoreTools = ["manage_messages", "use_agent", "system_prompt", "render_ui", AskUserTool.toolName]

    public init() {
        let d = UserDefaults.standard
        offline = d.bool(forKey: NetworkPolicy.offlineKey)
        let stored = d.string(forKey: "loopl.system")
        let prompt = stored.map { Self.legacyDefaultSystemPrompts.contains($0) ? Self.defaultSystemPrompt : $0 } ?? Self.defaultSystemPrompt
        systemPromptHistory = d.data(forKey: Self.historyKey).flatMap { try? JSONDecoder().decode([SystemPromptRevision].self, from: $0) } ?? []
        systemPromptOrigin = d.data(forKey: Self.originKey).flatMap { try? JSONDecoder().decode(SystemPromptOrigin.self, from: $0) }
            ?? (prompt == Self.defaultSystemPrompt ? .default : .user)
        systemPrompt = prompt
        var saved = Set((d.array(forKey: "loopl.tools") as? [String]) ?? Self.allToolNames)
        if saved.remove("http_get") != nil { saved.insert("http") }     // 0.1 → http (http_get is a deprecated SDK alias)
        var seen = Set((d.array(forKey: "loopl.toolsSeen") as? [String]) ?? [])
        for name in Self.laterCoreTools where !seen.contains(name) { saved.insert(name); seen.insert(name) }
        d.set(Array(seen), forKey: "loopl.toolsSeen")
        enabledTools = saved
        showPerformance = d.bool(forKey: "loopl.perf")
        showGGUF = d.bool(forKey: "loopl.gguf") || CommandLine.arguments.contains("--design-gguf")
        lastModelId = d.string(forKey: "loopl.lastModel")
        haptics = d.object(forKey: "loopl.haptics") == nil ? true : d.bool(forKey: "loopl.haptics")
        appearance = Appearance(rawValue: d.string(forKey: "loopl.appearance") ?? "") ?? .system
        LooplDesign.hapticsEnabled = haptics
        // Retired keys from 0.1 (demo runtime, HF token, iteration cap) are simply ignored.
        for k in ["loopl.demo", "loopl.maxIter", "loopl.runtime", "loopl.maxTokens", "loopl.ctx", "loopl.temp"] { d.removeObject(forKey: k) }
    }
}

/// `system_prompt`'s store: the tool reads the prompt the way the agent gets it (UserDefaults, the same
/// key `AppSettings` writes — thread-safe, so the approval preview can be built off the main actor) and writes through
/// `AppSettings.applyAgentChange`, which keeps the 5-entry history behind Settings › Revert. The prompt is GLOBAL:
/// "its own system prompt" is the Settings field every model gets, so the change outlives this conversation.
final class AppSystemPromptStore: SystemPromptStore, @unchecked Sendable {
    private weak var settings: AppSettings?
    nonisolated init(_ settings: AppSettings) { self.settings = settings }
    nonisolated var defaultPrompt: String { AppSettings.defaultSystemPrompt }
    nonisolated func read() -> String { UserDefaults.standard.string(forKey: "loopl.system") ?? AppSettings.defaultSystemPrompt }
    nonisolated func origin() -> String {
        let origin = UserDefaults.standard.data(forKey: AppSettings.originKey).flatMap { try? JSONDecoder().decode(AppSettings.SystemPromptOrigin.self, from: $0) }
        switch origin ?? (read() == defaultPrompt ? .default : .user) {
        case .default: return "the app default"
        case .user: return "edited by the user"
        case .agent(let at): return "changed by you at " + at.formatted(date: .omitted, time: .shortened)
        }
    }
    func write(_ change: SystemPromptChange) async {
        await MainActor.run { [weak settings] in settings?.applyAgentChange(change) }
    }
}

/// Where the engine is between launch and "a model is ready" — rendered inline
/// at the top of the chat, never as a modal.
public enum Readiness: Hashable, Sendable {
    case idle
    case downloading(ModelSpec, done: Int64, total: Int64)
    case loading(ModelSpec, progress: Double)
    /// Re-fetching the model's small files (tokenizer/template/config) from the Hub after a tokenizer load error — weights stay.
    case repairing(ModelSpec)
    case ready(ModelSpec)
    case failed(ModelSpec?, String)

    public var spec: ModelSpec? {
        switch self {
        case .idle: nil
        case .downloading(let s, _, _), .loading(let s, _), .repairing(let s), .ready(let s): s
        case .failed(let s, _): s
        }
    }
    public var isBusy: Bool {
        switch self { case .downloading, .loading, .repairing: true; default: false }
    }
    public var isFailed: Bool { if case .failed = self { return true }; return false }
}

extension Engine {
    /// A download failure, with the model it was about. The downloader's sentence says what went wrong
    /// and what to do (`HubStatus`) but never what it was fetching — fine inside the Models row, which
    /// names the model one line above, and useless on the chat screen, where the banner stands alone.
    /// Never prefixes a message that already opens with the model's name.
    /// Pure text, so it is `nonisolated`: the tests and the design fixture call it off the main actor.
    nonisolated static func downloadFailed(_ spec: ModelSpec, _ message: String) -> String {
        let m = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty else { return "\(spec.displayName) didn't finish downloading." }
        if m.hasPrefix(spec.displayName) || m.hasPrefix(spec.name) { return m }
        let stop = m.hasSuffix(".") || m.hasSuffix("!") || m.hasSuffix(")") ? "" : "."
        return "\(spec.displayName) didn't finish downloading. \(m)\(stop)"
    }
}

/// The main-actor face of the SDK: owns the active `Model`, the `Agent`, the
/// readiness state and the `Transcript` the Chat tab renders.
@MainActor @Observable
public final class Engine {
    public let settings: AppSettings
    public let store: ModelStore
    /// Hugging Face sign-in state (Settings › Hugging Face, Models › Mine). The token itself stays in `HFAccount.shared`.
    public let hf = HFSession()
    public var transcript = Transcript()
    public var readiness: Readiness = .idle
    public var lastError: String?
    /// Every haptic the engine wants felt (send, tool start/finish, model loaded, download done,
    /// error) goes through this bus; `RootView` plays it with `.sensoryFeedback`, ≤ 1 per 250 ms.
    public let haptics = HapticBus()
    let archive = ConversationArchive()
    private(set) var currentId = UUID()
    /// When the current thread was last rewritten by Edit / Retry / Delete from here (persisted with it).
    private(set) var currentEditedAt: Date?
    /// #21: the model that wrote the answers of a REOPENED thread, as it was saved with it (`SavedConversation.modelName`).
    /// Set by `open`, cleared by `newConversation` / `clear` — nil for a thread started in this session.
    private(set) var openedUnder: String?
    /// True once this session has generated into that reopened thread, so the subtitle can say *earlier* answers.
    private(set) var continuedHere = false
    private var model: (any Model)?
    private var agent: Agent?
    /// the catalog of every tool this app knows (portable + on-device, with availability) and the set the model
    /// is offered IN THIS CONVERSATION. Starts from Settings › Tools; `manage_tools` (pinned) lets the model mount and
    /// unmount the rest mid-turn — the agent reads it when it builds each model request. One per Engine; the mounted set
    /// is reset per thread (`newConversation`, `open`) and saved with the thread.
    public let registry: ToolRegistry
    /// Tool names mounted for the current conversation, as the registry last reported them (Settings › Tools shows
    /// the difference to its defaults as "mounted for this conversation").
    public private(set) var mountedNow: [String] = []
    private var runTask: Task<Void, Never>?
    private var bootstrapTask: Task<Void, Never>?
    /// Sub-agents (`use_agent`): every child of this engine, their envelopes and the detached event stream (SDK SubAgentHub).
    public let hub: SubAgentHub
    /// One loaded model, many agents: the parent and every child take this gate for each model call (FIFO).
    private let gate = ModelGate()
    #if LOOPL_MESH
    let nearby = NearbyProgram()

    var canHost: Bool { loadedModel?.isDownloadable == true && model != nil && !isGenerating }

    func startNearby(demo: Bool) {
        guard canHost, let model, let spec = loadedModel else { return }
        if demo { nearby.startDemo(model: model, spec: spec, gate: gate) }
        else { nearby.start(model: model, spec: spec, gate: gate) }
    }
    #endif

    func stopNearby() {
        #if LOOPL_MESH
        nearby.stop()
        #endif
    }

    /// Background children that finished while the parent was busy or the user was typing — woken in order when idle.
    private(set) var pendingWakes: [SubAgentEnvelope] = []
    /// The composer has focus and text in it: a wake waits (wake.ts: never run an autonomous turn over a human mid-sentence).
    public var userIsTyping = false { didSet { if !userIsTyping { drainWakes() } } }
    private var detachedTask: Task<Void, Never>?

    public init(settings: AppSettings, store: ModelStore) {
        self.settings = settings
        self.store = store
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.hub = SubAgentHub(directory: base.appendingPathComponent("agents", isDirectory: true))
        // The portable catalog = `allTools` (incl. manage_messages and use_agent); `hub` is set above because useAgentTool reads it.
        let core: [any Tool] = [CurrentTimeTool(), CalculatorTool(), DeviceInfoTool(), RememberTool(), RecallTool(), HttpTool(), ManageMessagesTool(),
                                UseAgentTool(hub: hub, context: Engine.subAgentContext(for: WeakEngine.pending)), SystemPromptTool(store: AppSystemPromptStore(settings)), RenderUITool(), AskUserTool()]
        registry = ToolRegistry(catalog: core, mounted: Array(settings.enabledTools), selfManaging: true)
        mountedNow = core.map(\.name).filter { settings.enabledTools.contains($0) } + [ManageToolsTool.toolName]
        // A background child's events after the parent's turn ended: fold them into the card on screen.
        detachedTask = Task { [weak self] in
            guard let hub = self?.hub else { return }
            for await event in hub.detachedEvents() {
                guard let self else { return }
                if self.transcript.agentIndex(Self.childId(of: event)) != nil { self.transcript.apply(event); self.archiveCurrent() }
            }
        }
        let hub = self.hub
        Task { [weak self] in
            await hub.setOnFinished { env in Task { @MainActor in self?.childFinished(env) } }
        }
        WeakEngine.pendingRef?.engine = self; WeakEngine.pendingRef = nil
        let ref = WeakEngine(self)
        Task { [registry] in
            // On-device tools join the catalog with their availability (unavailable ones are listed, never offered).
            await ref.engine?.registerAppleTools()
            // Measured (ManageToolsMeasurement, 2026-10-06): loopl-0.8b reads "http exists but is not mounted…" and then TELLS
            // THE USER instead of mounting (0/9 on http/calculator/remember) — its direct call IS its decision, so honour it:
            // the call mounts the tool for this conversation, the result says so, Settings shows the tag. 2B: 9/12 either way.
            await registry.setMountOnCall(true)
            await registry.observe { names in Task { @MainActor in ref.engine?.mountedNow = names } }
            ref.engine?.mountedNow = await registry.mountedNames
        }
    }

    /// A weak, Sendable handle to the Engine for the registry observer (the Engine itself is main-actor only).
    private final class WeakEngine: @unchecked Sendable {
        weak var engine: Engine?
        init(_ e: Engine) { engine = e }
        init() {}
        /// For `init`: the catalog's use_agent is built before `self` is usable; the ref is filled right after.
        static var pending: WeakEngine { let w = WeakEngine(); pendingRef = w; return w }
        nonisolated(unsafe) static var pendingRef: WeakEngine?
    }

    /// Put every on-device tool into the catalog with its current availability and Settings state. Re-run when a
    /// permission or the hardware situation may have changed (a new conversation).
    private func registerAppleTools() async {
        let enabled = AppleToolPrefs.shared.enabled
        for t in AppleTools.all {
            let a = type(of: t).availability()
            await registry.register(t, source: .app, mounted: enabled.contains(t.name), available: a.available, reason: a.reason)
        }
    }

    /// The names Settings › Tools switches on — what a NEW conversation starts with.
    public var defaultMountedNames: Set<String> {
        Set(allTools.map(\.name).filter { settings.enabledTools.contains($0) }).union(AppleToolPrefs.shared.enabled).union([ManageToolsTool.toolName])
    }

    /// Settings › Tools toggled: apply to the catalog defaults AND to the current conversation (a user's switch wins over
    /// what the agent mounted). Called by `ToolsSection` after it updated `settings.enabledTools` / `AppleToolPrefs`.
    public func settingsToggled(_ name: String, on: Bool) {
        Task { if on { _ = await registry.mount([name]) } else { _ = await registry.unmount([name]) } }
    }

    /// Start a thread's mounted set: what was saved with it, else Settings' defaults.
    private func resetMounted(_ saved: [String]?) {
        let names = saved.map(Set.init) ?? defaultMountedNames
        Task { await registerAppleTools(); await registry.setMounted(names) }
    }

    /// The child id an event is about (nil for the parent's own events).
    nonisolated static func childId(of e: AgentEvent) -> String {
        switch e {
        case .childStarted(let i): i.id
        case .child(let id, _), .childStatus(let id, _): id
        default: ""
        }
    }

    public var loadedModel: ModelSpec? { if case .ready(let s) = readiness { return s }; return nil }
    /// #21: the name to show under the chat title — set only when the turns on screen were answered by a
    /// DIFFERENT model than the one loaded now (reopen a thread, or switch model with it open). A reopened
    /// thread gets a fresh context, so without this the old answers look like the current model's work.
    public var answeredBy: String? {
        guard let openedUnder, !openedUnder.isEmpty, openedUnder != loadedModel?.name else { return nil }
        return openedUnder
    }
    public var loadProgress: Double? { if case .loading(_, let p) = readiness { return p }; return nil }
    public var isGenerating: Bool { transcript.isRunning }
    public var allTools: [any Tool] { [CurrentTimeTool(), CalculatorTool(), DeviceInfoTool(), RememberTool(), RecallTool(), HttpTool(), ManageMessagesTool(), useAgentTool, SystemPromptTool(store: AppSystemPromptStore(settings)), RenderUITool(), AskUserTool()] }
    /// `use_agent`: children are built from the parent's model, gate, tools (minus use_agent — depth 1) and approval hook,
    /// read at spawn time so a model switch is honoured.
    private var useAgentTool: UseAgentTool { UseAgentTool(hub: hub, context: Engine.subAgentContext(for: WeakEngine(self))) }
    /// The child's tools are the parent's MOUNTED set, read from the registry at spawn time — minus use_agent (depth 1).
    private static func subAgentContext(for ref: WeakEngine) -> @Sendable () async -> SubAgentContext? {
        { [ref] in
            guard let engine = await MainActor.run(body: { ref.engine }) else { return nil }
            let (model, gate, policy, registry) = await MainActor.run { (engine.model, engine.gate, engine.approvalPolicy, engine.registry) }
            guard let model else { return nil }
            return SubAgentContext(model: model, gate: gate, availableTools: await registry.mounted, hooks: [policy])
        }
    }
    // Parent, child and resumed agents use the same app policy.
    private let approvalPolicy = AppApprovalPolicy()

    /// Answer an `ApprovalCard` (the transcript shows it until the agent emits `.approvalResolved`). A card inside a
    /// sub-agent's card is answered on that child (the parent knows nothing about it).
    public func resolve(_ request: ApprovalRequest, _ decision: ApprovalDecision) {
        guard let agent else {
            if DesignFixture.requested { Task { await DesignFixture.resolve(self, request, decision) } }   // DEBUG fixture, no model
            return
        }
        let children = transcript.agents.filter { !$0.status.isFinished }.map(\.info.id)
        Task {
            if await agent.resolve(approval: request.id, decision) { return }
            for id in children where await hub.resolve(child: id, approval: request.id, decision) { return }
        }
    }
    /// Answer an `AskUserCard`. The transcript shows the card until the agent emits `.interruptResolved`;
    /// a card inside a sub-agent's card is answered on that child. Timeouts need no call — the agent answers itself.
    public func answer(ask toolUseId: String, _ answer: AskUserAnswer) {
        let interruptId = AskUserTool.interruptId(toolUseId: toolUseId)
        guard let agent else {
            if DesignFixture.requested { Task { await DesignFixture.answer(self, toolUseId, answer) } }   // DEBUG fixture, no model
            return
        }
        let children = transcript.agents.filter { !$0.status.isFinished }.map(\.info.id)
        Task {
            if await agent.resolve(interrupt: interruptId, response: answer.interruptResponse) { return }
            for id in children where await hub.resolve(child: id, interrupt: interruptId, response: answer.interruptResponse) { return }
        }
    }
    /// The tools offered in THIS conversation right now (the registry's mounted set, as last reported) — what Share to
    /// Hugging Face records as the thread's tool specs. Before this was Settings' switches alone.
    public var activeTools: [any Tool] {
        let known: [any Tool] = allTools + AppleTools.all.map { $0 as any Tool } + [ManageToolsTool(registry: registry)]
        let names = Set(mountedNow)
        return known.filter { names.contains($0.name) }
    }
    /// Settings' one-line answer to "how many tools does the model get?" — the portable tools AND the
    /// on-device Apple ones that are switched on and runnable here (`ToolCountSummary`). Counting only
    /// `allTools` is what made build 10 say "6 of 6" above eight Apple toggles that were all on.
    public var toolSummary: String {
        ToolCountSummary.label(core: allTools.count,
                               coreEnabled: allTools.filter { settings.enabledTools.contains($0.name) }.count,
                               apple: AppleTools.all.map { (AppleToolPrefs.shared.enabled.contains($0.name), type(of: $0).availability().available) })
    }

    /// The model to bring up at launch: the last used one, else the catalog default
    /// (mlx-community/Qwen3-0.6B-4bit), else the smallest downloadable model.
    public var startupSpec: ModelSpec? {
        let models = store.catalog.models.filter { $0.runtime != .appleFM || AppleFoundationModel.availability().available }
        if let id = settings.lastModelId, let s = models.first(where: { $0.id == id }) {
            // Last used model lives on a drive that is not plugged in → start on the default instead, and say so.
            if let drive = store.storage.missingDrive(for: s) {
                transcript.note("\(s.name) is on \(drive), which isn't plugged in — using the default model until it is.")
            } else if let u = store.storage.unreadableDrive(for: s) {
                transcript.note("\(s.name) is on \(u.name), which is connected but can't be read right now — re-grant its folder in Settings › Storage. Using the default model until then.")
            } else { return s }
        }
        // The default (or anything else) sitting on a drive that is away/unreadable is not a startup candidate —
        // a model that IS here beats a download, and a download beats a drive error on the launch screen.
        let onDevice = models.filter { store.states[$0.id]?.isDownloaded == true }
        if let id = store.catalog.defaultModelId, let s = models.first(where: { $0.id == id }) {
            if store.storage.anyDriveProblem(for: s) == nil { return s }
            if let here = onDevice.first { return here }
            return s
        }
        if let here = onDevice.min(by: { $0.sizeBytes < $1.sizeBytes }) { return here }
        return models.filter { $0.isDownloadable && store.storage.anyDriveProblem(for: $0) == nil }.min { $0.sizeBytes < $1.sizeBytes }
    }

    /// Skipping the picker or relaunching after deletion must never start a download.
    public func bootstrap() {
        guard case .idle = readiness, bootstrapTask == nil, let preferred = startupSpec else { return }
        let spec: ModelSpec
        if !preferred.isDownloadable || store.localDirectory(preferred) != nil { spec = preferred }
        else if let local = store.catalog.models.first(where: { $0.isDownloadable && store.localDirectory($0) != nil }) {
            spec = local
        } else { return }
        bootstrapTask = Task { [weak self] in
            await self?.load(spec)
            self?.bootstrapTask = nil
        }
    }

    #if DEBUG
    /// Tests only: put a loaded model behind the engine without the download/load path (FakeModel + a spec).
    public func adoptForTesting(_ model: any Model, spec: ModelSpec) {
        self.model = model; agent = nil; readiness = .ready(spec); lastError = nil
    }
    /// Tests only: what `load` instantiates for a spec (default: the real runtime for `spec.runtime`). Lets a test
    /// drive the switch order with fakes that record when they were loaded and unloaded.
    public var modelFactoryForTesting: ((ModelSpec) -> any Model)?
    #endif

    private func makeModel(_ spec: ModelSpec) -> any Model {
        #if DEBUG
        if let f = modelFactoryForTesting { return f(spec) }
        #endif
        switch spec.runtime {
        case .mlx: return MLXModel()
        case .appleFM: return AppleFoundationModel()
        case .gguf: return GGUFModel()
        }
    }

    /// Switch to `spec`: download if needed (progress inline), then load. Remembers the choice.
    public func select(_ spec: ModelSpec) async {
        stopNearby()
        lastError = nil
        // Taken BEFORE a download: while the files come in, `readiness` is `.downloading`, so `loadedModel` reads nil
        // even though the previous model is still running. `load` needs the spec to bring it back if the new one fails.
        let previous = loadedModel
        if let problem = store.storage.anyDriveProblem(for: spec) {
            readiness = loadedModel.map { .ready($0) } ?? .failed(spec, problem)
            lastError = problem
            haptics.emit(.error); return
        }
        if spec.isDownloadable, store.localDirectory(spec) == nil {
            // A model RECORDED on a drive is never re-downloaded behind the user's back: if its files are not
            // where storage.json says, the row has to say so (needs drive / unreadable / gone), not fetch 500 MB.
            if store.storage.location(of: spec.id).isExternal {
                store.refresh()
                let msg = store.storage.anyDriveProblem(for: spec) ?? "\(spec.displayName) should be on \(store.locationName(spec)) but its files are not there — download it again from Models."
                store.storage.diagnostics.log("\(spec.id): select refused auto-download — \(msg)")
                readiness = loadedModel.map { .ready($0) } ?? .failed(spec, msg); lastError = msg; haptics.emit(.error); return
            }
            if settings.offline || NetworkPolicy.isOffline {
                readiness = .failed(spec, "\(spec.displayName) is not on this device and offline mode is on."); return
            }
            readiness = .downloading(spec, done: 0, total: spec.sizeBytes)
            store.download(spec)
            while true {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { readiness = .idle; return }
                switch store.states[spec.id] ?? .notDownloaded {
                case .downloading(let done, let total, _, _): readiness = .downloading(spec, done: done, total: total); continue
                case .downloaded: haptics.emit(.downloadFinished); break
                // The store's message is about the TRANSFER ("Hugging Face is limiting requests right now…").
                // On the chat screen there is no row naming the model, so the sentence arrived with no subject —
                // "Your progress is kept" above "No model is running yet." told a person nothing about what failed.
                case .failed(let msg): readiness = .failed(spec, Self.downloadFailed(spec, msg)); haptics.emit(.error); return
                case .paused: readiness = .failed(spec, "\(spec.displayName) is paused part-way — resume it in Models."); return
                case .notDownloaded: readiness = .failed(spec, "\(spec.displayName) stopped downloading before it finished."); return
                case .needsDrive(let d): readiness = .failed(spec, "\(spec.displayName) is on \(d). Plug it in to use it."); return
                case .driveUnreadable(let d, _): readiness = .failed(spec, "\(d) is connected but loopl can't read it — re-grant its folder in Settings › Storage."); return
                case .moving: continue
                }
                break
            }
        }
        await load(spec, repaired: false, fallback: previous)
    }

    public func load(_ spec: ModelSpec) async { await load(spec, repaired: false) }

    /// Loads `spec`; when the load fails ON THE TOKENIZER FILES (unknown tokenizer_class, missing chat template) and the
    /// model came from the Hub, refresh its small files once (`ModelStore.repairFiles`, weights untouched) and retry.
    ///
    /// ORDER: the model that is loaded is UNLOADED FIRST, then the new one is read from disk. Before, the new weights
    /// were loaded with the old ones still resident so a failed load could keep the old model — but that made the peak
    /// of every switch `old + new`, and iOS kills the process at the jetsam ceiling (~5 GB on an 8 GB iPhone) even
    /// when either model alone fits. Disk is the library; RAM holds one model. If the new load fails, the previous
    /// model is reloaded from disk (`fallback`) — one extra load on the failure path instead of a kill on the common one.
    private func load(_ spec: ModelSpec, repaired: Bool, fallback: ModelSpec? = nil) async {
        stopNearby()
        // Same guard as the other mutators (`tapControl`, `newConversation`, …): a switch mid-answer would now unload
        // the model the agent is streaming from. Before, the old model stayed resident until the new one had loaded,
        // so a switch during a turn "worked" by accident; the picker row refuses it, but the context menu, Retry /
        // Resume / Try again and a download that finishes while the person is chatting all reach here unguarded.
        guard !isGenerating else {
            if let fallback { readiness = .ready(fallback) } else if case .ready = readiness {} else { readiness = .idle }
            lastError = "wait for the answer to finish, then pick \(spec.displayName) again"; haptics.emit(.error); return
        }
        lastError = nil
        let previous = fallback ?? loadedModel
        readiness = .loading(spec, progress: 0)
        let m = makeModel(spec)
        let dir = spec.isDownloadable ? store.localDirectory(spec) : nil
        if spec.isDownloadable && dir == nil {
            // Nothing has been unloaded yet: the previous model is still running and stays ready.
            let msg: String
            if let problem = store.storage.anyDriveProblem(for: spec) { msg = problem }
            else { msg = "\(spec.displayName) is not downloaded yet" }
            if let previous { readiness = .ready(previous); lastError = msg } else { readiness = .failed(spec, msg) }
            return
        }
        if let old = model {
            // Free before we fill. `Memory.fits` and the loader below see the budget with the old weights gone.
            await old.unload()
            model = nil; agent = nil
            await Task.yield()   // Metal buffers are released off the calling thread; give them a beat before the next load
        }
        do {
            try await m.load(spec, from: dir) { p in Task { @MainActor in if case .loading = self.readiness { self.readiness = .loading(spec, progress: p) } } }
            model = m
            agent = nil
            readiness = .ready(spec)
            settings.lastModelId = spec.id
            if previous != nil || !transcript.items.isEmpty { transcript.note("Switched to \(spec.displayName)") }
            haptics.emit(.modelLoaded)
        } catch {
            if !repaired, spec.isDownloadable, spec.runtime == .mlx, TokenizerFiles.isTokenizerError(error),
               !settings.offline, !NetworkPolicy.isOffline {
                // The files next to the weights are wrong for this app (e.g. a repo exported with transformers 5 that has
                // since been fixed on the Hub). Refresh just those — a few KB — and try once more. Never the weights.
                readiness = .repairing(spec)
                transcript.note("Repairing \(spec.displayName)'s model files…")
                do {
                    let changed = try await store.repairFiles(spec)
                    if !changed.isEmpty { await load(spec, repaired: true, fallback: previous); return }
                    lastError = nil
                    // said "Its files match Hugging Face, so the repo itself needs fixing." — which asks
                    // the reader to go and fix a repository they do not own. This branch is the dead end: loopl has
                    // already refetched the small files and they came back identical, so nothing on this device can
                    // change the outcome. Say that it is not their fault, and give them the move that is theirs.
                    await restore(previous, after: spec, message: TokenizerFiles.cannotBeFixedMessage(for: spec.displayName)
                                        + " (\(error.localizedDescription))")
                } catch let repairError {
                    // The fetch itself failed (network, Hub, disk) — that IS worth retrying, and "Try again" is a
                    // real button. The old copy said "tap Repair ... Repair failed: ...", naming a control that
                    // does not exist and contradicting itself in the same breath.
                    await restore(previous, after: spec, message: TokenizerFiles.fetchFailedMessage(for: spec.displayName)
                                        + " (\(repairError.localizedDescription))")
                }
                haptics.emit(.error)
                return
            }
            if TokenizerFiles.isTokenizerError(error), spec.isDownloadable, spec.runtime == .mlx {
                // We are here because the automatic repair above did NOT run, and that happens for two quite
                // different reasons which the old single message got wrong both ways: either we are offline (loopl
                // can fix this, just not now) or `repaired` is already true (the files were refreshed and the model
                // still will not load, so nothing here will fix it). Say which.
                let offline = settings.offline || NetworkPolicy.isOffline
                await restore(previous, after: spec, message: (offline ? TokenizerFiles.needsInternetMessage(for: spec.displayName)
                                                                       : TokenizerFiles.cannotBeFixedMessage(for: spec.displayName))
                                    + " (\(error.localizedDescription))")
                haptics.emit(.error); return
            }
            // A drive pulled mid-load reads as a missing file: say which drive, not "No such file".
            let reason = store.storage.location(of: spec.id).isExternal && store.storage.directory(for: spec) == nil
                ? "\(store.locationName(spec)) was disconnected while loading \(spec.displayName)."
                : error.localizedDescription
            await restore(previous, after: spec, message: "\(spec.displayName) failed to load: \(reason)", bare: reason)
            haptics.emit(.error)
        }
    }

    /// The new model did not load. Bring the previous one back from disk so the user is where they were — the banner
    /// shows nothing and the inline line (`lastError`) says what failed. With no previous model, or when the reload
    /// itself fails, the readiness banner carries the message (and Try again).
    private func restore(_ previous: ModelSpec?, after failed: ModelSpec, message: String, bare: String? = nil) async {
        guard let previous else { readiness = .failed(failed, bare ?? message); lastError = nil; return }
        let dir = previous.isDownloadable ? store.localDirectory(previous) : nil
        if previous.isDownloadable && dir == nil { readiness = .failed(failed, bare ?? message); lastError = nil; return }
        let m = makeModel(previous)
        readiness = .loading(previous, progress: 0)
        do {
            try await m.load(previous, from: dir) { p in Task { @MainActor in if case .loading = self.readiness { self.readiness = .loading(previous, progress: p) } } }
            model = m; agent = nil
            readiness = .ready(previous)
            lastError = message
        } catch {
            model = nil; agent = nil
            readiness = .failed(failed, "\(bare ?? message) \(previous.displayName) could not be reloaded either: \(error.localizedDescription)")
            lastError = nil
        }
    }

    public func unload() async {
        stopNearby()
        await model?.unload()
        model = nil; agent = nil
        readiness = .idle
    }

    /// The model is gone from disk — drop it if it is the loaded one.
    ///
    /// `async` on purpose, and callers MUST await it before they unlink anything. This used to return immediately
    /// after firing `Task { await unload() }`, while `ModelsView.delete` went straight on to
    /// `FileManager.removeItem` — so the weights were unlinked while the model still held them, and nothing in the
    /// path looked at `isGenerating`. Deleting the model that was mid-answer left the app describing a state it was
    /// not in: `unload()` sets `model = nil`, `agent = nil` and `readiness = .idle` while the agent keeps streaming
    /// from its own reference, so the screen said *no model is running* with a model visibly still talking, the next
    /// turn had nothing to answer with, and `stop()` — which reads `agent` — could no longer cancel the run cleanly
    /// and had to fall back to its grace timer.
    ///
    /// Order now: stop the answer · wait for the turn to settle · release the weights · only then does the caller
    /// delete the files.
    public func didDelete(_ spec: ModelSpec) async {
        if settings.lastModelId == spec.id { settings.lastModelId = nil }
        guard loadedModel?.id == spec.id else { return }
        if isGenerating || runTask != nil {
            stop()
            await waitForTurnToSettle()
        }
        await unload()
    }

    /// Bounded wait for the turn in flight to end after `stop()`. Polling on the main actor rather than
    /// `await runTask?.value`: a `Task<Void, Never>` cannot be interrupted by cancelling the waiter, so awaiting its
    /// value directly would hand a hung turn the power to hang a delete. `stop()` settles the transcript itself
    /// after `stopGrace`, so twice that is a ceiling we should never reach — and if we do, the delete proceeds
    /// anyway, because the person asked for the files to go.
    private func waitForTurnToSettle() async {
        let deadline = Date().addingTimeInterval(Self.stopGrace * 2)
        while transcript.isRunning || runTask != nil {
            if Date() >= deadline { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    public func clear() { transcript.clear(); agent = nil; openedUnder = nil; continuedHere = false; resetMounted(nil); stopChildren() }

    /// A child belongs to the thread that spawned it: leaving the thread (new / open / delete / clear) cancels every live
    /// child and drops wakes that have not run — a finished envelope stays answerable by id for this session.
    private func stopChildren() {
        pendingWakes.removeAll()
        Task { await hub.stopAll() }
    }

    /// Save what is on screen (if anything was said) and start fresh.
    public func newConversation() {
        guard !isGenerating else { return }
        archiveCurrent()
        transcript.clear(); agent = nil; currentId = UUID(); currentEditedAt = nil
        openedUnder = nil; continuedHere = false
        resetMounted(nil)
        stopChildren()
    }

    /// Reopen a saved conversation. The model starts a fresh context — the
    /// visible turns are restored, not the raw token history.
    func open(_ c: SavedConversation) {
        guard !isGenerating else { return }
        archiveCurrent()
        currentId = c.id
        currentEditedAt = c.editedAt
        transcript = c.transcript()
        // a thread saved mid-turn (the app was killed while the model read the message — #166 keeps it)
        // reopens with the question and no answer. Say so, and what to do; the model's history drops the dangling turn
        // (`Transcript.messages`), so sending again or Retry both work.
        if case .user? = transcript.items.last?.kind { transcript.note(Self.unansweredNote) }
        agent = nil
        openedUnder = c.modelName
        continuedHere = false
        resetMounted(c.mounted)          // the thread's own tool set, else Settings' defaults
        stopChildren()
    }

    /// Under a reopened message that never got its answer.
    static let unansweredNote = "The app closed before the model answered. Hold the message and choose Retry, or send it again."

    func delete(_ c: SavedConversation) { delete(ids: [c.id]) }

    /// Delete several saved conversations at once (History › Select → Delete). If the thread on screen is among
    /// them, the chat resets to a fresh, empty one — transcript, agent and model context — so nothing stale is kept.
    /// Returns how many threads were removed.
    @discardableResult
    func delete(ids: Set<UUID>) -> Int {
        let n = archive.delete(ids: ids)
        if ids.contains(currentId) { transcript.clear(); agent = nil; currentId = UUID(); currentEditedAt = nil; openedUnder = nil; continuedHere = false; resetMounted(nil); stopChildren() }
        return n
    }

    /// Save the thread on screen as it is now — called when the app leaves the foreground so a kill mid-answer
    /// (memory pressure in a video turn, a swipe-away) keeps the message and whatever was answered so far.
    public func saveNow() { archiveCurrent() }

    private func archiveCurrent() {
        if let saved = SavedConversation.from(transcript, id: currentId, modelName: loadedModel?.name, editedAt: currentEditedAt,
                                              modelId: loadedModel.map { $0.repo.isEmpty ? $0.id : $0.repo }, tools: activeTools.map(\.toolSpec),
                                              mounted: mountedNow) { archive.upsert(saved) }
    }

    // MARK: - Hold a message: Edit · Delete from here · Retry

    /// Edit a user turn and regenerate: everything from that turn on is removed, the model's history is
    /// rebuilt from what is kept (`Transcript.messages`), a FRESH agent is started on it and the edited
    /// text is sent as an ordinary turn — tools, approvals and the event loop exactly as for a new message.
    /// The pictures attached to the original turn travel with the edit.
    public func edit(_ itemId: UUID, text: String) {
        guard !isGenerating, loadedModel != nil, let item = transcript.item(itemId), case .user = item.kind else { return }
        let kept = transcript.truncated(before: itemId)
        rewrite(kept)
        regenerate(text, images: item.images, videos: item.videos)
    }

    /// Re-run the agent from the user turn that owns `itemId` (an assistant row, a tool row — or a user row itself).
    public func retry(_ itemId: UUID) {
        guard !isGenerating, loadedModel != nil, let turn = transcript.userTurn(before: itemId), case .user(let text) = turn.kind else { return }
        let kept = transcript.truncated(before: turn.id)
        rewrite(kept)
        regenerate(text, images: turn.images, videos: turn.videos)
    }

    /// The edited / retried turn goes through `send` like any other. DEBUG design fixtures have no model
    /// behind the "ready" state, so they replay a scripted answer instead (captures only).
    private func regenerate(_ text: String, images: [ImageBlock], videos: [VideoBlock] = []) {
        if model == nil, DesignFixture.requested { Task { await DesignFixture.regenerate(self, text: text, images: images) }; return }
        send(text, images: images, videos: videos)
    }

    /// Remove `itemId` and everything after it. The thread stays open for a new message.
    public func deleteFrom(_ itemId: UUID) {
        guard !isGenerating, transcript.index(of: itemId) != nil else { return }
        rewrite(transcript.truncated(before: itemId))
        if transcript.items.isEmpty { archive.delete(id: currentId) } else { archiveCurrent() }
    }

    /// Install a truncated transcript: the agent is rebuilt lazily on the kept history, the edit is stamped.
    private func rewrite(_ kept: Transcript) {
        transcript = kept
        currentEditedAt = Date()
        lastError = nil
        if let model {
            let a = Agent(model: model, systemPrompt: effectiveSystemPrompt, messages: kept.messages, hooks: [approvalPolicy], registry: registry)
            agent = a
        } else {
            agent = nil
        }
    }

    /// Can the loaded model look at pictures? (`ModelSpec.vision`, MLX runtime.) Gates the composer's attach button.
    public var canSeeImages: Bool {
        #if DEBUG
        // A design fixture declares a vision model READY without loading one — MLX cannot run on a simulator at
        // all. Without this the composer's attach menu never appears in those scenes, so the picker that takes
        // photos and videos had no guard that could run anywhere (VideoInputUITests failed on every machine).
        if let designVision { return designVision }
        #endif
        return loadedModel?.supportsVision == true
    }
    #if DEBUG
    /// Set only by `DesignFixture` (`--design-fixture vision|video`): pretends the ready model can see pictures.
    public var designVision: Bool?
    #endif

    /// The system prompt the model gets: Settings › System prompt, as the user wrote it, for every model. loopl's own
    /// models carry their identity in their weights (loopl-train bakes it in), so nothing is prepended here.
    public var effectiveSystemPrompt: String { settings.systemPrompt }

    public func send(_ text: String, images: [ImageBlock] = [], videos: [VideoBlock] = []) {
        guard !isGenerating else { return }
        #if DEBUG
        // A design fixture is "ready" with nothing behind it. Replay the scripted answer instead of refusing —
        // the same path Edit / Retry already take (`regenerate`), so a fixture can be continued for a capture.
        if model == nil, DesignFixture.requested, case .ready = readiness, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            continuedHere = true
            Task { await DesignFixture.regenerate(self, text: text, images: images) }
            return
        }
        #endif
        guard let model, let spec = loadedModel else { lastError = "the model is still loading"; haptics.emit(.error); return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !images.isEmpty || !videos.isEmpty else { return }
        lastError = nil
        haptics.emit(.send)
        continuedHere = true   // #21: from here on the thread also holds this model's answers
        // Generation params are the model's own maxed defaults (spec.defaultParams, set at load): no caps here.
        // Tools come from `registry` (this conversation's mounted set), read by the agent at every model request.
        let agent = self.agent ?? Agent(model: model, systemPrompt: effectiveSystemPrompt, hooks: [approvalPolicy], registry: registry)
        self.agent = agent
        // A text model cannot see: keep the picture in the transcript (so the user knows what was sent)
        // but tell them, and send the words only — never silently drop or pretend.
        var sent = images
        if !images.isEmpty, !spec.supportsVision {
            sent = []
            transcript.note("\(spec.displayName) can't see pictures — pick a vision model (Qwen3-VL, Qwen3.5…) in Models. Sent the text only.")
        }
        // A video stays in the message for every model: a vision checkpoint gets the frames, a text model reads the
        // block's honest stand-in line plus the transcript (`Message.textWithVideoFallback`) — so it still knows
        // what was said, and is told plainly that it cannot see the frames.
        if !videos.isEmpty, !spec.supportsVision {
            transcript.note("\(spec.name) can't watch video — it gets the words that were spoken only. Pick a Qwen3-VL model in Models to send the frames.")
        }
        transcript.user(text, images: images, videos: videos)
        archiveCurrent()   // the message is on disk before the model runs — a crash, a kill or an error can't lose it
        let prompt = text.isEmpty ? (videos.isEmpty ? "What's in this image?" : "What happens in this video?") : text
        start(agent, Loopl.Message.user(prompt, images: sent, videos: videos))
    }

    // MARK: - control taps (a tool row's "Turn off" / mini player / "Vibrate again")

    /// Tool-use ids whose control tap is running — the row's control dims and shows the sweep (`looplControlBusy`).
    public internal(set) var controlBusy: Set<String> = []

    /// Whether a control tap can run right now: a model is loaded and no turn is generating. The transcript view passes
    /// a handler only then; otherwise the controls are drawn disabled (the state they show stays true).
    public var canTapControls: Bool {
        #if DEBUG
        if model == nil, DesignFixture.requested, case .ready = readiness { return !isGenerating }
        #endif
        return model != nil && !isGenerating
    }

    /// The user tapped the control under tool row `toolUseId`: run `action.tool` with `action.args` through the agent's
    /// normal tool path (`Agent.invokeTool` — hooks, the approval policy, registry mount-on-call) with NO model call,
    /// then put the fresh result on the SAME row (`Transcript.applyControlResult`) and save the thread.
    ///
    /// How it is recorded: the row keeps its original arguments and gains `controlTaps` (the card says "updated by your
    /// tap"); History saves the latest result + control with that row (no extra row — a tap is not a model turn); the
    /// model's own history gets one tool-use + tool-result pair whose result starts with `Agent.tappedResultPrefix`, so
    /// the next turn knows the flashlight is off and that the user did it. An approval card, if the policy asks, appears
    /// exactly as for a model's call and `resolve` answers it.
    public func tapControl(_ toolUseId: String, _ action: ControlAction) {
        guard !controlBusy.contains(toolUseId) else { return }
        #if DEBUG
        if model == nil, DesignFixture.requested { Task { await DesignFixture.tapControl(self, toolUseId, action) }; return }
        #endif
        guard !isGenerating else { lastError = "wait for the answer to finish"; haptics.emit(.error); return }
        guard let model else { lastError = "the model is still loading"; haptics.emit(.error); return }
        let agent = self.agent ?? Agent(model: model, systemPrompt: effectiveSystemPrompt, messages: transcript.messages, hooks: [approvalPolicy], registry: registry)
        self.agent = agent
        lastError = nil
        controlBusy.insert(toolUseId)
        haptics.emit(.toolStart)
        let use = ToolUse(toolUseId: Self.tapId(), name: action.tool, input: action.args)
        let system = effectiveSystemPrompt, gate = self.gate
        Task { [weak self] in
            await agent.setSystemPrompt(system); await agent.setModelGate(gate)
            do {
                for try await event in agent.invokeTool(use) {
                    guard let self else { return }
                    switch event {
                    case .toolStarted: break                                   // not a new row: the tapped row is the row
                    case .toolResult(let r):
                        // An error (denied, torch busy) leaves the card on its last true state; the error line says why.
                        self.transcript.applyControlResult(for: toolUseId, r)
                        self.haptics.emit(r.isError ? .error : .toolFinish)
                        if r.isError { self.lastError = r.content.hasPrefix("Error: ") ? String(r.content.dropFirst(7)) : r.content }
                    case .approvalRequested, .approvalResolved: _ = self.transcript.apply(event)
                    default: _ = self.transcript.apply(event)
                    }
                }
            } catch {
                self?.lastError = error.localizedDescription
                self?.haptics.emit(.error)
            }
            self?.controlBusy.remove(toolUseId)
            self?.archiveCurrent()
        }
    }

    /// Ids for tapped calls: `tap_` + 8 hex — distinguishable from the model's `tooluse_…` in the model's history and in exports.
    static func tapId() -> String { "tap_" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased() }

    /// Run one turn of `agent` on `message`, folding every event into the transcript. Shared by `send` and the wake.
    private func start(_ agent: Agent, _ message: Loopl.Message) {
        let system = effectiveSystemPrompt, gate = self.gate
        transcript.isRunning = true
        runTask = Task { [weak self] in
            await agent.setSystemPrompt(system); await agent.setModelGate(gate)      // tools come from `registry`
            // The agent reports a failure itself (`.forceStop`) and THEN throws the same error. Remember that it did,
            // so the catch below does not write the identical line a second time (a model error read
            // "stopped: the model fell over" *and* "error: the model fell over" — two notes for one failure).
            var alreadyReported = false
            do {
                for try await event in agent.stream([message]) {
                    guard let self else { return }
                    if self.transcript.apply(event) { self.archiveCurrent() }
                    switch event {
                    case .toolStarted: self.haptics.emit(.toolStart)
                    case .approvalRequested, .child(_, .approvalRequested): self.haptics.emit(.approvalNeeded)
                    case .toolResult(let r): self.haptics.emit(r.isError ? .error : .toolFinish)
                    case .forceStop: alreadyReported = true
                    default: break
                    }
                }
            } catch is CancellationError {
                self?.transcript.stopped()
            } catch {
                self?.haptics.emit(.error)
                self?.lastError = error.localizedDescription
                if !alreadyReported { self?.transcript.note(Transcript.failureNote(error.localizedDescription)) }
                self?.transcript.isRunning = false
            }
            if let self, self.transcript.isRunning { self.transcript.stopped() }   // iteration ended without .result (cancelled task)
            // every exit saves. Before, only a loop that ENDED NORMALLY (apply → true) or Stop reached the
            // archive — a model error, a tool crash or a cancelled task left the turn (and a first-turn thread) off disk.
            self?.archiveCurrent()
            self?.drainWakes()      // a child that finished while this turn ran
        }
    }

    // MARK: - Sub-agent wake (SDK `SubAgentHub.onFinished` → a synthetic turn on the parent)

    /// A DETACHED child finished (any outcome). Runs the parent on "[use_agent <id> finished] <result>" now, or queues
    /// it while the parent is generating / the user is typing / no model is loaded (FIFO, one in flight — wake.ts).
    private func childFinished(_ env: SubAgentEnvelope) {
        guard transcript.agentIndex(env.id) != nil else { return }   // belongs to a thread that is no longer on screen
        pendingWakes.append(env)
        drainWakes()
    }

    private func drainWakes() {
        guard !isGenerating, !userIsTyping, let model, loadedModel != nil, !pendingWakes.isEmpty else { return }
        let env = pendingWakes.removeFirst()
        let prompt = SubAgentWake.prompt(for: env)
        let agent = self.agent ?? Agent(model: model, tools: activeTools, systemPrompt: effectiveSystemPrompt, hooks: [approvalPolicy])
        self.agent = agent
        transcript.note(SubAgentWake.line(for: env))   // one system-styled line (`SubAgentWake.prefix`), not the user speaking
        haptics.emit(.toolFinish)
        start(agent, Loopl.Message.user(prompt))
    }

    /// The stop button (STOP-LOCATION 2026-10-07). Before: `runTask?.cancel()` cancelled the task ITERATING the
    /// agent's stream — the iteration ended with nil, `.result` never arrived, `isRunning` stayed true, and a tool
    /// parked on a continuation (location permission / fix with no run loop behind it) kept the agent's turn alive
    /// anyway. Now: the AGENT is cancelled (`cancelRun`), so the model stream ends at its next token, a hung tool
    /// returns "Tool execution cancelled" at once and the host still receives every closing event; children of this
    /// thread stop too. If the agent has not reported within `stopGrace`, the transcript is settled by hand.
    public func stop() {
        #if DEBUG
        DesignFixture.replay?.cancel()
        #endif
        guard transcript.isRunning || runTask != nil else { return }
        agent?.cancelRun()
        stopChildren()
        let task = runTask
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.stopGrace * 1_000_000_000))
            guard let self, self.transcript.isRunning, self.runTask == task else { return }
            task?.cancel()
            self.transcript.stopped()
            self.archiveCurrent()
        }
    }
    /// How long the agent gets to end on its own after `stop()` before the transcript is settled from here.
    nonisolated static let stopGrace: TimeInterval = 1.5
}
