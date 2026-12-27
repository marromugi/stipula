import Stipula
import SwiftUI

struct AgentsView: View {
  let desk: Desk
  let signOut: () -> Void
  @State private var ending: Connection?

  var body: some View {
    List {
      Section {
        ForEach(desk.allowed, id: \.id) { connection in
          VStack(alignment: .leading, spacing: 8) {
            Text(connection.name).font(.headline)
            AgentOrigin(domain: connection.domain, host: connection.host)
            Text(words("Last used \(Date(milliseconds: connection.lastUsed).ago)"))
              .font(.caption).foregroundStyle(.secondary)
            Button(words("End access"), role: .destructive) { ending = connection }
              .buttonStyle(.bordered)
              .disabled(desk.busy.contains(.connection(connection.id)))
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
    .confirmationDialog(
      words("End this agent’s access?"),
      isPresented: .init {
        ending != nil
      } set: {
        if !$0 { ending = nil }
      },
      titleVisibility: .visible, presenting: ending
    ) { connection in
      Button(words("End access"), role: .destructive) { Task { await desk.end(connection) } }
    } message: { _ in
      Text(words("It has to ask you again to come back."))
    }
  }
}
