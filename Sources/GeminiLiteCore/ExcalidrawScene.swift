import Foundation

public struct ExcalidrawScene: Codable, Equatable, Sendable {
    public static let currentPreviewStyleVersion = 14
    public let json: String
    public let previewPNG: String?
    public let previewStyleVersion: Int?
    public init(json: String, previewPNG: String? = nil) throws {
        guard let data = json.data(using: .utf8), data.count <= 10_000_000,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let elements = object["elements"] as? [[String: Any]], elements.count <= 1200 else { throw CoreError.invalidDiagram }
        self.json = json
        self.previewStyleVersion = object["renderVersion"] as? Int
        if let previewPNG, previewPNG.hasPrefix("data:image/png;base64,"), previewPNG.utf8.count <= 3_000_000 { self.previewPNG = previewPNG } else { self.previewPNG = nil }
    }
    /// The model receives editable element semantics, never embedded image files.
    public var modelContext: String {
        guard let data = json.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let elements = object["elements"] as? [[String: Any]] else { return "" }
        let keys: Set<String> = ["id", "type", "text", "x", "y", "width", "height", "angle", "fontSize", "fontFamily", "lineHeight", "strokeColor", "backgroundColor", "points", "containerId", "startBinding", "endBinding", "boundElements", "isDeleted", "customData"]
        let selected = elements.filter { ($0["isDeleted"] as? Bool) != true }.map { element in
            element.filter { keys.contains($0.key) }
        }
        guard let context = try? JSONSerialization.data(withJSONObject: selected, options: [.sortedKeys]) else { return "" }
        return String(decoding: context, as: UTF8.self)
    }
}
