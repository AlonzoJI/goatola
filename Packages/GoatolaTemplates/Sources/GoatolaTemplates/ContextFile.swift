import AppKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

public enum ContextFileError: Error, Sendable, Hashable {
    case unreadable
    /// Such as a scanned PDF.
    case noText
    case tooLong
}

/// The words in a file Jared picked, such as a rubric or a job description. Only the text is kept.
public struct ContextFile: Sendable, Hashable {
    /// About 40 pages. Every note sends the whole file, so longer ones would cost more than they help.
    public static let mostCharacters = 100_000
    public static let types: [UTType] = [.plainText, .text, .pdf, .rtf, UTType("org.openxmlformats.wordprocessingml.document")]
        .compactMap(\.self)

    public var name: String
    public var text: String

    public init(name: String, text: String) {
        self.name = name
        self.text = text
    }

    public init(reading url: URL) throws(ContextFileError) {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw .unreadable }
        guard size <= 50_000_000 else { throw .tooLong }
        guard let text = Self.words(in: url)?.trimmingCharacters(in: .whitespacesAndNewlines) else { throw .unreadable }
        guard !text.isEmpty else { throw .noText }
        guard text.count <= Self.mostCharacters else { throw .tooLong }
        self.init(name: url.deletingPathExtension().lastPathComponent, text: text)
    }

    private static func words(in url: URL) -> String? {
        func rich(_ type: NSAttributedString.DocumentType) -> String? {
            try? NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil).string
        }
        switch url.pathExtension.lowercased() {
        case "pdf": return PDFDocument(url: url).map { $0.string ?? "" }
        case "rtf": return rich(.rtf)
        case "docx": return rich(.officeOpenXML)
        default:
            guard let data = try? Data(contentsOf: url), !data.contains(0) else { return nil }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
        }
    }
}
