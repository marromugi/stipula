import Stipula
import SwiftUI

struct AgentsView: View {
  let desk: Desk
  let signOut: () -> Void

  var body: some View {
    List {
      UnreadRow(desk: desk)
      Section {
        ForEach(desk.allowed, id: \.id) { connection in
          VStack(alignment: .leading, spacing: 8) {
            Text(connection.name).font(.headline)
            AgentOrigin(domain: connection.domain, host: connection.host)
            Text(words("Last used \(Date(milliseconds: connection.lastUsed).ago)"))
              .font(.caption).foregroundStyle(.secondary)
            EndButton(connection: connection, desk: desk)
          }
          .padding(.vertical, 4)
        }
      }
      Section { Button(words("Sign out"), role: .destructive, action: signOut) }
    }
    .overlay {
      if desk.allowed.isEmpty {
        NothingView(
          desk: desk, title: words("No agents connected"),
          advice: words("When an agent connects, allow it in “Waiting for you”."),
          image: "point.3.connected.trianglepath.dotted"
        )
        .allowsHitTesting(!desk.isRead)
      }
    }
    .navigationTitle(words("Agents"))
    .refreshable { await desk.refresh() }
  }
}

private struct EndButton: View {
  let connection: Connection
  let desk: Desk
  @State private var isEnding = false

  var body: some View {
    Button(words("End access"), role: .destructive) { isEnding = true }
      .buttonStyle(.bordered)
      .disabled(desk.busy.contains(.connection(connection.id)))
      .confirmationDialog(
        words("End access for \(connection.name)?"), isPresented: $isEnding,
        titleVisibility: .visible
      ) {
        Button(words("End access"), role: .destructive) { Task { await desk.end(connection) } }
      } message: {
        Text(words("It has to ask you again to come back."))
      }
  }
}
