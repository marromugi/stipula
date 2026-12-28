/// Some letters of a code that are colored the same way.
package nonisolated struct Token: Equatable, Sendable {
  package enum Kind: Sendable {
    case plain, comment, keyword, name, string, value
  }
  package let text: String
  package let kind: Kind

  /// Reads the spans that highlight.js puts around the letters of a code. Nil when what is
  /// between them isn't that code, so that a color never changes what is shown.
  package static func read(_ html: String, of code: String) -> [Token]? {
    var tokens: [Token] = []
    var kinds: [Kind] = [.plain]
    var rest = html[...]
    while let next = rest.first {
      if next == "<" {
        guard let end = rest.firstIndex(of: ">") else { return nil }
        let tag = rest[..<end]
        rest = rest[rest.index(after: end)...]
        if tag == "</span" {
          guard kinds.count > 1 else { return nil }
          kinds.removeLast()
        } else {
          guard let name = tag.firstMatch(of: /^<span class="([^"]*)"$/)?.1 else { return nil }
          kinds.append(Kind(scope: name) ?? kinds[kinds.count - 1])
        }
      } else {
        let letters = rest.prefix { $0 != "<" }
        rest = rest[letters.endIndex...]
        tokens.append(Token(text: letters.unescaped(), kind: kinds[kinds.count - 1]))
      }
    }
    let isWhole = tokens.lazy.map(\.text).joined().utf8.elementsEqual(code.utf8)
    return isWhole ? tokens : nil
  }
}

extension Token.Kind {
  /// Nil for a scope that has no color of its own, and so has that of what it is in.
  fileprivate nonisolated init?(scope: Substring) {
    switch scope.split(separator: " ").first?.trimmingPrefix("hljs-") {
    case "comment", "quote", "meta": self = .comment
    case "keyword", "selector-tag", "name", "deletion": self = .keyword
    case "title", "section", "type", "built_in", "attr", "attribute", "selector-class",
      "selector-id":
      self = .name
    case "string", "regexp", "char", "addition", "code": self = .string
    case "number", "literal", "symbol", "bullet", "link", "variable", "template-variable":
      self = .value
    case "subst": self = .plain
    default: return nil
    }
  }
}

extension Substring {
  /// The five that highlight.js escapes. `&` comes last, or `&amp;lt;` would become `<`.
  fileprivate nonisolated func unescaped() -> String {
    String(self).replacing("&lt;", with: "<").replacing("&gt;", with: ">")
      .replacing("&quot;", with: "\"").replacing("&#x27;", with: "'").replacing("&amp;", with: "&")
  }
}
