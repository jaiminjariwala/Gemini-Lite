import AppKit
import PDFKit
import UniformTypeIdentifiers
import GeminiLiteCore

struct AttachmentImporter {
    static func load(_ url: URL) throws -> ChatAttachment {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isPackageKey])
        guard values.isRegularFile == true || values.isPackage == true else { throw ImportError.message("Choose a file or a project folder.") }
        if (values.fileSize ?? 0) > 20_000_000 { return reference(url, bytes: values.fileSize ?? 0, reason: "This file is too large for inline analysis; its contents have not been read.") }
        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        if UTType(filenameExtension: ext)?.conforms(to: .image) == true, let image = NSImage(contentsOf: url) {
            let size = image.size
            guard size.width > 0, size.height > 0 else { throw ImportError.message("Invalid image: \(name).") }
            let scale = min(1, 2048 / max(size.width, size.height))
            let width = max(1, Int(size.width * scale)), height = max(1, Int(size.height * scale))
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let graphics = NSGraphicsContext(bitmapImageRep: rep) else { throw ImportError.message("Could not prepare \(name).") }
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = graphics
            NSColor.white.setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
            image.draw(in: NSRect(x: 0, y: 0, width: width, height: height), from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else { throw ImportError.message("Could not prepare \(name).") }
            return .init(name: name, imageData: data, mimeType: "image/jpeg")
        }
        var text = ""
        if ["pages", "key", "numbers"].contains(ext) {
            do { text = try appleDocumentText(url) }
            catch { return reference(url, bytes: values.fileSize ?? 0, reason: "The document is attached, but conversion was unavailable. Its contents have not been read. Open it in its native app and export a PDF for analysis.") }
        } else if ext == "pdf" {
            guard let document = PDFDocument(url: url), !document.isLocked else { return reference(url, bytes: values.fileSize ?? 0, reason: "This PDF is locked or unreadable; its contents have not been read.") }
            text = pdfText(document)
        } else if ["doc", "docx", "rtf", "odt"].contains(ext) {
            let format: NSAttributedString.DocumentType = ext == "docx" ? .officeOpenXML : ext == "doc" ? .docFormat : ext == "odt" ? .openDocument : .rtf
            text = (try? NSAttributedString(url: url, options: [.documentType: format], documentAttributes: nil).string) ?? ""
        } else if values.isRegularFile == true {
            let data = try Data(contentsOf: url)
            if data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) {
                text = String(data: data, encoding: .utf16) ?? ""
            } else if !data.prefix(8192).contains(0) {
                text = String(data: data, encoding: .utf8) ?? ""
            }
            // Keep binary/archive/media files as references rather than falsely
            // telling the model it received their contents.
            let controls = text.unicodeScalars.filter { CharacterSet.controlCharacters.contains($0) && !CharacterSet.whitespacesAndNewlines.contains($0) }.count
            if controls > max(2, text.count / 100) { text = "" }
        }
        if text.contains("PRIVATE KEY-----") {
            return reference(url, bytes: values.fileSize ?? 0, reason: "Private-key contents were withheld. Only attachment metadata is available.")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return reference(url, bytes: values.fileSize ?? 0, reason: "This format is attached as a reference. Its contents are not readable by this connection. Do not infer or claim to have inspected them.")
        }
        if text.utf8.count > 39_000 {
            text = String(decoding: text.utf8.prefix(38_000), as: UTF8.self) + "\n[Excerpt: remaining content omitted to fit message context.]"
        }
        return .init(name: name, text: text)
    }
    private static func reference(_ url: URL, bytes: Int, reason: String) -> ChatAttachment {
        .init(name: url.lastPathComponent, text: "Attachment: \(url.lastPathComponent)\nSize: \(bytes) bytes\n\(reason)", kind: "reference")
    }
    private static func pdfText(_ document: PDFDocument) -> String {
        var text = ""
        for index in 0..<min(document.pageCount, 100) {
            if let page = document.page(at: index)?.string { text += "\nPage \(index + 1)\n" + page }
            if text.utf8.count > 40_000 { break }
        }
        return text
    }
    private static func appleDocumentText(_ url: URL) throws -> String {
        let app = url.pathExtension.lowercased() == "pages" ? "Pages" : url.pathExtension.lowercased() == "key" ? "Keynote" : "Numbers"
        let bundle = app == "Pages" ? "com.apple.iWork.Pages" : app == "Keynote" ? "com.apple.iWork.Keynote" : "com.apple.iWork.Numbers"
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) != nil else { throw ImportError.message("\(app) is needed to read this document.") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CodexLite-Document-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appendingPathComponent("document.pdf")
        // Paths are argv values, never interpolated into executable script.
        // Preserve any document the user already has open and never save edits.
        let script = """
        on run argv
            set sourceFile to (POSIX file (item 1 of argv)) as alias
            set destinationFile to POSIX file (item 2 of argv)
            tell application "\(app)"
                set wasOpen to false
                set targetDocument to missing value
                repeat with existingDocument in documents
                    try
                        if (file of existingDocument as alias) is sourceFile then
                            set targetDocument to existingDocument
                            set wasOpen to true
                            exit repeat
                        end if
                    end try
                end repeat
                if targetDocument is missing value then set targetDocument to open sourceFile
                try
                    export targetDocument to destinationFile as PDF
                on error messageText
                    if not wasOpen then close targetDocument saving no
                    error messageText
                end try
                if not wasOpen then close targetDocument saving no
            end tell
        end run
        """
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script, url.path, pdf.path]
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run()
        let deadline = Date().addingTimeInterval(90)
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        if process.isRunning { process.terminate(); throw ImportError.message("Document conversion timed out.") }
        guard process.terminationStatus == 0, let document = PDFDocument(url: pdf) else { throw ImportError.message("Could not convert the document.") }
        return pdfText(document)
    }
    enum ImportError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
    }
}
