import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Keep examples, lists, tables and mathematical notation in a Typora HTML block.
/// No WebView, script evaluation, credentials, or arbitrary HTML attributes.
enum Statement {
    static func request(_ p: Problem, language: Language) throws -> URLRequest {
        let cn = language == .zh
        let base = cn ? "https://leetcode.cn" : "https://leetcode.com"
        var req = URLRequest(url: URL(string: base + "/graphql/")!, timeoutInterval: 12)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(base, forHTTPHeaderField: "Origin")
        req.setValue(base + "/problems/\(p.slug)/", forHTTPHeaderField: "Referer")
        let field = cn ? "translatedContent" : "content"
        let query = "query problemText($slug: String!) { question(titleSlug: $slug) { titleSlug \(field) } }"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["query":query, "variables":["slug":p.slug]])
        return req
    }
    static func decode(_ bytes: Data, slug: String, language: Language) throws -> String? {
        typealias Object = [String:Any]
        let json = try JSONSerialization.jsonObject(with: bytes) as? Object
        let field = language == .zh ? "translatedContent" : "content"
        guard let data = json?["data"] as? Object, let question = data["question"] as? Object,
              question["titleSlug"] as? String == slug, let html = question[field] as? String else { return nil }
        return sanitize(html)
    }
    static func fetch(_ p: Problem, _ language: Language) async throws -> String? {
        for lang in language == .zh ? [Language.zh, .en] : [.en] {
            try Task.checkCancellation()
            do {
                let bytes = try await LeetCode.send(request(p, language: lang))
                if let result = try decode(bytes, slug: p.slug, language: lang) { return result }
            } catch {
                try Task.checkCancellation()
                if lang == .en { throw error }
            }
        }
        return nil
    }

    private static let tags: Set<String> = ["p","pre","code","strong","b","em","i","ul","ol","li","sup","sub",
        "blockquote","table","thead","tbody","tr","td","th","h1","h2","h3","h4","h5","h6","u","s","del","br","hr"]
    private static let markup = try! NSRegularExpression(pattern: #"(?is)<(/?)([a-z][a-z0-9]*)\b([^<>]*)>"#)
    private static let attr = try! NSRegularExpression(pattern: #"(?i)(?:^|\s)(src|href)\s*=\s*["']([^"'<> ]+)["']"#)
    private static func address(_ raw: String, image: Bool) -> String? {
        let str = raw as NSString
        guard let m = attr.firstMatch(in: raw, range: NSRange(location: 0, length: str.length)),
              str.substring(with: m.range(at:1)).lowercased() == (image ? "src" : "href") else { return nil }
        let value = str.substring(with: m.range(at: 2)).replacingOccurrences(of: "&amp;", with: "&")
        guard let url = URL(string: value, relativeTo: URL(string:"https://leetcode.com/"))?.absoluteURL,
              url.scheme == "https", let host = url.host?.lowercased(), url.user == nil, url.password == nil,
              ["leetcode.com","leetcode.cn","leetcode.com.cn","leetcode-cn.com","leetcode-images.s3.amazonaws.com"]
                .contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        return url.absoluteString.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
    }
    static func sanitize(_ html: String) -> String? {
        guard html.utf8.count <= 1_000_000 else { return nil }
        let stripped = html.replacingOccurrences(of: #"(?is)<!--.*?-->|<(script|style|iframe|object|svg)\b[^>]*>.*?</\1\s*>"#,
            with: "", options: .regularExpression)
        let raw = stripped as NSString
        var body = ""
        var end = 0
        func appendText(_ value: String) {
            body += value.replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        for m in markup.matches(in: stripped, range: NSRange(location: 0, length: raw.length)) {
            appendText(raw.substring(with: NSRange(location: end, length: m.range.location - end)))
            end = NSMaxRange(m.range)
            let name = raw.substring(with: m.range(at:2)).lowercased()
            let closing = m.range(at:1).length > 0
            let attrs = raw.substring(with: m.range(at:3))
            if tags.contains(name) {
                body += closing ? "</\(name)>" : "<\(name)>"
            } else if name == "img", !closing, let src = address(attrs, image: true) {
                body += "<img src=\"\(src)\" alt=\"LeetCode\" />"
            } else if name == "a" {
                if closing { body += "</a>" }
                else if let href = address(attrs, image: false) { body += "<a href=\"\(href)\">" }
                else { body += "<a>" }
            }
        }
        appendText(raw.substring(from: end))
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        // Keep the block together even with blank lines inside a preformatted example.
        body = body.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
            .replacingOccurrences(of:"\n", with:"&#10;")
        return "<div>\(body)</div>"
    }
}
