import BluetoothMessaging
import Foundation
import ImageIO
import Loopl
import UniformTypeIdentifiers

/// The private agent envelope shared by Mesh on iPhone, Android and Watch via iPhone.
/// Radio hops do not add entries to the application-level path.
enum ProgramPacket {
    static let mime = "application/x-btm-agent+json"
    static let limit = 16_384
    static let photoLimit = 10_240

    struct Announcement: Encodable {
        let v = 1
        let name: String
        let does = "Runs offline on the host’s device. Only the approved guest can ask. Each question starts fresh. A note applies to the next question only. Check important details."
        let camera: String?
    }

    struct Request: Decodable {
        let v: Int
        let id, type, text: String
        let path: [String]
        let stream: Bool?
        let live: String?
        let jpeg: String?

        static func read(_ data: Data, from peer: PeerID) -> Self? {
            guard data.count <= limit,
                  let r = try? JSONDecoder().decode(Self.self, from: data),
                  r.v == 1, r.type == "ask" || r.type == "tell",
                  r.id.utf8.count == 16, r.id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                  r.path.last == peer.hex,
                  r.path.allSatisfy({ $0.utf8.count == 32 && PeerID($0)?.hex == $0 })
            else { return nil }
            return r
        }

        var wantsLiveText: Bool { stream == true && live == "text-v1" }

        func image(allowed: Bool) throws -> [ImageBlock] {
            guard let jpeg else { return [] }
            guard allowed, type == "ask", path.count == 1,
                  let bytes = Data(base64Encoded: jpeg), (1...photoLimit).contains(bytes.count),
                  let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
                  CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = props[kCGImagePropertyPixelWidth] as? Int, (1...2048).contains(w),
                  let h = props[kCGImagePropertyPixelHeight] as? Int, (1...2048).contains(h)
            else { throw Failure.photo }

            // Re-render a single small, upright frame. No file path, URL, EXIF or device identifier enters the model.
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 512, kCGImageSourceShouldCacheImmediately: true
            ]
            let result = NSMutableData()
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
                  let dest = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw Failure.photo }
            CGImageDestinationAddImage(dest, frame, nil)
            guard CGImageDestinationFinalize(dest) else { throw Failure.photo }
            return [ImageBlock(data: result as Data, mime: "image/jpeg", width: frame.width, height: frame.height)]
        }
    }

    enum Failure: String, Error { case busy, loop, photo, tooLong = "too long", failed, repetition }

    private struct Reply: Encodable {
        let v = 1
        let type, id: String
        let path: [String]
        let text: String
        let seq: Int?
    }

    static func reply(_ type: String, id: String, host: PeerID, text: String, seq: Int? = nil) throws -> Data {
        let reply = Reply(type: type, id: id, path: [host.hex], text: text, seq: seq)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let data = try encoder.encode(reply)
        guard data.count <= limit else { throw Failure.tooLong }
        return data
    }

    /// text-v1 carries a sliding UTF-8 window. A new packet can cover a missed
    /// fragment. The full snapshots repair longer gaps and the final is reliable.
    static func preview(_ text: String, id: String, sequence: UInt16) -> StreamPacket? {
        guard let number = UInt16(id.suffix(4), radix: 16), !text.isEmpty, text.utf8.count <= limit else { return nil }
        let tail = text.utf8.suffix(StreamPacket.maxData - 22).drop(while: { $0 & 0xc0 == 0x80 })
        let offset = text.utf8.count - tail.count
        var data = Data((id + String(format: ":%04x:", offset)).utf8)
        data.append(contentsOf: tail)
        return StreamPacket(codec: .text, flags: sequence == 0 ? .start : [], stream: number, sequence: sequence, data: data)
    }

    /// The in-memory guest displays the same sliding windows as a Mesh phone.
    /// Ignore a gap or a conflicting overlap until a full snapshot arrives.
    static func append(_ packet: StreamPacket, id: String, to text: String) -> String? {
        let bytes = packet.data
        guard packet.codec == .text, packet.stream == UInt16(id.suffix(4), radix: 16),
              (23...StreamPacket.maxData).contains(bytes.count), bytes.starts(with: (id + ":").utf8),
              bytes.dropFirst(21).first == 58,
              let offset = Int(String(decoding: bytes.dropFirst(17).prefix(4), as: UTF8.self), radix: 16),
              offset >= 0, offset <= text.utf8.count else { return nil }
        let tail = bytes.dropFirst(22), overlap = text.utf8.count - offset
        guard overlap < tail.count, offset + tail.count <= limit,
              tail.starts(with: text.utf8.dropFirst(offset)),
              let added = String(data: tail.dropFirst(overlap), encoding: .utf8) else { return nil }
        return text + added
    }
}
