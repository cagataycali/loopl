import ImageIO
import Loopl
import SwiftUI

/// The same transcript can be opened from history or updated while an approval
/// is visible. Consent belongs to this exact resource for one presentation.
enum CardResource: Hashable, Identifiable {
    case image(URL)
    case map(pins: [RenderComponent.Pin], route: [RenderComponent.Coordinate])
    case website(URL)
    var id: Self { self }

    static func webURL(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        return url
    }

    // The two local links on native calendar and reminder result controls.
    // Generated Markdown can't provide either (see MarkdownBody.inline).
    static func isAgendaLink(_ url: URL) -> Bool {
        let value = url.absoluteString
        if value == "x-apple-reminderkit://" || value == "calshow:" { return true }
        guard value.hasPrefix("calshow:") else { return false }
        return Int(value.dropFirst("calshow:".count)) != nil
    }

    var title: String {
        switch self {
        case .image: "Load this picture?"
        case .map: "Show this map?"
        case .website: "Open this link?"
        }
    }

    var button: String {
        switch self {
        case .image: "Load picture"
        case .map: "Show map"
        case .website: "Open link"
        }
    }

    var recipient: String {
        switch self {
        case .image(let u), .website(let u): u.host(percentEncoded: true) ?? u.absoluteString
        case .map: "Apple Maps"
        }
    }

    var disclosure: String {
        switch self {
        case .image:
            "This site will receive the full picture address and your IP address to load the image. The address can include details from the conversation."
        case .map:
            "Apple Maps can receive the map area and your IP address to load the preview. If you then open Maps, Apple Maps can also receive the selected coordinates and pin names."
        case .website:
            "The site or its app can receive the full address and your IP address. The link can contain conversation details. Check the address and open only links you trust."
        }
    }

    var data: String {
        switch self {
        case .image(let url), .website(let url): url.absoluteString
        case .map(let pins, let route):
            (pins.map { "\($0.label ?? "Pin")\n\($0.lat), \($0.lon)" }
            + route.map { "Route point\n\($0.lat), \($0.lon)" }).joined(separator: "\n\n")
        }
    }
}

public extension View {
    /// Review a model's link destination before passing it to a browser or app.
    func reviewTranscriptLinks() -> some View { modifier(TranscriptLinks()) }
}

private struct TranscriptLinks: ViewModifier {
    @Environment(\.openURL) private var external
    @Environment(\.looplStaticRender) private var staticRender
    @State private var pending: CardResource?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                guard !staticRender else { return .discarded }
                if CardResource.isAgendaLink(url) { return .systemAction }
                guard let destination = CardResource.webURL(url.absoluteString) else { return .discarded }
                pending = .website(destination)
                return .handled
            })
            .sheet(item: $pending) { request in
                CardNetworkReview(resource: request) {
                    guard !staticRender, !NetworkPolicy.isOffline, case .website(let url) = request else { return }
                    external(url)
                }
            }
            .onDisappear { pending = nil }
    }
}

struct CardNetworkReview: View {
    let resource: CardResource
    let onAllow: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(NetworkPolicy.offlineKey) private var offline = false

    var body: some View {
        NavigationStack {
            List {
                Section("Recipient") {
                    Text(verbatim: resource.recipient).font(.headline)
                    Text(resource.disclosure).font(.callout)
                }
                Section("Review the data") {
                    Text(verbatim: resource.data).font(.footnote.monospaced())
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("card-review-data")
                }
            }
            .navigationTitle(resource.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard !offline, !NetworkPolicy.isOffline else { return }
                    dismiss()
                    onAllow()
                } label: {
                    Text(offline ? "Offline mode is on" : resource.button)
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.borderedProminent).disabled(offline)
                .accessibilityIdentifier("card-review-allow")
                .padding().background(.bar)
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 400)
        #endif
    }
}

/// No MapKit view or external image request exists until the user chooses
/// to load it. Leaving the card or entering offline mode clears that choice.
struct ReviewedCard<Content: View>: View {
    let resource: CardResource
    let label: String
    let identifier: String
    @ViewBuilder let content: () -> Content
    @State private var reviewing: CardResource?
    @State private var allowed: CardResource?
    @AppStorage(NetworkPolicy.offlineKey) private var offline = false
    @Environment(\.looplStaticRender) private var staticRender

    private var isMap: Bool {
        if case .map = resource { return true }
        return false
    }

    var body: some View {
        Group {
            if !staticRender, !offline, allowed == resource {
                content()
            } else {
                Button {
                    guard !NetworkPolicy.isOffline else { return }
                    reviewing = resource
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isMap ? "map" : "photo").font(.title2)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(isMap ? "Review map" : "Review picture").font(.callout.weight(.semibold))
                            Text(offline ? "Offline mode is on" : resource.recipient)
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .padding(14).frame(maxWidth: .infinity, minHeight: 78)
                    .background(LooplDesign.controlFill, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(staticRender || offline)
                .accessibilityIdentifier(identifier)
                .accessibilityLabel(label)
                .accessibilityHint(offline ? "Offline mode is on" : "Review what will be sent to \(resource.recipient)")
            }
        }
        .sheet(item: $reviewing) { request in
            CardNetworkReview(resource: request) {
                guard resource == request, !staticRender, !NetworkPolicy.isOffline else { return }
                allowed = request
            }
        }
        .onChange(of: resource) { reviewing = nil; allowed = nil }
        .onChange(of: offline) { reviewing = nil; allowed = nil }
        .onDisappear { reviewing = nil; allowed = nil }
    }
}

struct ApprovedImage: View {
    let url: URL
    let label: String
    @State private var picture: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let picture {
                Image(picture, scale: 1, label: Text(label)).resizable().scaledToFit()
            } else if failed {
                Label("Couldn’t load this picture", systemImage: "photo.badge.exclamationmark")
                    .font(.footnote).foregroundStyle(.secondary).padding(12)
            } else {
                ProgressView().padding(24)
            }
        }
        .frame(maxWidth: .infinity).frame(maxHeight: 320)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: url) {
            do { picture = try await Self.load(url) }
            catch { if !Task.isCancelled { failed = true } }
        }
    }

    nonisolated static func load(_ url: URL) async throws -> CGImage {
        guard !NetworkPolicy.isOffline else { throw URLError(.notConnectedToInternet) }
        guard CardResource.webURL(url.absoluteString) == url else {
            throw URLError(.unsupportedURL)
        }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (stream, response) = try await HttpTool.webSession.bytes(for: request, delegate: NetworkPolicy.NoRedirect())
        defer { stream.task.cancel() }
        let limit = 4 * 1024 * 1024
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              response.url == url, response.mimeType?.hasPrefix("image/") == true,
              response.expectedContentLength <= limit else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in stream {
            if data.count.isMultiple(of: 16384) {
                try Task.checkCancellation()
                guard !NetworkPolicy.isOffline else { throw URLError(.notConnectedToInternet) }
            }
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 1440] as CFDictionary
        guard !NetworkPolicy.isOffline, let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw URLError(.cannotDecodeContentData)
        }
        return image
    }
}
