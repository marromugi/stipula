import Testing

@testable import Stipula

private final class Tokens: TokenStore {
  var token: String?
  init(_ token: String? = nil) { self.token = token }
  func read() -> String? { token }
  func save(_ token: String) { self.token = token }
  func clear() { token = nil }
}

struct AccountTests {
  @Test func `keeps the token the server gives`() async {
    let made = MadeUpServer(["POST /v1/sessions": (200, #"{"token":"new"}"#)])
    let tokens = Tokens()
    let account = Account(server: made.server, tokens: tokens)
    #expect(!account.isSignedIn)
    await account.signIn(identityToken: "from Apple", nonce: "0123456789abcdef")
    #expect(account.isSignedIn && tokens.token == "new" && account.trouble == nil)
    account.signOut()
    #expect(!account.isSignedIn && tokens.token == nil)
  }
  @Test func `says who Apple says it is to someone the server does not let in`() async {
    let made = MadeUpServer([
      "POST /v1/sessions": (403, #"{"code":"notYours","person":"001.made-up"}"#)
    ])
    let account = Account(server: made.server, tokens: Tokens())
    await account.signIn(identityToken: "from Apple", nonce: "0123456789abcdef")
    #expect(!account.isSignedIn && account.trouble == .notYours("001.made-up"))
  }
  @Test func `stays signed in between starts`() {
    #expect(Account(server: MadeUpServer().server, tokens: Tokens("kept")).isSignedIn)
  }
}
