import Stipula
import SwiftUI

/// A text written in Markdown, in the font around it.
struct MarkdownText: View {
  let text: String

  var body: some View { Blocks(blocks: Block.read(text)) }
}

private struct Blocks: View {
  let blocks: [Block]
  var spacing: CGFloat = 12

  var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      // Nothing in a block has state, so its place is enough to know it by.
      ForEach(blocks.indices, id: \.self) { BlockView(block: blocks[$0]) }
    }
  }
}

private struct BlockView: View {
  let block: Block

  var body: some View {
    switch block {
    case .heading(let level, let pieces):
      Text(AttributedString(pieces))
        .font(level < 3 ? .mincho(16, relativeTo: .headline) : .subheadline.bold())
        .padding(.top, 4)
        .accessibilityAddTraits(.isHeader)
    case .paragraph(let pieces): Text(AttributedString(pieces))
    case .list(let items):
      VStack(alignment: .leading, spacing: 6) {
        ForEach(items.indices, id: \.self) { ItemView(item: items[$0]) }
      }
    case .quote(let blocks):
      Blocks(blocks: blocks)
        .foregroundStyle(.secondary)
        .padding(.leading, 12)
        .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 2) }
    case .code(let code):
      ScrollView(.horizontal) {
        Text(code).font(.footnote.monospaced()).lineSpacing(2).padding(12)
      }
      .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
    case .rule: Divider()
    }
  }
}

private struct ItemView: View {
  let item: Block.Item

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      mark
      Blocks(blocks: item.blocks, spacing: 6)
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
  fileprivate init(_ pieces: [Piece]) {
    self = pieces.reduce(into: AttributedString()) { text, piece in
      var added = AttributedString(piece.text)
      var intent: InlinePresentationIntent = []
      if piece.style.contains(.bold) { intent.insert(.stronglyEmphasized) }
      if piece.style.contains(.italic) { intent.insert(.emphasized) }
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
