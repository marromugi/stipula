import Stipula
import SwiftUI

struct HomeView: View {
  @State private var desk: Desk
  private let signOut: () -> Void

  init(desk: Desk, signOut: @escaping () -> Void) {
    _desk = State(initialValue: desk)
    self.signOut = signOut
  }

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
    .whileLookedAt {
      await desk.refresh()
      return desk.unread == nil
    }
    .alert(
      desk.trouble?.title ?? "",
      isPresented: .init {
        desk.trouble != nil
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

extension View {
  /// Does it again and again while the app is in front, and less often after it failed.
  func whileLookedAt(_ act: @escaping () async -> Bool) -> some View {
    modifier(WhileLookedAt(act: act))
  }
}

private struct WhileLookedAt: ViewModifier {
  let act: () async -> Bool
  @Environment(\.scenePhase) private var scenePhase

  func body(content: Content) -> some View {
    content.task(id: scenePhase) {
      guard scenePhase == .active else { return }
      while !Task.isCancelled {
        let worked = await act()
        try? await Task.sleep(for: .seconds(worked ? 5 : 30))
      }
    }
  }
}

/// Says above a list that it may be out of date.
struct UnreadRow: View {
  let desk: Desk

  var body: some View {
    if desk.isRead, let trouble = desk.unread {
      Label(trouble.title, systemImage: "wifi.exclamationmark")
        .font(.subheadline).foregroundStyle(.secondary)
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
    } else if let trouble = desk.unread {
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
