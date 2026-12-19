import Foundation
import cmark_gfm

/// Translate text nodes, not Markdown syntax. The original tree owns all links,
/// images and code; the model never supplies markup or navigation destinations.
enum TranslationMarkdown {
    static func segments(in source: String) throws -> [String] {
        try transform(source, translations: nil).segments
    }

    static func html(for source: String, translations: [String]) throws -> String {
        let result = try transform(source, translations: translations)
        guard let html = result.html else { throw TranslationError.invalidDocument }
        return html
    }

    private static func transform(_ source: String, translations: [String]?) throws -> (segments: [String], html: String?) {
        guard source.utf8.count <= TranslationSource.sourceLimit, !source.contains("\0"),
              let root = cmark_parse_document(source, source.utf8.count, CMARK_OPT_DEFAULT) else { throw TranslationError.invalidDocument }
        defer { cmark_node_free(root) }
        guard let iterator = cmark_iter_new(root) else { throw TranslationError.invalidDocument }
        defer { cmark_iter_free(iterator) }
        var segments: [String] = []
        var skipUntilExit: UnsafeMutablePointer<cmark_node>?
        while true {
            let event = cmark_iter_next(iterator)
            if event == CMARK_EVENT_DONE { break }
            guard let node = cmark_iter_get_node(iterator) else { throw TranslationError.invalidDocument }
            if let skipped = skipUntilExit {
                if node == skipped && event == CMARK_EVENT_EXIT { skipUntilExit = nil }
                continue
            }
            guard event == CMARK_EVENT_ENTER else { continue }
            let type = cmark_node_get_type(node)
            if type == CMARK_NODE_IMAGE { skipUntilExit = node; continue }
            if type == CMARK_NODE_LINK, let url = cmark_node_get_url(node) {
                // Don't send autolink destinations as incidental text nodes.
                if let child = cmark_node_first_child(node), cmark_node_next(child) == nil,
                   cmark_node_get_type(child) == CMARK_NODE_TEXT, let label = cmark_node_get_literal(child) {
                    let destination = String(cString: url), text = String(cString: label)
                    if destination == text || destination == "mailto:" + text { skipUntilExit = node }
                }
                continue
            }
            guard type == CMARK_NODE_TEXT, let literal = cmark_node_get_literal(node) else { continue }
            let text = String(cString: literal)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard segments.count < 4096 else { throw TranslationError.invalidDocument }
            if let translations {
                guard translations.indices.contains(segments.count) else { throw TranslationError.invalidDocument }
                let value = translations[segments.count].trimmingCharacters(in: .whitespacesAndNewlines)
                let left = text.prefix(while: { $0.isWhitespace })
                let right = text.reversed().prefix(while: { $0.isWhitespace }).reversed()
                guard !value.isEmpty, !value.contains("\0"),
                      cmark_node_set_literal(node, String(left) + value + String(right)) == 1 else { throw TranslationError.invalidDocument }
            }
            segments.append(text)
        }
        guard let translations else { return (segments, nil) }
        // Default cmark HTML rendering strips raw HTML and escapes every text node.
        guard segments.count == translations.count,
              let output = cmark_render_html(root, CMARK_OPT_DEFAULT, nil) else { throw TranslationError.invalidDocument }
        defer { free(output) }
        return (segments, String(cString: output))
    }
}
