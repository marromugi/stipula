import Observation

/// Where the token of a signed-in person is kept.
package protocol TokenStore: Sendable {
  func read() -> String?
  func save(_ token: String)
  func clear()
}

/// Who is signed in, and why not when nobody is.
@Observable
package final class Account {
  package private(set) var isSignedIn: Bool
  package private(set) var isSigningIn = false
  package private(set) var trouble: Trouble?
  private let server: Server
  private let tokens: any TokenStore

  package init(server: Server, tokens: any TokenStore) {
    self.server = server
    self.tokens = tokens
    isSignedIn = tokens.read() != nil
  }

  package func signIn(identityToken: String, nonce: String) async {
    guard !isSigningIn else { return }
    isSigningIn = true
    defer { isSigningIn = false }
    trouble = nil
    do throws(Trouble) {
      tokens.save(try await server.signIn(identityToken: identityToken, nonce: nonce))
      isSignedIn = true
    } catch {
      trouble = error
    }
  }
  /// Apple gave nothing to sign in with, for a reason other than the person's own.
  package func signInFailed() { trouble = .broken }
  package func signOut() {
    tokens.clear()
    isSignedIn = false
  }
}
