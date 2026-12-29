internal import Foundation

/// Some letters of a code that are colored the same way.
package nonisolated struct Token: Equatable, Sendable {
  package enum Kind: Sendable {
    case plain, comment, keyword, name, string, value
  }
  package fileprivate(set) var text: String
  package let kind: Kind

  package init(text: String, kind: Kind) {
    self.text = text
    self.kind = kind
  }

  /// Reads the spans that highlight.js puts around the letters of a code. Nil when what is
  /// between them isn't that code, so that a color never changes what is shown.
  package static func read(_ html: String, of code: String) -> [Token]? {
    var tokens: [Token] = []
    var kinds: [Kind] = [.plain]
    // By scalars, as a `>` and a mark that belongs on the letter before it are one character.
    var rest = html.unicodeScalars[...]
    while let next = rest.first {
      if next == "<" {
        guard let end = rest.firstIndex(of: ">") else { return nil }
        let tag = String(rest[..<end])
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
        tokens.add(String(letters).unescaped(), as: kinds[kinds.count - 1])
      }
    }
    let isWhole = tokens.lazy.map(\.text).joined().utf8.elementsEqual(code.utf8)
    return isWhole ? tokens : nil
  }
}

extension [Token] {
  /// In pages whose lines, times the letters of the longest, are at most so many. A longer line is
  /// a page alone. The break between two pages is in neither.
  package nonisolated func pages(within most: Int) -> [[Token]] {
    var heights: [Int] = []
    var longest = 0
    let lines = map(\.text).joined()
      .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    for length in lines.map(\.count) {
      longest = Swift.max(longest, length)
      if let height = heights.last, (height + 1) * longest <= most {
        heights[heights.count - 1] += 1
      } else {
        heights.append(1)
        longest = length
      }
    }

    var pages: [[Token]] = [[]]
    var line = 1
    for token in self {
      let text = token.text
      var start = text.startIndex
      for index in text.indices where text[index].isNewline {
        if line < heights[pages.count - 1] {
          line += 1
          continue
        }
        pages[pages.count - 1].append(Token(text: String(text[start..<index]), kind: token.kind))
        pages.append([])
        line = 1
        start = text.index(after: index)
      }
      pages[pages.count - 1].append(Token(text: String(text[start...]), kind: token.kind))
    }
    return pages.map { $0.filter { !$0.text.isEmpty } }
  }

  /// highlight.js may part the `1` of `1️⃣` from the rest of it, and in two colors it isn't drawn
  /// as one. So what belongs to the letter before goes with that.
  fileprivate nonisolated mutating func add(_ text: String, as kind: Token.Kind) {
    var rest = text.unicodeScalars[...]
    if !isEmpty {
      while let next = rest.first, "\(self[count - 1].text.suffix(1))\(next)".count == 1 {
        self[count - 1].text.unicodeScalars.append(next)
        rest.removeFirst()
      }
    }
    if !rest.isEmpty { append(Token(text: String(rest), kind: kind)) }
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

extension String {
  /// The five that highlight.js escapes. `&` comes last, or `&amp;lt;` would become `<`.
  fileprivate nonisolated func unescaped() -> String {
    [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#x27;", "'"), ("&amp;", "&")]
      .reduce(self) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .literal) }
  }
}
