#if LOOPL_MESH
import CoreImage.CIFilterBuiltins
import SwiftUI
import Loopl
import LooplMesh
import LooplUI

struct NearbyProgramLink: View {
    let engine: Engine
    @State private var presented = false

    var body: some View {
        Button { presented = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title3).foregroundStyle(LooplDesign.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Share on Mesh").font(.body.weight(.medium)).foregroundStyle(.primary)
                    Text("Let one nearby device ask your model over Bluetooth.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary).accessibilityHidden(true)
            }.frame(minHeight: 48).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mesh-host")
        .sheet(isPresented: $presented) { NearbyProgramView(engine: engine) }
    }
}

private struct NearbyProgramView: View {
    let engine: Engine
    private var host: NearbyProgram { engine.nearby }
    private var device: String { LooplDesign.deviceName }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var awake = false
    @State private var changedTimer = false
    @State private var showCode = false
    private enum GuestCheck { case manual, matched, mismatch, unavailable }
    @State private var guestCheck = GuestCheck.manual
    @State private var scanningGuest = false

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let compact = geometry.size.height < 680 || type >= .xxLarge
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: compact ? 15 : 22) {
                            if !compact || (step == 0 && engine.loadedModel?.isDownloadable != true && !type.isAccessibilitySize) { diagram }
                            content
                            if compact { controls }
                        }
                        .frame(maxWidth: 462)
                        .padding(.horizontal, compact ? 17 : 22).padding(.vertical, compact ? 10 : 16)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .safeAreaInset(edge: .bottom) {
                        if !compact && (step != 0 || !preparingModel) {
                            controls.frame(maxWidth: 462).padding(.horizontal, 22).padding(.vertical, 12)
                                .frame(maxWidth: .infinity).background(.bar)
                        }
                    }
                    .onChange(of: host.demoAnswer.isEmpty) { _, empty in
                        guard !empty else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                            reader.scrollTo("demo-response", anchor: .center)
                        }
                    }
                }
                .id(showCode ? 5 : step)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(host.isDemo ? "On-device demo" : "Share on Mesh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !host.isRunning {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
            }
        }
        .interactiveDismissDisabled(host.isRunning)
        .onDisappear { host.stop(); restoreTimer() }
        .onChange(of: step) {
            showCode = false
            scanningGuest = false
            guestCheck = .manual
        }
        .sheet(isPresented: $scanningGuest) {
            if case .confirming(let guest) = host.phase, !host.isDemo {
                MeshGuestScanner { code in
                    guard scanningGuest, host.phase == .confirming(guest) else { return }
                    scanningGuest = false
                    if let code {
                        guestCheck = host.matchesGuestCode(code, for: guest) ? .matched : .mismatch
                    } else if guestCheck != .mismatch {
                        guestCheck = .unavailable
                    }
                }
            }
        }
        .onChange(of: host.isRunning) { if !host.isRunning { restoreTimer() } }
        .onChange(of: scene) { if scene == .background { host.stop(); restoreTimer() } }
        .onChange(of: awake) {
            if awake && host.isRunning {
                if !UIApplication.shared.isIdleTimerDisabled {
                    UIApplication.shared.isIdleTimerDisabled = true
                    changedTimer = true
                }
            } else { restoreTimer() }
        }
    }

    private func restoreTimer() {
        if changedTimer { UIApplication.shared.isIdleTimerDisabled = false; changedTimer = false }
        awake = false
    }

    // Keep the top of each step visible when the person has scrolled on a smaller screen.
    private var step: Int {
        switch host.phase {
        case .idle, .ended: 0
        case .starting: 1
        case .inviting: 2
        case .confirming: 3
        case .hosting: 4
        }
    }

    private var diagram: some View {
        HStack(spacing: 12) {
            LooplMark().frame(width: 54, height: 54)
                .frame(width: 78, height: 78).background(.background, in: RoundedRectangle(cornerRadius: 22))
            HStack(spacing: 5) {
                ForEach(0..<3) { _ in Circle().frame(width: 4) }
                Image(systemName: step == 4 ? "lock.fill" : "wave.3.right")
                    .font(.body.weight(.semibold))
                    .symbolEffect(.pulse, isActive: !reduceMotion && host.isRunning && step != 4)
                ForEach(0..<3) { _ in Circle().frame(width: 4) }
            }.foregroundStyle(LooplDesign.accent)
            Image(systemName: host.isDemo ? "person.fill" : "iphone")
                .font(.system(size: 35, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 78, height: 78).background(.background, in: RoundedRectangle(cornerRadius: 22))
                .overlay(alignment: .bottomTrailing) {
                    if step == 4 {
                        Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white, .green)
                    }
                }
        }.frame(height: 84).accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch host.phase {
        case .idle:
            introduction
        case .ended(let why):
            if why == .closed { introduction }
            else {
                heading(reason(why).0, reason(why).1)
                if why == .denied {
                    Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                }
                introduction
            }
        case .starting:
            heading("Starting Bluetooth", "Your device will be visible with a temporary name.")
            ProgressView()
        case .inviting:
            if showCode, let payload = host.verificationCode {
                heading("Verify \(host.name)", host.isDemo
                        ? "This example shows the temporary ID. The demo only works on this device."
                        : "In your private Mesh chat, tap Verify device and scan this code. It only checks the ID.")
                MeshVerificationCode(payload: payload)
                Button("Back to phrase") { showCode = false }
                    .font(.headline).frame(minHeight: 44).accessibilityIdentifier("mesh-back-to-phrase")
            } else {
                heading(host.isDemo ? "Try an invitation" : "Invite one device", host.isDemo
                        ? "You’ll play both sides. This demo doesn’t use Bluetooth."
                        : "On the other device, open Mesh and start a private chat with \(host.name).")
                VStack(spacing: 9) {
                    Text("Send this phrase in the private chat").font(.subheadline).foregroundStyle(.secondary)
                    Text(host.phrase).font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .monospacedDigit().textSelection(.enabled).accessibilityIdentifier("mesh-phrase")
                    HStack(spacing: 5) {
                        Image(systemName: "timer")
                        Text(host.expires, style: .timer).monospacedDigit().fixedSize()
                    }.font(.callout).foregroundStyle(.secondary)
                }.multilineTextAlignment(.center).card()
                identity(host.name, address: host.address, caption: host.isDemo
                         ? "With two devices, the guest checks this ID in Mesh first."
                         : "Check this ID in Mesh before sending the phrase.")
                Button { showCode = true } label: {
                    Label("Show verification code", systemImage: "qrcode").frame(minHeight: 44)
                }
                .font(.body.weight(.medium)).foregroundStyle(.primary)
                .accessibilityIdentifier("mesh-show-code")
            }
        case .confirming(let guest):
            heading(guestCheck == .mismatch ? "Check the guest again" : "Allow this guest?", guestInstructions)
            identity(guest.name, address: guest.address, caption: "Names can be the same. Only allow a device you recognize.")
            if host.isDemo {
                detail("lock.shield", "For this session", "This guest can send \(input). Replies go only to \(guest.name). Your chats and tools stay private.")
            } else {
                verification
                detail("lock.shield", "Share \(engine.loadedModel?.displayName ?? "this model")",
                       "This guest can send \(input) and save replies. They can’t open your chats, files or tools.")
            }
        case .hosting(let guest):
            hosting(guest)
        }
    }

    private var input: String { engine.canSeeImages ? "questions, notes and photos" : "questions and notes" }

    private var guestInstructions: String {
        if host.isDemo { return "This is a local test connection." }
        switch guestCheck {
        case .matched: return "You checked the guest’s code. Sharing starts only when you allow this device."
        case .mismatch: return "Make sure you’re looking at the Mesh profile of the person who sent your phrase."
        case .manual, .unavailable:
            return "Ask the guest to open You and the mesh → Your code in Mesh. Compare all eight groups."
        }
    }

    @ViewBuilder private var verification: some View {
        switch guestCheck {
        case .manual:
            if MeshGuestScanner.supported {
                Button { scanningGuest = true } label: {
                    Label("Scan guest code", systemImage: "qrcode.viewfinder").frame(minHeight: 34)
                }
                .buttonStyle(.bordered).foregroundStyle(.primary).accessibilityIdentifier("mesh-scan-guest")
            }
        case .matched:
            Label("Guest ID matches", systemImage: "checkmark.circle.fill")
                .font(.headline).accessibilityIdentifier("mesh-scan-match")
        case .unavailable:
            Label("Camera unavailable. You can still check the ID by hand.", systemImage: "camera")
                .font(.callout).accessibilityIdentifier("mesh-scan-unavailable")
        case .mismatch:
            // Keep the warning next to the only possible actions, even if the
            // person scrolled down or the camera becomes unavailable on retry.
            EmptyView()
        }
    }

    // A model being opened isn't missing. Keep the guest invitation unavailable
    // until Engine has the actual model, including on a cold launch.
    private var preparingModel: Bool {
        engine.readiness.isBusy && engine.readiness.spec?.isDownloadable == true
    }

    @ViewBuilder private var preparation: some View {
        heading("Getting ready to share", "Sharing is off. When the model opens, you can start Bluetooth or try the demo.")
        Group {
            switch engine.readiness {
            case .downloading(let spec, let done, let total):
                let received = ByteCountFormatter.string(fromByteCount: done, countStyle: .file)
                let size = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                ReadinessRow(title: "Downloading \(spec.displayName)",
                             detail: total > 0 && done > 0 ? "\(received) of \(size)" : "Starting download",
                             progress: total > 0 ? min(1, max(0, Double(done) / Double(total))) : nil)
            case .loading(let spec, let progress):
                ReadinessRow(title: "Opening \(spec.displayName)", detail: "Loading on this \(device)",
                             progress: progress > 0 && progress < 1 ? progress : nil)
            case .repairing(let spec):
                ReadinessRow(title: "Repairing \(spec.displayName)", detail: "Fetching support files from Hugging Face", progress: nil)
            default: EmptyView()
            }
        }
        .card().accessibilityIdentifier("mesh-preparing")
    }

    @ViewBuilder private var introduction: some View {
        if preparingModel {
            preparation
        } else if engine.loadedModel?.isDownloadable != true {
            heading("Choose a local model", "Open a downloaded model in Models to let another device ask it questions. Apple Intelligence is for personal chats.")
        } else {
            heading("Your \(device) runs the model", "A friend can ask \(engine.loadedModel?.displayName ?? "your model") in Mesh, even offline.")
            VStack(alignment: .leading, spacing: 18) {
                detail("antenna.radiowaves.left.and.right", "Start with a private phrase", "Nearby devices and relays see a temporary name and ID. Approve one guest to open your program.")
                detail("lock.fill", "Only that guest gets answers", "They can send \(input). Mesh encrypts replies. Your chats, files and tools stay private.")
                detail(UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone", "Keep this screen open",
                       "Sharing uses battery. It ends when you leave, after 10 idle minutes or after an hour.")
            }.card()
            if engine.isGenerating { Text("Wait for the current answer to finish.").font(.callout).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private func hosting(_ guest: NearbyProgram.Guest) -> some View {
        heading(host.isDemo ? "Try a question" : "Sharing with \(guest.name)",
                host.isDemo ? "Your model answers a sample guest on this device. Check the answer before using it." : "In the private chat with \(host.name), they can tap Open program and ask a question.")
        VStack(alignment: .leading, spacing: 16) {
            Label(engine.loadedModel?.displayName ?? "Local model", systemImage: "cpu")
                .font(.headline).accessibilityIdentifier("mesh-running")
            HStack(spacing: 12) {
                if working { ProgressView() }
                else { Image(systemName: status.icon).foregroundStyle(LooplDesign.accent).accessibilityHidden(true) }
                Text(status.label).font(.body.weight(.medium))
            }.accessibilityElement(children: .combine).accessibilityIdentifier("mesh-activity")
            if host.isDemo {
                Divider()
                Text(NearbyProgram.sample).foregroundStyle(.secondary)
                if !host.demoAnswer.isEmpty {
                    MarkdownBody(host.demoAnswer, streaming: working)
                        .reviewTranscriptLinks()
                        .accessibilityIdentifier("mesh-demo-answer").id("demo-response")
                }
            } else {
                LabeledContent("Confirmed replies", value: String(host.delivered))
                if let hops = guest.hops {
                    LabeledContent("Bluetooth", value: hops == 0 ? "Direct" : "\(hops) \(hops == 1 ? "relay" : "relays")")
                }
            }
        }.card()
        if !host.isDemo {
            Toggle("Keep screen awake", isOn: $awake).tint(LooplDesign.accent).card()
            Text("Ends by \(host.expires.formatted(date: .omitted, time: .shortened)) if idle. Locking your \(device) or leaving loopl ends sharing.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            DisclosureGroup("Connected device") {
                identity(guest.name, address: guest.address, caption: "Only this Mesh ID can ask.")
            }
        }
    }

    private var working: Bool {
        switch host.activity { case .streaming, .thinking, .sending: true; default: false }
    }
    private var status: (label: String, icon: String) {
        switch host.activity {
        case .ready: ("Ready for questions", "checkmark.circle")
        case .noteReceived: ("Note saved for the next question", "note.text")
        case .thinking(let photo): (photo ? "Looking at the photo…" : "Thinking…", "cpu")
        case .streaming: ("Writing the answer…", "text.alignleft")
        case .sending: ("Waiting for delivery…", "paperplane")
        case .delivered: ("Answer delivered", "checkmark.circle.fill")
        case .unconfirmed: ("Delivery unconfirmed", "exclamationmark.circle")
        case .repetition: ("Stopped a repeating answer. Try rephrasing the question.", "exclamationmark.circle")
        case .failed: ("Couldn’t answer. Try a shorter question.", "exclamationmark.circle")
        }
    }

    private func reason(_ why: NearbyProgram.End) -> (String, String) {
        switch why {
        case .closed: ("Sharing ended", "Start again for a fresh invitation.")
        case .expired: ("Session expired", "Start again to get a new phrase.")
        case .disconnected: ("Connection lost", "Sharing ended. Move closer and invite your guest again.")
        case .bluetoothOff: ("Bluetooth is off", "Turn on Bluetooth in Settings, then try again.")
        case .denied: ("Allow Bluetooth in Settings", "You can use the demo without Bluetooth.")
        case .unsupported: ("Bluetooth unavailable", "Try the on-device demo instead.")
        case .unavailable: ("Couldn’t start sharing", "Open a downloaded model and try again.")
        }
    }

    private func heading(_ title: String, _ message: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private func identity(_ title: String, address: String, caption: String) -> some View {
        let groups = address.split(separator: " ")
        let lines = [groups.prefix(4), groups.dropFirst(4)].map { $0.joined(separator: " ") }
        return VStack(spacing: 9) {
            Text(title).font(.headline)
            Text(lines.joined(separator: "\n")).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                .accessibilityLabel("Mesh ID " + address.map(String.init).joined(separator: " "))
            Text(caption).font(.footnote).foregroundStyle(.secondary)
        }.multilineTextAlignment(.center).card()
    }

    private func detail(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.headline).foregroundStyle(LooplDesign.accent)
                .frame(width: 25, height: 23).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }

    private var controls: some View {
        VStack(spacing: 8) {
            switch host.phase {
            case .idle, .ended:
                if engine.loadedModel?.isDownloadable == true {
                    primary("Start Bluetooth", "mesh-start") { engine.startNearby(demo: false) }
                        .disabled(!engine.canHost || scene != .active)
                    Button("Try a demo on this device") { engine.startNearby(demo: true) }
                        .foregroundStyle(.primary).font(.body.weight(.medium))
                        .accessibilityIdentifier("mesh-demo").disabled(!engine.canHost)
                        .frame(minHeight: 44)
                } else if !preparingModel {
                    primary("Choose a model", "mesh-choose") {
                        dismiss()
                        NotificationCenter.default.post(name: RootView.openModels, object: nil)
                    }
                }
            case .inviting where host.isDemo && !showCode:
                primary("Send phrase as guest", "mesh-demo-invite") { host.demoStep() }.disabled(!host.demoReady)
            case .confirming(let guest):
                if guestCheck == .mismatch {
                    Label("This code doesn’t match the guest. Scan their Mesh code again or decline.", systemImage: "exclamationmark.triangle")
                        .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("mesh-scan-mismatch")
                    primary("Scan again", "mesh-scan-retry") { scanningGuest = true }
                } else {
                    if !host.isDemo {
                        Text("A model can repeat details from its training. If you trained it on private chats, choose another model.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("mesh-training-reminder")
                    }
                    primary(host.isDemo ? "Allow demo guest" : "Allow this device", "mesh-allow") {
                        guard !scanningGuest, guestCheck != .mismatch else { return }
                        host.allow(guest)
                        LooplDesign.success()
                    }
                }
            case .hosting where host.isDemo:
                let title = working ? "Answering…" : (host.delivered == 0 ? "Ask the model" : "Ask again")
                primary(title, "mesh-demo-ask") { host.demoStep() }
                    .disabled(!host.demoReady || working)
            default: EmptyView()
            }
            if host.isRunning {
                Button(role: .destructive) {
                    host.stop()
                    dismiss()
                } label: {
                    Text(stopTitle).font(.headline).frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.bordered).tint(.red).accessibilityIdentifier("mesh-stop")
            }
        }
    }
    private var stopTitle: String {
        if host.isDemo { return "End demo" }
        switch host.phase {
        case .confirming: return "Decline and stop"
        case .hosting: return "Stop sharing"
        default: return "Cancel invitation"
        }
    }

    private func primary(_ label: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { ActionLabel(title: label) }
            .buttonStyle(.borderedProminent).tint(LooplDesign.accent)
            .controlSize(.large).accessibilityIdentifier(id)
    }

    private struct ActionLabel: View {
        let title: String
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                .foregroundStyle(enabled ? Color.black : Color.primary)
        }
    }
}

private struct MeshVerificationCode: View {
    let payload: String
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none).resizable().scaledToFit()
                    .padding(22).background(.white, in: RoundedRectangle(cornerRadius: 20))
                    .accessibilityElement().accessibilityLabel("Temporary Mesh verification code")
                    .accessibilityIdentifier("mesh-verification-code")
            } else {
                Text("Use the digits on the invitation if the code doesn’t appear.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: 246)
        .task(id: payload) {
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(payload.utf8)
            guard let output = filter.outputImage else { return }
            let pixels = output.transformed(by: .init(scaleX: 10, y: 10))
            image = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(pixels, from: pixels.extent)
        }
    }
}

private extension View {
    func card() -> some View {
        padding(17).frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}
#endif
