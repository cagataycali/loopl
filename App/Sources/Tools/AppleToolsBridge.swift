import Foundation
import Observation
import SwiftUI
import Loopl
import LooplUI
import LooplAppleTools

/// Which on-device Apple tools the user has switched on. Separate from
/// `AppSettings.enabledTools` so an existing install (whose saved list predates
/// these tools) gets the DEFAULT-ON ones switched on (`AppleTool.defaultOn`; the
/// rest stay off — fewer tools help small models); unavailable tools are never
/// sent to the model whatever the toggle says.
@MainActor @Observable
public final class AppleToolPrefs {
    public static let shared = AppleToolPrefs()
    public var enabled: Set<String> { didSet { UserDefaults.standard.set(Array(enabled), forKey: "loopl.appleTools") } }
    /// location: exact position instead of ~1 km — the PERSON's switch (a 0.8B set a `precise` argument true 9/9 times, so the model has none).
    public var preciseLocation: Bool { didSet { LocationTool.precise = preciseLocation } }
    /// Tools this install has already seen — a tool added in an update starts ON even when a saved list exists.
    private static let seenKey = "loopl.appleTools.seen"
    /// Tools that were default-OFF when first shipped and are default-ON now (once-only switch-on, see init).
    static let laterDefaultOn: Set<String> = ["location"]
    private static let flippedOnKey = "loopl.appleTools.flippedOn"
    private init() {
        let d = UserDefaults.standard
        let names = Set(AppleTools.names)
        let seen = Set((d.array(forKey: Self.seenKey) as? [String]) ?? [])
        var set = Set((d.array(forKey: "loopl.appleTools") as? [String]) ?? AppleTools.defaultOnNames)
        set.formUnion(names.subtracting(seen).filter(AppleTools.isDefaultOn))     // new in this build → on only when the tool is default-on
        // A tool whose default flipped to ON in a later build switches on ONCE for installs that already had it off
        // (STOP-LOCATION 2026-10-07: `location` shipped off; the owner's "not working" was partly the model saying it
        // could not). Switching it off again afterwards is respected — the flip is recorded.
        let flipped = Set((d.array(forKey: Self.flippedOnKey) as? [String]) ?? [])
        set.formUnion(Self.laterDefaultOn.subtracting(flipped).filter(AppleTools.isDefaultOn))
        d.set(Array(Self.laterDefaultOn).sorted(), forKey: Self.flippedOnKey)
        set.formIntersection(names)                // removed tools (apple_intelligence) drop out of the saved list
        enabled = set
        preciseLocation = LocationTool.precise
        d.set(Array(names).sorted(), forKey: Self.seenKey)
    }
    /// The tools the agent gets this turn: switched on AND available on this device right now.
    public var active: [any Tool] {
        AppleTools.all.filter { enabled.contains($0.name) && type(of: $0).availability().available }
    }
}

/// The app always asks before handing data to a website or another app.
/// SDK clients can still choose their own approval policy. Old "Never" and
/// scheme exceptions do not carry over to this app's per-request consent.
struct AppApprovalPolicy: HookProvider {
    func registerHooks(_ registry: HookRegistry) {
        registry.addCallback(BeforeToolCallEvent.self) { event in
            let input = event.toolUse.input
            if let tool = event.selectedTool as? HttpTool {
                guard let request = try? HttpTool.parse(input, maxTimeout: tool.maxTimeout),
                      var approval = tool.requiresApproval(for: input), let host = request.url.host else {
                    event.cancelTool = "Invalid web request"
                    return
                }
                approval.risk = max(.medium, approval.risk)
                approval.bodyPreview = request.body.map { String(decoding: $0, as: UTF8.self) }
                let fields = request.body == nil ? "the URL and headers" : "the URL, headers and body"
                let action = request.method == "DELETE" ? " This request can delete data." : ""
                approval.detail = "Send \(fields) below to \(host)? The site also sees your IP address.\(action)"
                event.approval = approval
            } else if event.selectedTool is OpenAppTool {
                guard let request = try? OpenAppTool.parse(input) else {
                    event.cancelTool = "Invalid app link"
                    return
                }
                let app = OpenAppTool.appName(for: request.scheme)
                let target = request.url.host.flatMap { $0.isEmpty ? nil : $0 }
                let recipient = ["http", "https"].contains(request.scheme) ? target ?? app : app
                var detail = "Open \(recipient) and share the full link below, including its parameters?"
                if let fallback = request.fallback {
                    detail += "\nIf opening fails, send this link to \(fallback.host ?? fallback.scheme ?? "the fallback app") instead?\n\(fallback.absoluteString)"
                }
                event.approval = ApprovalRequest(toolName: "open_app", title: "Open \(recipient)", method: "OPEN",
                                                 url: request.url.absoluteString, detail: detail, risk: .medium, input: input)
            } else if event.selectedTool is LocationTool {
                // Going online while waiting for a fix can't authorize an
                // unreviewed lookup. Only this pending call can receive it.
                let online = !NetworkPolicy.isOffline
                event.selectedTool = LocationTool(allowPlaceLookup: online)
                guard online else { return }
                event.approval = ApprovalRequest(toolName: "location", title: "Look up your city with Apple",
                                                 detail: "Allow Apple’s geocoding service to use your approximate coordinates to find a place name? The local model also receives the location allowed in Settings.",
                                                 risk: .medium)
            }
        }
    }
}
