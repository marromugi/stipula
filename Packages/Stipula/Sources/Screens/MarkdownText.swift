import Stipula
import SwiftUI

/// A text written in Markdown, in the font around it.
struct MarkdownText: View {
  let text: String

  var body: some View {
    // Without this, a list row gives long texts beside code less height than they need, and cuts them.
    Blocks(blocks: Block.read(text)).fixedSize(horizontal: false, vertical: true)
  }
}

private struct Blocks: View {
  let blocks: [Block]
  var spacing: CGFloat = 14

  var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      // Only code has state, and starts it over when it changes, so its place is enough to know it by.
      ForEach(blocks.indices, id: \.self) { BlockView(block: blocks[$0], isFirst: $0 == 0) }
    }
  }
}

private struct BlockView: View {
  let block: Block
  let isFirst: Bool

  var body: some View {
    switch block {
    case .heading(let level, let pieces):
      Text(AttributedString(pieces))
        .letters(level < 3 ? .heading : .row).fontWeight(.semibold)
        .padding(.top, isFirst ? 0 : 14)
        .accessibilityAddTraits(.isHeader)
    case .paragraph(let pieces): Text(AttributedString(pieces))
    case .list(let items):
      VStack(alignment: .leading, spacing: 12) {
        ForEach(items.indices, id: \.self) { ItemView(item: items[$0]) }
      }
    case .quote(let blocks):
      Blocks(blocks: blocks)
        .foregroundStyle(Quiet())
        .padding(.leading, 12)
        .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 2) }
    case .code(let code, let language):
      CodeView(code: code, language: language).id([code, language])
    case .rule: Divider()
    }
  }
}

/// Code, in one color until its parts are told apart.
private struct CodeView: View {
  let code: String
  let language: String?
  @State private var tokens: [Token]?
  @Environment(\.colorScheme) private var colorScheme
  /// From the top of a line of code to what its letters stand on.
  @ScaledMetric(relativeTo: .footnote) private var ascent = 12.5

  var body: some View {
    // One text of over 2^28 pixels stays blank: some 13,500 Japanese letters at the largest size.
    let pages = (tokens ?? [Token(text: code, kind: .plain)]).pages(within: 10_000)
    ScrollView(.horizontal) {
      // As far apart as the lines in a page, so that nothing shows where one ends.
      VStack(alignment: .leading, spacing: 2) {
        ForEach(pages.indices, id: \.self) {
          Text(AttributedString(pages[$0], isDark: colorScheme == .dark))
        }
      }
      .font(.footnote.monospaced()).lineSpacing(2).padding(12)
    }
    // The mark of a list stands by the first line, not by the foot of the whole.
    .alignmentGuide(.firstTextBaseline) { [ascent] _ in 12 + ascent }
    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
    .task {
      guard let language else { return }
      tokens = await Highlighter.shared.tokens(of: code, in: language)
    }
  }
}

private struct ItemView: View {
  let item: Block.Item

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      mark
      Blocks(blocks: item.blocks, spacing: 12)
    }
  }

  @ViewBuilder private var mark: some View {
    switch item.mark {
    case .bullet: Text(verbatim: "•").accessibilityHidden(true)
    case .number(let number): Text(verbatim: "\(number).").monospacedDigit().fixedSize()
    case .box(let isChecked):
      Image(systemName: isChecked ? "checkmark.square" : "square")
        .accessibilityLabel(isChecked ? words("Done") : words("Not done"))
    }
  }
}

extension AttributedString {
  fileprivate init(_ tokens: [Token], isDark: Bool) {
    self = tokens.reduce(into: AttributedString()) { text, token in
      var added = AttributedString(token.text)
      added.foregroundColor = .code(token.kind, isDark: isDark)
      text += added
    }
  }

  init(_ pieces: [Piece]) {
    self = pieces.reduce(into: AttributedString()) { text, piece in
      var added = AttributedString(piece.text)
      var intent: InlinePresentationIntent = []
      if piece.style.contains(.bold) { intent.insert(.stronglyEmphasized) }
      if piece.style.contains(.italic) {
        // Japanese letters have no italic, and asked for both they are not bold either.
        let isJapanese = piece.text.contains { $0.isLetter && !$0.isASCII }
        intent.insert(isJapanese ? .stronglyEmphasized : .emphasized)
      }
      if piece.style.contains(.struck) { intent.insert(.strikethrough) }
      if piece.style.contains(.code) { intent.insert(.code) }
      if !intent.isEmpty { added.inlinePresentationIntent = intent }
      if let link = piece.link {
        added.link = link
        added.underlineStyle = .single
      }
      text += added
    }
  }
}
