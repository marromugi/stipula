import Testing

@testable import Stipula

/// Each token with its kind, such as `let[keyword]`.
private func shown(_ html: String, of code: String) -> String? {
  Token.read(html, of: code)?
    .map { $0.kind == .plain ? $0.text : "\($0.text)[\($0.kind)]" }.joined()
}

struct TokenTests {
  // The spans are what highlight.js 11.13.0 wrote for the code.
  @Test(arguments: [
    (
      "let a = \"b\\(c)\" // 注記",
      #"<span class="hljs-keyword">let</span> a <span class="hljs-operator">=</span> <span class="hljs-string">&quot;b<span class="hljs-subst">\(c)</span>&quot;</span> <span class="hljs-comment">// 注記</span>"#,
      "let[keyword] a = \"b[string]\\(c)\"[string] // 注記[comment]"
    ),
    (
      "class A extends B {}",
      #"<span class="hljs-keyword">class</span> <span class="hljs-title class_">A</span> <span class="hljs-keyword">extends</span> <span class="hljs-title class_ inherited__">B</span> {}"#,
      "class[keyword] A[name] extends[keyword] B[name] {}"
    ),
    (
      "-a\n+b",
      "<span class=\"hljs-deletion\">-a</span>\n<span class=\"hljs-addition\">+b</span>",
      "-a[keyword]\n+b[string]"
    ),
  ])
  func `tells the parts of a code apart`(code: String, html: String, tokens: String) {
    #expect(shown(html, of: code) == tokens)
  }
  @Test func `keeps the color around a part that has none of its own`() {
    let html = #"<span class="hljs-comment">/// <span class="hljs-doctag">- a:</span> b</span>"#
    #expect(shown(html, of: "/// - a: b") == "/// [comment]- a:[comment] b[comment]")
  }
  @Test(arguments: [
    ("comment quote meta", Token.Kind.comment),
    ("keyword selector-tag name deletion", .keyword),
    ("title section type built_in attr attribute selector-class selector-id", .name),
    ("string regexp char code addition", .string),
    ("number literal symbol bullet link variable template-variable", .value),
    ("subst params operator", .plain),
  ])
  func `colors each part that highlight.js names`(names: String, kind: Token.Kind) {
    for name in names.split(separator: " ") {
      #expect(
        Token.read("<span class=\"hljs-\(name)\">a</span>", of: "a") == [
          Token(text: "a", kind: kind)
        ], "\(name)")
    }
  }
  @Test(arguments: [
    ("a: 1\u{FE0F}\u{20E3} b", "a: ", "1\u{FE0F}\u{20E3}", " b"),
    ("a: 1\u{FE0F}", "a: ", "1\u{FE0F}", ""),
  ])
  func `keeps in one color what is drawn as one`(
    code: String, before: String, number: String, after: String
  ) {
    let html = "a: <span class=\"hljs-number\">1</span>\(String(code.unicodeScalars.dropFirst(4)))"
    let wanted = [
      Token(text: before, kind: .plain), Token(text: number, kind: .value),
      Token(text: after, kind: .plain),
    ].filter { !$0.text.isEmpty }
    #expect(Token.read(html, of: code) == wanted)
  }
  @Test func `puts back what was escaped, once`() {
    #expect(
      shown("&lt;a&gt; &amp;&amp; &quot;&#x27; &amp;lt;", of: "<a> && \"' &lt;")
        == "<a> && \"' &lt;")
  }
  @Test(arguments: [
    "a", "a b c", "<span class=\"hljs-string\">a b</span></span>", "<b>a b</b>", "a b<",
  ])
  func `gives nothing when it is not that code`(html: String) {
    #expect(Token.read(html, of: "a b") == nil)
  }
  @Test(arguments: [
    ("a", ["a"]), ("a\nb", ["a\nb"]), ("a\nb\nc", ["a\nb", "c"]),
    ("a\nb\nc\nd\ne", ["a\nb", "c\nd", "e"]), ("a\r\nb\r\nc", ["a\r\nb", "c"]),
    ("a\n\n\nb", ["a\n", "\nb"]), ("", [""]),
    ("a\nbbb\nc\nd", ["a", "bbb", "c\nd"]), ("a\nbb", ["a", "bb"]),
  ])
  func `parts a code by its lines and the longest`(code: String, pages: [String]) {
    let found = [Token(text: code, kind: .plain)].pages(within: 2)
    #expect(found.map { $0.map(\.text).joined() } == pages)
  }
  @Test func `keeps the colors when a page ends inside a part`() {
    let tokens = [
      Token(text: "a\n", kind: .plain), Token(text: "/* b\nc\nd */", kind: .comment),
      Token(text: "\ne", kind: .plain),
    ]
    #expect(
      tokens.pages(within: 8) == [
        [Token(text: "a\n", kind: .plain), Token(text: "/* b", kind: .comment)],
        [Token(text: "c\nd */", kind: .comment)],
        [Token(text: "e", kind: .plain)],
      ])
  }
}
