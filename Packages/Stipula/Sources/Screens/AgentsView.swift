import Stipula
import SwiftUI

struct AgentsView: View {
  let desk: Desk
  let signOut: () -> Void

  var body: some View {
    List {
      if !desk.allowed.isEmpty { UnreadRow(desk: desk) }
      ForEach(desk.allowed, id: \.id) { connection in
        VStack(alignment: .leading, spacing: 8) {
          Text(connection.name).font(.body.bold())
          AgentOrigin(domain: connection.domain, host: connection.host)
          Text(words("Last used \(Date(milliseconds: connection.lastUsed).ago)"))
            .font(.caption).foregroundStyle(.secondary)
          EndButton(connection: connection, desk: desk)
        }
        .plainRow()
      }
      if desk.allowed.isEmpty {
        NothingView(
          desk: desk, title: words("No agents connected"),
          advice: words("When an agent connects, allow it in “Waiting for you”.")
        )
        .frame(maxWidth: .infinity, minHeight: 260)
        .bareRow()
      }
      Button(words("Sign out"), action: signOut)
        .font(.footnote.bold())
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .bareRow()
    }
    .onBackdrop(isLit: desk.waiting > 0)
    .safeAreaBar(edge: .top) {
      ScreenTitle(title: Place.agents.title, caption: "CONNECTED") {
        if desk.isRead {
          Text(verbatim: "\(desk.allowed.count)").font(.condensed(.title2))
        }
      }
    }
    .placesBar(waiting: desk.waiting)
    .navigationTitle(Place.agents.title)
    #if os(iOS)
      .toolbarVisibility(.hidden, for: .navigationBar)
    #endif
    .refreshable { await desk.refresh() }
  }
}

private struct EndButton: View {
  let connection: Connection
  let desk: Desk
  @State private var isEnding = false

  var body: some View {
    Button(words("End access"), role: .destructive) { isEnding = true }
      .font(.footnote.bold())
      .buttonStyle(.glass)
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
