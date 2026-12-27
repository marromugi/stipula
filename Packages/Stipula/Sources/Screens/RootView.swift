import Stipula
import SwiftUI

public struct RootView: View {
  @State private var account: Account
  private let server: Server

  /// `host` is where the server is, as given when the app was built.
  public init(host: String) {
    guard !host.isEmpty, let address = URL(string: "https://\(host)") else {
      preconditionFailure(
        "The app was built without STIPULA_HOST: build it with scripts/testflight")
    }
    let tokens = Keychain()
    server = Server(at: address, token: { await tokens.read() })
    _account = State(initialValue: Account(server: server, tokens: tokens))
  }

  public var body: some View {
    if account.isSignedIn {
      HomeView(desk: Desk(server: server, signedOut: account.signOut), signOut: account.signOut)
    } else {
      SignInView(account: account)
    }
  }
}
