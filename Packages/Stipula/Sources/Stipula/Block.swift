package import Foundation
import Markdown

/// A part of a text written in Markdown, as a screen shows it.
package nonisolated indirect enum Block: Equatable, Sendable {
  case heading(level: Int, [Piece])
  case paragraph([Piece])
  case list([Item])
  case quote([Block])
  /// Shown letter by letter: code, and a table. Only code whose fence says it has a language.
  case code(String, language: String? = nil)
  case rule

  package struct Item: Equatable, Sendable {
    package enum Mark: Equatable, Sendable {
      case bullet
      case number(Int)
      case box(isChecked: Bool)
    }
    package let mark: Mark
    package let blocks: [Block]
  }

  /// Lines stay where they were broken, so that a text that isn't Markdown reads as it was written.
  package static func read(_ text: String) -> [Block] {
    let lines = text.split(omittingEmptySubsequences: false) { ["\n", "\r", "\r\n"].contains($0) }
    guard lines.allSatisfy({ $0.nesting <= 30 }) else { return [.paragraph([Piece(text: text)])] }
    // Otherwise quotes and dashes are changed to others.
    let document = Document(parsing: text.markedForReading(), options: .disableSmartOpts)
    return Reader(lines: lines).blocks(in: document, depth: 0)
  }

  /// The first line of a text without its marks, to stand under a title.
  package static func firstLine(of text: String) -> String? {
    firstPieces(of: text)?.map(\.text).joined()
  }
  /// The same line, with where its links lead.
  package static func firstPieces(of text: String) -> [Piece]? {
    // A list asks for many at once, and what comes later never matters.
    let blocks = read(String(text.prefix(1000)))
    // A heading only says what kind of words come under it.
    let words = blocks.filter { if case .heading = $0 { false } else { true } }
    return words.lazy.compactMap(\.firstLine).first ?? blocks.lazy.compactMap(\.firstLine).first
  }
  private var firstLine: [Piece]? {
    switch self {
    case .heading(_, let pieces), .paragraph(let pieces): pieces.firstLine
    case .list(let items): items.lazy.flatMap(\.blocks).compactMap(\.firstLine).first
    case .quote(let blocks): blocks.lazy.compactMap(\.firstLine).first
    case .code, .rule: nil
    }
  }
}

/// Some letters that are set the same way.
package nonisolated struct Piece: Equatable, Sendable {
  package struct Style: OptionSet, Hashable, Sendable {
    package let rawValue: Int
    package init(rawValue: Int) { self.rawValue = rawValue }
    package static let bold = Style(rawValue: 1)
    package static let italic = Style(rawValue: 2)
    package static let struck = Style(rawValue: 4)
    package static let code = Style(rawValue: 8)
  }
  package var text: String
  package var style: Style = []
  package var link: URL?

  package init(text: String, style: Style = [], link: URL? = nil) {
    self.text = text
    self.style = style
    self.link = link
  }
}

extension [Piece] {
  fileprivate nonisolated var firstLine: [Piece]? {
    var line: [Piece] = []
    for piece in self {
      let parts = piece.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      for (index, part) in parts.enumerated() {
        if index > 0 && !line.isEmpty { return line }
        if part.isEmpty { continue }
        line.append(Piece(text: String(part), style: piece.style, link: piece.link))
      }
    }
    return line.isEmpty ? nil : line
  }
}

private nonisolated struct Reader {
  /// Deeper than anyone writes. What is in there is shown as it is written.
  static let deepest = 8

  let lines: [Substring]

  func blocks(in parent: any Markup, depth: Int) -> [Block] {
    parent.children.map { block($0, depth: depth) }
  }

  private func block(_ markup: any Markup, depth: Int) -> Block {
    guard depth < Self.deepest else { return .paragraph([Piece(text: source(of: markup))]) }
    switch markup {
    case let heading as Heading: return .heading(level: heading.level, inlines(in: heading))
    case let paragraph as Paragraph: return .paragraph(inlines(in: paragraph))
    case let list as UnorderedList:
      return .list(list.listItems.map { item($0, or: .bullet, depth: depth) })
    case let list as OrderedList:
      return .list(
        zip(Int(list.startIndex)..., list.listItems).map { number, listed in
          item(listed, or: .number(number), depth: depth)
        })
    case let quote as BlockQuote: return .quote(blocks(in: quote, depth: depth + 1))
    case let code as CodeBlock:
      // Words right after the fence are no part of the code, and with no code they are all there is.
      if code.code.isEmpty { return .code(source(of: markup)) }
      return .code(
        code.code.asWritten().trimmingSuffix(while: \.isNewline),
        language: code.language?.asWritten().languageOfFence())
    case is ThematicBreak: return .rule
    case is Table: return .code(source(of: markup))
    default: return .paragraph([Piece(text: source(of: markup))])
    }
  }

  private func item(_ item: ListItem, or mark: Block.Item.Mark, depth: Int) -> Block.Item {
    .init(
      mark: item.checkbox.map { .box(isChecked: $0 == .checked) } ?? mark,
      blocks: blocks(in: item, depth: depth + 1))
  }

  private func source(of markup: any Markup) -> String {
    guard let range = markup.range else { return markup.format().asWritten() }
    let last = min(range.upperBound.line, lines.count)
    // What stands before it is the mark of the list or quote that it is in.
    let before = range.lowerBound.column - 1
    let first = String(
      decoding: lines[range.lowerBound.line - 1].utf8.dropFirst(before), as: UTF8.self)
    let others = lines[range.lowerBound.line..<max(last, range.lowerBound.line)].map { line in
      String(line.dropFirst(min(before, line.prefix { $0 == " " }.count)))
    }
    return ([first] + others).joined(separator: "\n").trimmingSuffix(while: \.isNewline)
  }

  private func inlines(in parent: any Markup) -> [Piece] {
    parent.children.flatMap { inline($0, []) }.filter { !$0.text.isEmpty }
  }

  private func inline(_ markup: any Markup, _ style: Piece.Style) -> [Piece] {
    func all(_ added: Piece.Style = []) -> [Piece] {
      markup.children.flatMap { inline($0, style.union(added)) }
    }
    func plain(_ text: String) -> [Piece] {
      [Piece(text: text.asWritten(), style: style)]
    }
    switch markup {
    case let text as Text: return text.string.asWritten().leadingToAddresses(style)
    case let code as InlineCode:
      return [Piece(text: code.code.asWritten(), style: style.union(.code))]
    case is SoftBreak, is LineBreak: return plain("\n")
    case is Strong: return all(.bold)
    case is Emphasis: return all(.italic)
    case is Strikethrough: return all(.struck)
    case let link as Link: return leading(all(), to: link.destination)
    case let image as Image: return leading(all(), to: image.source)
    case let html as InlineHTML: return plain(html.rawHTML)
    default: return plain(markup.format())
    }
  }

  /// Only the web is opened. Any other address is written out, as nothing else would show it.
  private func leading(_ label: [Piece], to address: String?) -> [Piece] {
    guard let address = address?.asWritten(), !address.isEmpty else { return label }
    let shown = label.isEmpty ? [Piece(text: address)] : label
    if let url = URL(string: address), ["https", "http"].contains(url.scheme?.lowercased()) {
      return shown.map { Piece(text: $0.text, style: $0.style, link: url) }
    }
    return shown.map(\.text).joined() == address ? shown : shown + [Piece(text: " (\(address))")]
  }
}

extension String {
  /// An address of the web written out leads there. It ends before Japanese, which has no space there.
  fileprivate nonisolated func leadingToAddresses(_ style: Piece.Style) -> [Piece] {
    var pieces: [Piece] = []
    var from = startIndex
    for match in matches(of: #/https?://[A-Za-z0-9\-._~:/?#@!$&'()*+,;=%]+/#.ignoresCase()) {
      let address = self[match.range].withoutEndOfSentence()
      guard let url = URL(string: String(address)), url.host()?.isEmpty == false else { continue }
      pieces.append(Piece(text: String(self[from..<address.startIndex]), style: style))
      pieces.append(Piece(text: String(address), style: style, link: url))
      from = address.endIndex
    }
    pieces.append(Piece(text: String(self[from...]), style: style))
    return pieces.filter { !$0.text.isEmpty }
  }

  /// `swift` of `swift:App.swift`, `swift title="App"` and `{.swift}`.
  fileprivate nonisolated func languageOfFence() -> String? {
    split { $0.isWhitespace || ":,{}".contains($0) }.first
      .map { String($0.trimmingPrefix(".")) }
  }
}

extension Substring {
  /// An address without what the sentence around it ends with: `(https://example.com/a).`
  fileprivate nonisolated func withoutEndOfSentence() -> Substring {
    var kept = self
    while let last = kept.last {
      let isOutside =
        last == ")"
        ? kept.count { $0 == ")" } > kept.count { $0 == "(" } : ".,:;!?'*".contains(last)
      guard isOutside else { break }
      kept.removeLast()
    }
    return kept
  }

  /// How many quotes and lists this line can be inside of. The parser goes one call deeper for
  /// each, and a line of `>` would run it out of stack.
  fileprivate nonisolated var nesting: Int {
    var found = prefix { $0 == " " }.count / 2
    for word in split(whereSeparator: \.isWhitespace) {
      let rest = word.drop { $0 == ">" }
      found += word.count - rest.count
      if rest.isEmpty { continue }
      let isListed =
        ["-", "+", "*"].contains(rest)
        || (rest.last == "." || rest.last == ")") && rest.dropLast().allSatisfy(\.isNumber)
      guard isListed else { break }
      found += 1
    }
    return found
  }
}

extension String {
  /// Punctuation to Markdown, in a script nobody writes in any more.
  private nonisolated static let part: Character = "\u{10A57}"
  /// Stands for a `~` alone, which would otherwise strike out what is between `9:00~10:00` and
  /// the next one.
  private nonisolated static let tilde: Character = "\u{10A58}"

  /// Keeps the parser from three readings that nobody who writes Japanese means. `asWritten` takes
  /// out of what was read all that this puts in.
  ///
  /// - `**「この」**字` stays as asterisks: with a letter outside, bold may not begin or end with
  ///   punctuation, and Japanese puts no space there. So punctuation is put on both sides.
  /// - `[決定]: 案A` is where a link named 決定 leads, and is shown nowhere.
  /// - `~` alone strikes out.
  fileprivate nonisolated func markedForReading() -> String {
    var marked = ""
    var before: Character = "\n"
    var rest = self[...]
    while let next = rest.first {
      let run = rest.prefix { $0 == next && (next == "*" || next == "~") }
      if run.isEmpty {
        if before == "]" && next == ":" { marked.append(Self.part) }
        marked.append(next)
        rest.removeFirst()
      } else {
        rest = rest[run.endIndex...]
        if run == "~" {
          marked.append(Self.tilde)
        } else if run.isSetting(between: before, and: rest.first ?? "\n") {
          marked += "\(Self.part)\(run)\(Self.part)"
        } else {
          marked += run
        }
      }
      before = next
    }
    return marked
  }
  fileprivate nonisolated func asWritten() -> String {
    String(compactMap { $0 == Self.part ? nil : $0 == Self.tilde ? "~" : $0 })
  }

  fileprivate nonisolated func trimmingSuffix(while isLeftOut: (Character) -> Bool) -> String {
    var kept = self[...]
    while let last = kept.last, isLeftOut(last) { kept.removeLast() }
    return String(kept)
  }
}

extension Substring {
  /// Whether these asterisks or tildes begin or end what is set, with a letter right outside and
  /// punctuation right inside. With a letter that isn't Japanese one alone may be a sum: `2*(3)*4`.
  fileprivate nonisolated func isSetting(between before: Character, and after: Character) -> Bool {
    let begins = before.isInWord && after.isMark && !")]}）］｝」』】〕〉》”’".contains(after)
    let ends = after.isInWord && before.isMark && !"([{（［｛「『【〔〈《“‘".contains(before)
    return begins && (count > 1 || !before.isASCII) || ends && (count > 1 || !after.isASCII)
  }
}

extension Character {
  fileprivate nonisolated var isInWord: Bool { isLetter || isNumber }
  /// Punctuation, but for what is beside the asterisk of `*.swift` or `Sources/**`, and what
  /// keeps an asterisk from being read.
  fileprivate nonisolated var isMark: Bool {
    (isPunctuation || isSymbol) && !"./\\".contains(self)
  }
}
