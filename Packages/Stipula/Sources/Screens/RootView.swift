import Stipula
import SwiftUI

public struct RootView: View {
  @State private var account: Account
  private let server: Server

  /// `host` is where the server is, as given when the app was built.
  public init(host: String) {
    var address = host.isEmpty ? nil : URL(string: "https://\(host)")
    var tokens: any TokenStore = Keychain()
    #if DEBUG
      // To look at the screens with made-up data: a server on this Mac, and a token it takes.
      let environment = ProcessInfo.processInfo.environment
      if let server = environment["STIPULA_SERVER"] {
        address = URL(string: server)
        tokens = TokenInMemory(environment["STIPULA_TOKEN"])
      }
    #endif
    guard let address else {
      preconditionFailure(
        "The app was built without STIPULA_HOST: build it with scripts/testflight")
    }
    server = Server(at: address)
    _account = State(initialValue: Account(server: server, tokens: tokens))
  }

  public var body: some View {
    if let token = account.token {
      HomeView(
        desk: Desk(server: server.signed(with: token), signedOut: { account.refused(token) })
      )
      .environment(account)
    } else {
      SignInView(account: account)
    }
  }
}

#if DEBUG
  private final class TokenInMemory: TokenStore {
    private var token: String?
    init(_ token: String?) { self.token = token }
    func read() -> String? { token }
    func save(_ token: String) { self.token = token }
    func clear() { token = nil }
  }
#endif
