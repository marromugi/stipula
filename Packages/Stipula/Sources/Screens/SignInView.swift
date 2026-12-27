import AuthenticationServices
import CryptoKit
import Stipula
import SwiftUI

struct SignInView: View {
  let account: Account
  @State private var nonce = ""
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    VStack(spacing: 24) {
      Spacer()
      Text(words("Stipula")).font(.mincho(40, relativeTo: .largeTitle))
      Text(words("Answer your agents and see what they work on."))
        .font(.subheadline)
        .multilineTextAlignment(.center)
        .foregroundStyle(.secondary)
      Spacer()
      if let trouble = account.trouble { TroubleView(trouble: trouble) }
      SignInWithAppleButton(.signIn) { request in
        nonce = UUID().uuidString
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }
          .joined()
      } onCompletion: { result in
        finish(result)
      }
      .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
      .id(colorScheme)  // It keeps the style it was made with.
      .frame(height: 50)
      .disabled(account.isSigningIn)
      .overlay { if account.isSigningIn { ProgressView() } }
    }
    .padding(24)
    .onBackdrop(isLit: false)
  }

  private func finish(_ result: Result<ASAuthorization, any Error>) {
    switch result {
    case .success(let authorization):
      guard
        let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
        let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) })
      else { return account.signInFailed(nil) }
      Task { await account.signIn(identityToken: token, nonce: nonce) }
    case .failure(let error):
      // The person closed it themselves.
      if (error as? ASAuthorizationError)?.code != .canceled {
        account.signInFailed(error)
      }
    }
  }
}

private struct TroubleView: View {
  let trouble: Trouble

  var body: some View {
    VStack(spacing: 8) {
      Text(trouble.title).font(.headline)
      Text(trouble.advice).font(.subheadline).foregroundStyle(.secondary)
      if case .notYours(let person) = trouble {
        Text(person).font(.footnote.monospaced()).textSelection(.enabled)
        Button(words("Copy"), systemImage: "doc.on.doc") {
          #if os(iOS)
            UIPasteboard.general.string = person
          #endif
        }
        .buttonStyle(.glass)
      }
    }
    .multilineTextAlignment(.center)
    .padding()
    .frame(maxWidth: .infinity)
    .glassEffect(in: .rect(cornerRadius: 16))
  }
}
