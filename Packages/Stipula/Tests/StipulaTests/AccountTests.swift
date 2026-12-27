import Foundation
import Testing

@testable import Stipula

private final class Tokens: TokenStore {
  var token: String?
  init(_ token: String? = nil) { self.token = token }
  func read() -> String? { token }
  func save(_ token: String) { self.token = token }
  func clear() { token = nil }
}

private let nonce = "0123456789abcdef"

struct AccountTests {
  @Test func `keeps the token the server gives`() async {
    let made = MadeUpServer(["POST /v1/sessions": (200, #"{"token":"new"}"#)])
    let tokens = Tokens()
    let account = Account(server: made.server, tokens: tokens)
    #expect(account.token == nil)
    account.signInFailed(nil)
    #expect(account.trouble == .broken)
    await account.signIn(identityToken: "from Apple", nonce: nonce)
    #expect(account.token == "new" && tokens.token == "new" && account.trouble == nil)
    account.signOut()
    #expect(account.token == nil && tokens.token == nil && account.trouble == nil)
  }
  @Test func `says who Apple says it is to someone the server does not let in`() async {
    let made = MadeUpServer([
      "POST /v1/sessions": (403, #"{"code":"notYours","person":"001.made-up"}"#)
    ])
    let account = Account(server: made.server, tokens: Tokens())
    await account.signIn(identityToken: "from Apple", nonce: nonce)
    #expect(account.token == nil && account.trouble == .notYours("001.made-up"))
  }
  @Test func `does not say "signed out" to someone who was never in`() async {
    let made = MadeUpServer(["POST /v1/sessions": (401, #"{"code":"signedOut"}"#)])
    let account = Account(server: made.server, tokens: Tokens())
    await account.signIn(identityToken: "from Apple", nonce: nonce)
    #expect(account.trouble == .broken)
  }
  @Test func `asks once for two presses, and can be tried again`() async throws {
    let line = "POST /v1/sessions"
    let made = MadeUpServer([line: (500, "")])
    let account = Account(server: made.server, tokens: Tokens())
    made.hold(line)
    let first = Task { await account.signIn(identityToken: "from Apple", nonce: nonce) }
    try await until { made.isHolding(line) }
    #expect(account.isSigningIn)
    await account.signIn(identityToken: "from Apple", nonce: nonce)
    made.letGo(line)
    await first.value
    #expect(made.changes == [line] && !account.isSigningIn)
    made.answer(line, 200, #"{"token":"new"}"#)
    await account.signIn(identityToken: "from Apple", nonce: nonce)
    #expect(account.token == "new")
  }
  @Test func `stays signed in between starts`() {
    #expect(Account(server: MadeUpServer().server, tokens: Tokens("kept")).token == "kept")
  }
  @Test func `says why when the server ends it, and leaves a newer sign-in alone`() async {
    let made = MadeUpServer(["POST /v1/sessions": (200, #"{"token":"new"}"#)])
    let tokens = Tokens("old")
    let account = Account(server: made.server, tokens: tokens)
    account.refused("old")
    #expect(account.token == nil && tokens.token == nil && account.trouble == .signedOut)
    await account.signIn(identityToken: "from Apple", nonce: nonce)
    account.refused("old")
    #expect(account.token == "new" && tokens.token == "new" && account.trouble == nil)
  }
}
