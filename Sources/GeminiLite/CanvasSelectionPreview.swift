import SwiftUI
import GeminiLiteCore

struct CanvasSelectionPreview: View {
    let selection: CanvasSelection
    let turnID: UUID
    let turns: [ChatTurn]
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: min(208, 100 * image.size.width / max(1, image.size.height)), maxHeight: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel(selection.displayTitle)
            } else {
                Text(verbatim: selection.displayTitle)
                    .font(.ui(size: 12, weight: .medium))
                    .foregroundStyle(Design.muted)
                    .lineLimit(2)
            }
        }
        .task(id: turnID) {
            if let png = selection.previewPNG, let decoded = Self.decode(png) {
                image = decoded
            } else if let index = turns.firstIndex(where: { $0.id == turnID }) {
                // Older messages have selection geometry but no dedicated image.
                // Use the preceding diagram, never the replacement in the reply.
                for turn in turns[..<index].reversed() where turn.role == "assistant" {
                    let diagrams = turn.diagramArtifacts
                    if diagrams.isEmpty { continue }
                    image = diagrams.lazy.compactMap { $0.scene }.compactMap { Self.crop(selection, from: $0) }.first
                    break
                }
            }
        }
    }

    private static func decode(_ png: String) -> NSImage? {
        let prefix = "data:image/png;base64,"
        guard png.hasPrefix(prefix), let data = Data(base64Encoded: String(png.dropFirst(prefix.count))) else { return nil }
        return NSImage(data: data)
    }

    static func crop(_ selection: CanvasSelection, from scene: ExcalidrawScene) -> NSImage? {
        guard let png = scene.previewPNG, let source = decode(png)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let json = try? JSONSerialization.jsonObject(with: Data(scene.json.utf8)) as? [String: Any],
              let elements = json["elements"] as? [[String: Any]] else { return nil }
        var overview = CGRect.null, selected = CGRect.null
        let ids = Set(selection.elementIDs)
        // Match the editor's overview export, which excludes notes and headers.
        for e in elements {
            guard let id = e["id"] as? String, e["isDeleted"] as? Bool != true,
                  let x = e["x"] as? Double, let y = e["y"] as? Double,
                  let w = e["width"] as? Double, let h = e["height"] as? Double else { continue }
            let meta = e["customData"] as? [String: Any]
            let groups = e["groupIds"] as? [String] ?? []
            guard !id.hasPrefix("gemini-note-"), !id.hasPrefix("gemini-task"), !id.hasPrefix("gemini-constraints"),
                  meta?["noteFor"] == nil, !(e["containerId"] as? String ?? "").hasPrefix("gemini-note-"),
                  !groups.contains(where: { ["task-header","constraints-header","provider-header"].contains($0) }) else { continue }
            let bounds = CGRect(x: x, y: y, width: w, height: h)
            overview = overview.union(bounds)
            if ids.contains(id) || ids.contains(meta?["codexNodeID"] as? String ?? "") || ids.contains(meta?["wireframeNodeID"] as? String ?? "") {
                selected = selected.union(bounds)
            }
        }
        guard !selected.isNull, !overview.isEmpty else { return nil }
        if let a = selection.area, a.count == 4 {
            selected = CGRect(x: Double(a[0]), y: Double(a[1]), width: Double(a[2])-Double(a[0]), height: Double(a[3])-Double(a[1]))
        }
        guard !selected.isEmpty else { return nil }
        overview = overview.insetBy(dx: -20, dy: -20)
        let sx = CGFloat(source.width) / overview.width, sy = CGFloat(source.height) / overview.height
        guard abs(sx/sy - 1) < 0.04 else { return nil }
        let rect = CGRect(x: (selected.minX-overview.minX)*sx, y: (selected.minY-overview.minY)*sy,
                          width: selected.width*sx, height: selected.height*sy)
        guard let saved = source.cropping(to: rect.insetBy(dx: -3, dy: -3).integral) else { return nil }
        return NSImage(cgImage: saved, size: .zero)
    }
}
