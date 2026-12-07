import Foundation
import CryptoKit

public struct AttachmentLabel: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var kind: String
    public init(id: String, name: String, kind: String) { self.id = id; self.name = name; self.kind = kind }
}

/// Pending payloads stay in memory; saved conversations contain labels only.
public struct ChatAttachment: Sendable, Identifiable {
    public var id: String { label.id }
    public let label: AttachmentLabel
    public let text: String?
    public let imageData: Data?
    public let mimeType: String?
    public init(name: String, text: String, kind: String = "document") {
        self.label = .init(id: Self.digest(Data(text.utf8)), name: name, kind: kind)
        self.text = text; self.imageData = nil; self.mimeType = nil
    }
    public init(name: String, imageData: Data, mimeType: String) {
        self.label = .init(id: Self.digest(imageData), name: name, kind: "image")
        self.text = nil; self.imageData = imageData; self.mimeType = mimeType
    }
    private static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    public static func validate(_ files: [ChatAttachment]) throws {
        guard files.count <= 6,
              files.reduce(0, { $0 + ($1.imageData?.count ?? 0) }) <= 12_000_000,
              files.reduce(0, { $0 + ($1.text?.utf8.count ?? 0) }) <= 100_000,
              files.allSatisfy({ item in
                  if let data = item.imageData { return !data.isEmpty && ["image/jpeg", "image/png", "image/webp"].contains(item.mimeType ?? "") }
                  return !(item.text ?? "").isEmpty && item.text!.utf8.count <= 40_000
              }) else { throw AttachmentError.limit }
    }
}
public enum AttachmentError: LocalizedError {
    case limit
    public var errorDescription: String? { "Attach up to 6 files, with at most 12 MB of images and 100 KB of extracted text in total (40 KB per document)." }
}
