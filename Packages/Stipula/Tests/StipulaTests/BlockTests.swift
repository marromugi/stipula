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
    "[決定]: 案Aにする\n[理由]: 速いから",
    "9:00~10:00と13:00~14:00",
    "ファイル*.txtと*.md、Sources/**/字",
    "2*(3+4)*5 と f(**a)と g(**b)",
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
        .code("let a = \"*b*\"\n\n  c", language: "swift"),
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
    ("API**(任意)**と、**必須**です", "API(任意)[bold]と、必須[bold]です"),
    ("**注意。**次 **50%**の", "注意。[bold]次 50%[bold]の"),
    ("~~「a」~~は", "「a」[struck]は"),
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
    ("[a](HTTP://example.com/~b)", "a[HTTP://example.com/~b]"),
    ("[a]()", "a"),
    ("[docs/a.md](docs/a.md)", "docs/a.md"),
    ("[a](javascript:b)", "a (javascript:b)"),
    ("[決まり](docs/rules.md)", "決まり (docs/rules.md)"),
  ])
  func `opens links to the web only`(text: String, shown: String) {
    #expect(paragraph(text) == shown)
  }
  @Test(arguments: [
    ("https://example.com/a_b をマージした", "https://example.com/a_b[https://example.com/a_b] をマージした"),
    ("見る: https://example.com/a。次", "見る: https://example.com/a[https://example.com/a]。次"),
    ("(https://example.com/a).", "(https://example.com/a[https://example.com/a])."),
    ("https://example.com/a_(b)", "https://example.com/a_(b)[https://example.com/a_(b)]"),
    ("https://a.jp/~b?c=1&d=2", "https://a.jp/~b?c=1&d=2[https://a.jp/~b?c=1&d=2]"),
    ("[1]: https://example.com/spec", "[1]: https://example.com/spec[https://example.com/spec]"),
    ("**https://example.com/a**", "https://example.com/a[bold https://example.com/a]"),
    ("`https://example.com/a`", "https://example.com/a[code]"),
    ("[https://a.jp/a](https://a.jp/b)", "https://a.jp/a[https://a.jp/b]"),
    ("https:// と ftp://example.com", "https:// と ftp://example.com"),
  ])
  func `opens an address that is written out`(text: String, shown: String) {
    #expect(paragraph(text) == shown)
  }
  @Test func `finds a table's lines however they end`() {
    #expect(
      Block.read("一\r\n\r\n| a |\r\n|---|\r\n| **「1」**は |\r\n") == [
        .paragraph([Piece(text: "一")]), .code("| a |\n|---|\n| **「1」**は |"),
      ])
  }
  @Test func `shows what stands beside a mark once`() {
    let table = "| a |\n|---|\n| b |"
    #expect(
      Block.read("- | a |\n  |---|\n  | b |") == [
        .list([.init(mark: .bullet, blocks: [.code(table)])])
      ])
    #expect(
      Block.read("- [確認]: 済") == [
        .list([.init(mark: .bullet, blocks: [.paragraph([Piece(text: "[確認]: 済")])])])
      ])
  }
  @Test(arguments: [
    ("swift", "swift"), ("ts:src/a.ts", "ts"), ("js title=\"a b\"", "js"), ("{.py}", "py"),
    ("c++", "c++"), ("js,ignore", "js"), ("a~b", "a~b"), ("", nil), (":a", "a"),
  ])
  func `finds the language that a fence names`(words: String, language: String?) {
    #expect(Block.read("```\(words)\na\n```") == [.code("a", language: language)])
  }
  @Test func `keeps code as it is written`() {
    #expect(
      Block.read("```\n字**「a」**字 ~ [a]: b\n```") == [.code("字**「a」**字 ~ [a]: b")])
    #expect(Block.read("```このコード") == [.code("```このコード")])
  }
  @Test(arguments: ["一\r二", "一  \n二", "一\\\n二"])
  func `breaks lines however they are broken`(text: String) {
    #expect(paragraph(text) == "一\n二")
  }
  @Test(arguments: [
    String(repeating: "> ", count: 9_000), String(repeating: ">", count: 31) + "a",
    String(repeating: "- ", count: 31) + "a", String(repeating: "+ * ", count: 16) + "a",
    String(repeating: "1. 1) ", count: 16) + "a",
    (0..<50).map { String(repeating: "  ", count: $0) + "- a" }.joined(separator: "\n"),
  ])
  func `shows what is nested past reading as it is written`(text: String) {
    #expect(Block.read(text) == [.paragraph([Piece(text: text)])])
  }
  @Test func `counts only what begins the line`() {
    let text = "a " + String(repeating: "- ", count: 40) + "b"
    #expect(paragraph(text) == text)
    #expect(Block.read("> \(text)") == [.quote([.paragraph([Piece(text: text)])])])
  }
  @Test(arguments: [
    ("One line\nand another", "One line"), ("- a **point**\n- another", "a point"),
    ("```\ncode\n```\n# A `title`\nwords", "words"),
    ("## A `title`", "A title"), ("---\n## 概要\n\n- なぜ\n\n## ゴール", "なぜ"), ("> said", "said"),
    ("---", nil),
  ])
  func `gives the first line without its marks`(text: String, line: String?) {
    #expect(Block.firstLine(of: text) == line)
  }
  @Test func `keeps the links of the first line`() {
    let pieces = Block.firstPieces(of: "\n[PR 1](https://example.com/1) を**出した**\n次")
    #expect(pieces.map(shown) == "PR 1[https://example.com/1] を出した[bold]")
  }
  @Test func `goes eight deep and shows the rest as it is written`() {
    func depth(_ blocks: [Block]) -> (Int, Block?) {
      switch blocks.first {
      case .quote(let inner):
        let (found, last) = depth(inner)
        return (found + 1, last)
      case .list(let items):
        let (found, last) = depth(items.first?.blocks ?? [])
        return (found + 1, last)
      case let last: return (0, last)
      }
    }
    for mark in ["> ", "- "] {
      let (found, last) = depth(Block.read(String(repeating: mark, count: 30) + "a"))
      #expect(found == 8)
      #expect(last == .paragraph([Piece(text: String(repeating: mark, count: 22) + "a")]))
    }
  }
  @Test func `looks for the first line only near the start`() {
    let code = "```\n\(String(repeating: "x", count: 1200))\n```\n\n"
    #expect(Block.firstLine(of: code + "After") == nil)
  }
}
