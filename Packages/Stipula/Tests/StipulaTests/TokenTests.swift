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
}
