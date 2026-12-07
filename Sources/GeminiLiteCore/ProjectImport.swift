import Foundation

public struct SourceFile: Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let content: String
}
public struct ProjectSnapshot: Sendable {
    public let name: String
    public let files: [SourceFile]
    public let omitted: Int
    public func context(selected: Set<String>) -> String {
        files.filter { selected.contains($0.path) }.map { "FILE: \($0.path)\n```\n\($0.content)\n```" }.joined(separator: "\n\n")
    }
}
public enum ProjectImporter {
    public static let ignored: Set<String> = ["node_modules", ".git", ".build", "dist", "build", "out", "vendor", "Pods", ".next", ".venv", "venv", "__pycache__", "coverage", ".swiftpm", ".aws", ".ssh", "DerivedData"]
    public static func isAllowed(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        let name = (parts.last ?? "").lowercased()
        if parts.contains(where: { ignored.contains($0) || $0.hasPrefix(".") }) { return false }
        if ["lock", "pem", "key", "p12", "pfx", "mobileprovision", "keystore"].contains((name as NSString).pathExtension) { return false }
        if ["package-lock.json", "yarn.lock", "pnpm-lock.yaml", "credentials", "credentials.json", "secrets.json", "secrets.yaml", "service-account.json"].contains(name) { return false }
        if name.contains("secret") || name.contains("credential") || name.hasPrefix("id_rsa") { return false }
        let allowed = ["swift", "ts", "tsx", "js", "jsx", "go", "mod", "py", "rs", "java", "kt", "rb", "php", "c", "h", "cpp", "cs", "sql", "prisma", "graphql", "json", "yaml", "yml", "toml", "md", "html", "css", "sh", "tf", "dockerfile"]
        return allowed.contains((name as NSString).pathExtension) || ["dockerfile", "makefile", "procfile"].contains(name)
    }
    public static func scan(_ folder: URL) throws -> ProjectSnapshot {
        let fm = FileManager.default
        let root = folder.resolvingSymlinksInPath().standardizedFileURL
        var candidates: [String] = []
        if fm.fileExists(atPath: root.appendingPathComponent(".git").path) {
            let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            task.arguments = ["-C", root.path, "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
            let output = Pipe(); task.standardOutput = output; task.standardError = FileHandle.nullDevice
            try task.run()
            let data = output.fileHandleForReading.readDataToEndOfFile(); task.waitUntilExit()
            if task.terminationStatus == 0 { candidates = String(decoding: data, as: UTF8.self).split(separator: "\0").map(String.init) }
        } else if let enumerator = fm.enumerator(atPath: root.path) {
            for case let path as String in enumerator {
                let url = root.appendingPathComponent(path)
                let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if values.isSymbolicLink == true || (values.isDirectory == true && (ignored.contains(url.lastPathComponent) || url.lastPathComponent.hasPrefix("."))) { enumerator.skipDescendants(); continue }
                if values.isDirectory != true { candidates.append(path) }
                if candidates.count >= 15_000 { break }
            }
        }
        var files: [SourceFile] = []; var used = 0; var omitted = 0
        for path in Set(candidates).sorted() {
            guard isAllowed(path) else { omitted += 1; continue }
            let url = root.appendingPathComponent(path)
            guard url.resolvingSymlinksInPath().path.hasPrefix(root.path + "/"),
                  let info = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey]), info.isSymbolicLink != true,
                  let size = info.fileSize, size <= 24_000, used + size <= 180_000, files.count < 100,
                  let data = try? Data(contentsOf: url), let content = String(data: data, encoding: .utf8), !content.contains("\0") else { omitted += 1; continue }
            // Conservative common-token check; the user still reviews every included file.
            if content.contains("-----BEGIN") && content.contains("PRIVATE KEY") { omitted += 1; continue }
            files.append(SourceFile(path: path, content: content)); used += data.count
        }
        guard !files.isEmpty else { throw CoreError.emptyProject }
        return ProjectSnapshot(name: root.lastPathComponent, files: files, omitted: omitted)
    }
}
