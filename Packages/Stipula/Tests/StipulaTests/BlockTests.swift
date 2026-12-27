import Foundation
import Testing

@testable import Stipula

/// Each piece of a text with how it is set, such as `[bold]` or `[code]`.
private func shown(_ pieces: [Piece]) -> String {
  pieces.map { piece in
    let names: [(Piece.Style, String)] = [
      (.bold, "bold"), (.italic, "italic"), (.code, "code"), (.struck, "struck"),
    ]
    let marks =
      names.filter { piece.style.contains($0.0) }.map(\.1)
      + (piece.link.map { [$0.absoluteString] } ?? [])
    return marks.isEmpty ? piece.text : "\(piece.text)[\(marks.joined(separator: " "))]"
  }.joined()
}
private func paragraph(_ text: String) -> String? {
  let blocks = Block.read(text)
  guard blocks.count == 1, case .paragraph(let read)? = blocks.first else { return nil }
  return shown(read)
}

struct BlockTests {
  @Test(arguments: [
    "一行目\n二行目、\"引用\" -- そのまま...",
    "a_b_c と 2 * 3 * 4 と <id> と src/**/*.ts",
    "Is it 5 < 6 & 'so'?",
  ])
  func `leaves a text that is not Markdown as it was written`(text: String) {
    #expect(paragraph(text) == text)
  }
  @Test func `keeps apart what an empty line parts`() {
    #expect(
      Block.read("一\n\n二") == [.paragraph([Piece(text: "一")]), .paragraph([Piece(text: "二")])])
    #expect(Block.read("") == [])
  }
  @Test func `reads headings, rules and code`() {
    let text = "# 題\n\n### 小さい題\n\n---\n\n```swift\nlet a = \"*b*\"\n\n  c\n```"
    #expect(
      Block.read(text) == [
        .heading(level: 1, [Piece(text: "題")]), .heading(level: 3, [Piece(text: "小さい題")]), .rule,
        .code("let a = \"*b*\"\n\n  c"),
      ])
  }
  @Test func `reads lists, inside each other and with boxes`() {
    let text = "完了の条件:\n- 一\n  1. 二\n- [ ] 三\n- [x] 四\n\n3. 五\n3. 六"
    #expect(
      Block.read(text) == [
        .paragraph([Piece(text: "完了の条件:")]),
        .list([
          .init(
            mark: .bullet,
            blocks: [
              .paragraph([Piece(text: "一")]),
              .list([.init(mark: .number(1), blocks: [.paragraph([Piece(text: "二")])])]),
            ]),
          .init(mark: .box(isChecked: false), blocks: [.paragraph([Piece(text: "三")])]),
          .init(mark: .box(isChecked: true), blocks: [.paragraph([Piece(text: "四")])]),
        ]),
        .list([
          .init(mark: .number(3), blocks: [.paragraph([Piece(text: "五")])]),
          .init(mark: .number(4), blocks: [.paragraph([Piece(text: "六")])]),
        ]),
      ])
  }
  @Test func `reads quotes, and shows tables and HTML as they are written`() {
    let table = "| a | b |\n|---|---|\n| 1 | 2 |"
    #expect(
      Block.read("> 一\n> 二\n\n\(table)\n\n<div>\n三\n</div>") == [
        .quote([.paragraph(["一", "\n", "二"].map { Piece(text: $0) })]), .code(table),
        .paragraph([Piece(text: "<div>\n三\n</div>")]),
      ])
  }
  @Test func `sets words`() {
    #expect(
      paragraph("**太** *斜* ***両*** ~~消~~ `a*b*` **`c`**")
        == "太[bold] 斜[italic] 両[bold italic] 消[struck] a*b*[code] c[bold code]")
  }
  @Test(arguments: [
    ("**「太字」**です", "「太字」[bold]です"),
    ("これは**「太字」**です。次も**(仮)**だ", "これは「太字」[bold]です。次も(仮)[bold]だ"),
    ("**`a`の「b」**は", "a[bold code]の「b」[bold]は"),
    ("`**「a」**は`", "**「a」**は[code]"),
    ("** 「a」 **は", "** 「a」 **は"),
    ("「a」**太字**と*「斜体」*の字", "「a」太字[bold]と「斜体」[italic]の字"),
    ("\\*\\*「a」\\*\\*は", "**「a」**は"),
  ])
  func `sets bold beside Japanese`(text: String, shown: String) {
    #expect(paragraph(text) == shown)
  }
  @Test(arguments: [
    ("[a **b**](https://example.com/x)", "a [https://example.com/x]b[bold https://example.com/x]"),
    ("![図](https://example.com/a.png)", "図[https://example.com/a.png]"),
    ("![](https://example.com/a.png)", "https://example.com/a.png[https://example.com/a.png]"),
    ("[a](javascript:b)", "a (javascript:b)"),
    ("[決まり](docs/rules.md)", "決まり (docs/rules.md)"),
  ])
  func `opens links to the web only`(text: String, shown: String) {
    #expect(paragraph(text) == shown)
  }
  @Test func `finds a table's lines however they end`() {
    #expect(
      Block.read("一\r\n\r\n| a |\r\n|---|\r\n| **「1」**は |\r\n") == [
        .paragraph([Piece(text: "一")]), .code("| a |\n|---|\n| **「1」**は |"),
      ])
  }
  @Test(arguments: [
    String(repeating: "> ", count: 9_000), String(repeating: ">", count: 9_000) + "a",
    String(repeating: "- ", count: 9_000) + "a", String(repeating: "1. ", count: 6_000) + "a",
  ])
  func `shows what is nested past reading as it is written`(text: String) {
    #expect(Block.read(text) == [.paragraph([Piece(text: text)])])
  }
  @Test func `stops going deeper at some point`() {
    #expect(Block.read(String(repeating: "> ", count: 20) + "a").count == 1)
  }
}
