import Stipula
import SwiftUI

struct HomeView: View {
  @State var desk: Desk
  let signOut: () -> Void
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    TabView {
      Tab(words("Waiting for you"), systemImage: "tray") {
        NavigationStack { WaitingView(desk: desk) }
      }
      .badge(desk.waiting)
      Tab(words("Tasks"), systemImage: "checklist") {
        NavigationStack { TasksView(desk: desk) }
      }
      Tab(words("Agents"), systemImage: "point.3.connected.trianglepath.dotted") {
        NavigationStack { AgentsView(desk: desk, signOut: signOut) }
      }
    }
    // What an agent asks shows up by itself while the app is looked at.
    .task(id: scenePhase) {
      guard scenePhase == .active else { return }
      while !Task.isCancelled {
        await desk.refresh()
        try? await Task.sleep(for: .seconds(desk.trouble == nil ? 5 : 30))
      }
    }
    .alert(
      desk.trouble?.title ?? "",
      isPresented: .init {
        desk.trouble != nil && desk.isRead
      } set: { _ in
        desk.dismissTrouble()
      },
      presenting: desk.trouble
    ) { _ in
      Button(words("OK")) {}
    } message: {
      Text($0.advice)
    }
  }
}

/// What a list shows when it has nothing: still loading, out of reach, or empty.
struct NothingView: View {
  let desk: Desk
  let title: String
  let advice: String
  let image: String

  var body: some View {
    if desk.isRead {
      ContentUnavailableView(title, systemImage: image, description: Text(advice))
    } else if let trouble = desk.trouble {
      ContentUnavailableView {
        Label(trouble.title, systemImage: "wifi.exclamationmark")
      } description: {
        Text(trouble.advice)
      } actions: {
        Button(words("Try again")) { Task { await desk.refresh() } }
      }
    } else {
      ProgressView()
    }
  }
}
