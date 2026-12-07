import Foundation

public struct ServiceNode: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var service: String
    public var detail: String
    public var x: Double
    public var y: Double
    public init(id: String = UUID().uuidString, title: String, service: String, detail: String = "", x: Double, y: Double) {
        self.id = id; self.title = title; self.service = service; self.detail = detail; self.x = x; self.y = y
    }
}
public struct ServiceEdge: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var source: String
    public var target: String
    public var label: String
    public init(id: String = UUID().uuidString, source: String, target: String, label: String = "") {
        self.id = id; self.source = source; self.target = target; self.label = label
    }
}
public struct DiagramNote: Codable, Equatable, Sendable {
    public var nodeID: String
    public var text: String
}
public struct FlowStep: Codable, Equatable, Sendable {
    public var edgeID: String
    public var explanation: String
    public init(edgeID: String, explanation: String) { self.edgeID = edgeID; self.explanation = explanation }
}
public struct DiagramFlow: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var steps: [FlowStep]
    public init(id: String, title: String, steps: [FlowStep]) { self.id = id; self.title = title; self.steps = steps }
}
public struct Architecture: Codable, Equatable, Sendable {
    public var title: String
    public var nodes: [ServiceNode]
    public var constraints: [String]? = nil
    public var notes: [DiagramNote]? = nil
    public var edges: [ServiceEdge]
    public var flows: [DiagramFlow]? = nil
    public init(title: String = "Untitled architecture", nodes: [ServiceNode] = [], edges: [ServiceEdge] = [], constraints: [String]? = nil, notes: [DiagramNote]? = nil, flows: [DiagramFlow]? = nil) {
        self.title = title; self.nodes = nodes; self.edges = edges; self.constraints = constraints; self.notes = notes; self.flows = flows
    }
    public func validated() throws -> Architecture {
        guard nodes.count <= 60, edges.count <= 120, title.count <= 200 else { throw CoreError.invalidDiagram }
        guard (constraints ?? []).count <= 6, (constraints ?? []).allSatisfy({ $0.count <= 160 }),
              (notes ?? []).count <= 4, (notes ?? []).allSatisfy({ note in note.text.count <= 160 && nodes.contains(where: { node in node.id == note.nodeID }) }) else { throw CoreError.invalidDiagram }
        let ids = Set(nodes.map(\.id))
        guard ids.count == nodes.count, Set(edges.map(\.id)).count == edges.count,
              nodes.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty && $0.title.count <= 100 && $0.service.count <= 100 && $0.detail.count <= 1000 && $0.x.isFinite && $0.y.isFinite && (0...2000).contains($0.x) && (0...1400).contains($0.y) }),
              edges.allSatisfy({ ids.contains($0.source) && ids.contains($0.target) && $0.source != $0.target && $0.label.count <= 160 }) else { throw CoreError.invalidDiagram }
        let paths = flows ?? []
        let edgeIDs = Set(edges.map(\.id))
        guard paths.count <= 8, Set(paths.map(\.id)).count == paths.count,
              paths.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty && $0.title.count <= 100 && !$0.steps.isEmpty && $0.steps.count <= 24 && $0.steps.allSatisfy({ edgeIDs.contains($0.edgeID) && !$0.explanation.isEmpty && $0.explanation.count <= 600 }) }) else { throw CoreError.invalidDiagram }
        return self
    }
    public mutating func removeNode(_ id: String) {
        nodes.removeAll { $0.id == id }; edges.removeAll { $0.source == id || $0.target == id }; notes?.removeAll { $0.nodeID == id }; flows?.removeAll { flow in flow.steps.contains { step in !edges.contains { $0.id == step.edgeID } } }
    }
    public static let example = Architecture(title: "File upload & retrieval", nodes: [
        .init(id: "client", title: "Client", service: "Web / mobile", detail: "Requests a signed upload URL", x: 70, y: 245),
        .init(id: "api", title: "Upload API", service: "API Gateway", detail: "Authenticates requests", x: 350, y: 120),
        .init(id: "compute", title: "Application", service: "EC2", detail: "Validate files and save metadata", x: 640, y: 120),
        .init(id: "storage", title: "Object storage", service: "S3", detail: "Uploaded files", x: 940, y: 120),
        .init(id: "db", title: "Metadata", service: "PostgreSQL", detail: "File owner, key, size, status", x: 640, y: 400),
        .init(id: "cdn", title: "Delivery", service: "CloudFront", detail: "Cache downloads", x: 350, y: 400)
    ], edges: [
        .init(source: "client", target: "api", label: "Upload request"),
        .init(source: "api", target: "compute", label: "Validate"),
        .init(source: "compute", target: "storage", label: "Signed upload"),
        .init(source: "compute", target: "db", label: "Save metadata"),
        .init(source: "storage", target: "cdn", label: "Origin"),
        .init(source: "cdn", target: "client", label: "Download")
    ])
}
public enum CoreError: LocalizedError {
    case emptyResponse, truncatedResponse, blockedResponse, invalidDiagram, invalidResponse, invalidEndpoint, missingConnection, provider(Int), emptyProject
    public var errorDescription: String? {
        switch self {
        case .invalidDiagram: "The model returned an invalid diagram. Your current canvas was kept."
        case .emptyResponse: "Gemini returned an empty reply. Your message was kept; please retry."
        case .truncatedResponse: "The reply was cut off before it finished. Try a shorter request."
        case .blockedResponse: "Gemini couldn't answer this request. Try rephrasing it."
        case .invalidResponse: "The model did not return the expected response. Try another model or retry."
        case .invalidEndpoint: "Use an HTTPS chat-completions endpoint (HTTP is allowed only for localhost)."
        case .missingConnection: "Add your cloud connection in Settings first."
        case .provider(let status): "Cloud request failed (HTTP \(status)). Check your credentials, model, and quota."
        case .emptyProject: "No supported source files were found in this folder."
        }
    }
}
public struct ChatTurn: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var role: String
    public var text: String
    public var diagram: Architecture?
    public var previewPNG: String?
    public var previewStyleVersion: Int?
    public var attachments: [AttachmentLabel]?
    public init(role: String, text: String, diagram: Architecture? = nil) { self.role = role; self.text = text; self.diagram = diagram }
}
public struct ModelReply: Codable, Sendable {
    public var text: String
    public var diagram: Architecture?
    public static func decode(_ content: String) throws -> ModelReply {
        var clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.utf8.count < 500_000 else { throw CoreError.invalidResponse }
        if clean.hasPrefix("```json") || (clean.hasPrefix("```\n{") && clean.hasSuffix("```")) {
            let lines = clean.components(separatedBy: "\n")
            clean = lines.dropFirst().dropLast().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Ordinary prose is a valid chat answer. Never expose malformed JSON as
        // the answer, and keep graph validation strict before opening a canvas.
        if !clean.hasPrefix("{"), !clean.hasPrefix("[") {
            return ModelReply(text: clean, diagram: nil)
        }
        guard let data = clean.data(using: .utf8),
              let reply = try? JSONDecoder().decode(ModelReply.self, from: data),
              !reply.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CoreError.invalidResponse }
        if let diagram = reply.diagram { _ = try diagram.validated() }
        return reply
    }
}
