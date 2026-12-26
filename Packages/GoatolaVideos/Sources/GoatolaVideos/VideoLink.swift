import Foundation

public enum VideoLink {
    /// The 11-character ID in a YouTube link or on its own. Nil when the text is anything else.
    /// Ignores extra parameters such as `t`, `si` and `list`.
    public static func videoID(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isVideoID(text) { return text }
        let hasScheme = text.prefixMatch(of: /[A-Za-z][A-Za-z0-9+.\-]*:\/\//) != nil
        guard let link = URLComponents(string: hasScheme ? text : "https://" + text),
            let id = id(in: link), isVideoID(id)
        else { return nil }
        return id
    }

    /// Only for a whole link. An ID on its own looks like any 11-letter word, so never take one from the clipboard.
    public static func isLink(_ text: String) -> Bool { text.contains("/") && videoID(in: text) != nil }

    private static let watchHosts: Set = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtube-nocookie.com",
        "www.youtube-nocookie.com",
    ]
    /// The ID is the next part of the path, as in `/shorts/<id>`.
    private static let pathsBeforeID: Set = ["shorts", "embed", "live", "v", "e"]

    private static func id(in link: URLComponents) -> String? {
        guard let scheme = link.scheme?.lowercased(), ["https", "http"].contains(scheme),
            let host = link.host?.lowercased()
        else { return nil }
        let path = link.path.split(separator: "/").map(String.init)
        if host == "youtu.be" || host == "www.youtu.be" { return path.first }
        guard watchHosts.contains(host), let first = path.first else { return nil }
        if first == "watch" { return link.queryItems?.first { $0.name == "v" }?.value }
        return pathsBeforeID.contains(first) ? path.dropFirst().first : nil
    }

    private static func isVideoID(_ text: String) -> Bool { text.wholeMatch(of: /[A-Za-z0-9_\-]{11}/) != nil }
}
