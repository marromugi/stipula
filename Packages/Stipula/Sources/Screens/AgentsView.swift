import Stipula
import SwiftUI

struct AgentsView: View {
  let desk: Desk
  @State private var opened: Connection?
  /// Whose access the person ended on the sheet that is closing.
  @State private var ending: Connection?
  @Environment(Account.self) private var account

  var body: some View {
    Cards(desk: desk) {
      UnreadLabel(desk: desk)
      ForEach(desk.allowed, id: \.id) { connection in
        Button {
          opened = connection
        } label: {
          HStack(spacing: 14) {
            AgentFace(domain: connection.domain)
            VStack(alignment: .leading, spacing: 2) {
              Text(connection.name).font(.callout.weight(.semibold)).lineLimit(2)
              Text(verbatim: "\(origin(of: connection)) · \(used(connection))")
                .font(.caption).foregroundStyle(Quiet()).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
              .accessibilityHidden(true)
          }
          .padding(.leading, 14).padding(.trailing, 18).padding(.vertical, 12)
          .contentShape(.rect)
          .card(isPressed: true)
        }
        .buttonStyle(.plain)
      }
      if desk.allowed.isEmpty {
        NothingView(
          desk: desk, title: words("No agents connected"),
          advice: words("When an agent connects, allow it on the first screen.")
        )
        .frame(maxWidth: .infinity, minHeight: 260)
      }
      Button(words("Sign out"), action: account.signOut)
        .font(.footnote.weight(.semibold)).foregroundStyle(Quiet())
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, minHeight: 44)
    }
    .placesBar(desk)
    .navigationTitle(words("Agents"))
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    // Only once the sheet is gone can the screen under it tell what went wrong.
    .sheet(item: $opened) {
      guard let connection = ending else { return }
      ending = nil
      Task { await desk.end(connection) }
    } content: { connection in
      AgentSheet(connection: connection, desk: desk) { ending = connection }
    }
    .refreshable { await desk.refresh() }
  }

  private func origin(of connection: Connection) -> String {
    connection.domain ?? words("Name not checked")
  }
  private func used(_ connection: Connection) -> String {
    Date(milliseconds: connection.lastUsed).ago
  }
}

extension Connection: Identifiable {}

private struct AgentSheet: View {
  let connection: Connection
  let desk: Desk
  let end: () -> Void
  @State private var isEnding = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        AgentFace(domain: connection.domain, size: 64)
        Text(connection.name).font(.headline)
        VStack(spacing: 0) {
          line(words("Published by"), connection.domain ?? words("Not checked"))
          Divider()
          line(words("Access goes to"), connection.host)
          Divider()
          line(
            words("Connected"),
            Date(milliseconds: connection.allowedAt).formatted(date: .abbreviated, time: .omitted))
          Divider()
          line(words("Last used"), Date(milliseconds: connection.lastUsed).ago)
        }
        Button(words("End access"), role: .destructive) { isEnding = true }
          .buttonStyle(WideButtonStyle())
          .disabled(desk.busy.contains(.connection(connection.id)))
          .confirmationDialog(
            words("End access for \(connection.name)?"), isPresented: $isEnding,
            titleVisibility: .visible
          ) {
            Button(words("End access"), role: .destructive) {
              end()
              dismiss()
            }
          } message: {
            Text(words("It has to ask you again to come back."))
          }
      }
      .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 16)
    }
    .scrollBounceBehavior(.basedOnSize)
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
  }

  private func line(_ name: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 16) {
      Text(name).foregroundStyle(Quiet())
      Spacer()
      Text(value).fontWeight(.semibold).multilineTextAlignment(.trailing)
    }
    .font(.subheadline)
    .padding(.vertical, 12)
    .accessibilityElement(children: .combine)
  }
}

/// The image that the site of an agent has for itself, only where the site was checked.
struct AgentFace: View {
  let domain: String?
  var size: CGFloat = 46

  private var address: URL? {
    var parts = URLComponents()
    parts.scheme = "https"
    parts.host = domain
    parts.path = "/apple-touch-icon.png"
    return domain == nil ? nil : parts.url
  }

  var body: some View {
    AsyncImage(url: address) { image in
      image.resizable().scaledToFill()
    } placeholder: {
      Icon(.agent, size: size * 0.5).keepsInShape().foregroundStyle(Quiet())
        .frame(width: size, height: size)
        .background(.primary.opacity(0.1))
    }
    .frame(width: size, height: size)
    .clipShape(.rect(cornerRadius: size * 0.3))
    .accessibilityHidden(true)
  }
}

/// Who an agent is, as far as anyone has checked.
struct AgentOrigin: View {
  let domain: String?
  let host: String

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if let domain {
        Text(words("Published by \(domain)"))
      } else {
        Text(words("It gave this name itself. Nobody has checked it."))
      }
      Text(words("Access goes to \(host)"))
    }
    .font(.caption)
    .foregroundStyle(Quiet())
    .fixedSize(horizontal: false, vertical: true)
  }
}
