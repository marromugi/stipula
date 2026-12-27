import Stipula
import SwiftUI

struct HomeView: View {
  @State private var desk: Desk
  @State private var place = Place.waiting
  /// Counts up when a tab is started over.
  @State private var rounds: [Place: Int] = [:]
  private let signOut: () -> Void

  init(desk: Desk, signOut: @escaping () -> Void) {
    _desk = State(initialValue: desk)
    self.signOut = signOut
  }

  var body: some View {
    TabView(selection: $place) {
      ForEach(Place.allCases, id: \.self) { place in
        Tab(value: place) {
          NavigationStack { root(of: place) }
            .id(rounds[place, default: 0])
            #if os(iOS)
              .toolbarVisibility(.hidden, for: .tabBar)
            #endif
        }
      }
    }
    .environment(
      \.place,
      .init {
        place
      } set: { chosen in
        // The tab that is open already goes back to its first screen.
        if chosen == place { rounds[place, default: 0] += 1 }
        place = chosen
      }
    )
    .tint(.primary)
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

  @ViewBuilder private func root(of place: Place) -> some View {
    switch place {
    case .waiting: WaitingView(desk: desk)
    case .tasks: TasksView(desk: desk)
    case .agents: AgentsView(desk: desk, signOut: signOut)
    }
  }
}

/// What a tab opens.
enum Place: CaseIterable {
  case waiting, tasks, agents

  var title: String {
    switch self {
    case .waiting: words("Waiting for you")
    case .tasks: words("Tasks")
    case .agents: words("Agents")
    }
  }
  var image: String {
    switch self {
    case .waiting: "tray"
    case .tasks: "checklist"
    case .agents: "point.3.connected.trianglepath.dotted"
    }
  }
}

extension EnvironmentValues {
  @Entry var place: Binding<Place> = .constant(.waiting)
}

extension View {
  /// The tabs, as images alone. The system's own bar keeps room for their names.
  func placesBar(waiting: Int) -> some View {
    safeAreaInset(edge: .bottom) { PlacesBar(waiting: waiting) }
  }
}

private struct PlacesBar: View {
  let waiting: Int
  @Environment(\.place) private var current

  var body: some View {
    HStack(spacing: 2) {
      ForEach(Place.allCases, id: \.self) { place in
        Button {
          current.wrappedValue = place
        } label: {
          Image(systemName: place.image)
            .font(.system(size: 19, weight: .medium))
            .frame(width: 74, height: 48)
            .background(.primary.opacity(place == current.wrappedValue ? 0.18 : 0), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
          place == .waiting && waiting > 0 ? "\(place.title), \(waiting)" : place.title
        )
        .accessibilityAddTraits(place == current.wrappedValue ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(place.title, systemImage: place.image) }
      }
    }
    .padding(4)
    .glassEffect(.regular.interactive(), in: .capsule)
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isTabBar)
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

/// Says above a list that it may be out of date. An empty one says so in its middle.
struct UnreadRow: View {
  let desk: Desk

  var body: some View {
    if let trouble = desk.unread {
      Label(trouble.title, systemImage: "wifi.exclamationmark")
        .font(.footnote).foregroundStyle(.secondary)
        .bareRow()
    }
  }
}

/// What a list shows when it has nothing: still loading, out of reach, or empty.
struct NothingView: View {
  let desk: Desk
  let title: String
  let advice: String

  var body: some View {
    if let trouble = desk.unread {
      Notice(title: trouble.title, advice: trouble.advice) { await desk.refresh() }
    } else if desk.isRead {
      Notice(title: title, advice: advice)
    } else {
      ProgressView()
    }
  }
}

/// Words in the middle of a screen that has nothing else to show.
struct Notice: View {
  let title: String
  var advice: String?
  var tryAgain: (() async -> Void)?

  var body: some View {
    VStack(spacing: 8) {
      Text(title).font(.callout.bold())
      if let advice { Text(advice).font(.footnote).foregroundStyle(.secondary) }
      if let tryAgain {
        Button(words("Try again")) { Task { await tryAgain() } }
          .buttonStyle(.glass).font(.footnote.bold()).padding(.top, 8)
      }
    }
    .multilineTextAlignment(.center)
    .padding(.horizontal, 32)
  }
}
