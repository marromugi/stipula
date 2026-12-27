import Observation

/// Where the token of a signed-in person is kept between starts.
package protocol TokenStore {
  func read() -> String?
  func save(_ token: String)
  func clear()
}

/// Who is signed in, and why not when nobody is.
@Observable
package final class Account {
  package private(set) var token: String?
  package private(set) var isSigningIn = false
  package private(set) var trouble: Trouble?
  private let server: Server
  private let tokens: any TokenStore

  package init(server: Server, tokens: any TokenStore) {
    self.server = server
    self.tokens = tokens
    token = tokens.read()
  }

  package func signIn(identityToken: String, nonce: String) async {
    guard !isSigningIn else { return }
    isSigningIn = true
    defer { isSigningIn = false }
    trouble = nil
    do throws(Trouble) {
      let token = try await server.signIn(identityToken: identityToken, nonce: nonce)
      tokens.save(token)
      self.token = token
    } catch {
      // Nobody was signed in who could have been signed out.
      trouble = error == .signedOut ? .broken : error
    }
  }
  /// Apple gave nothing to sign in with, for a reason other than the person's own.
  package func signInFailed(_ error: (any Error)?) {
    log("Apple gave nothing to sign in with", error)
    trouble = .broken
  }
  package func signOut() {
    tokens.clear()
    token = nil
  }
  /// The server no longer knows this token, which may be one from before the last sign-in.
  package func refused(_ token: String) {
    guard token == self.token else { return }
    signOut()
    trouble = .signedOut
  }
}
