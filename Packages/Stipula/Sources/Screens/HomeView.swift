import Stipula
import SwiftUI

struct HomeView: View {
  @State private var desk: Desk
  @State private var place = Place.home
  /// Counts up when a tab is started over.
  @State private var rounds: [Place: Int] = [:]
  @State private var isSearching = false
  /// How many sheets lie on top of each other now.
  @State private var sheets = 0

  init(desk: Desk) { _desk = State(initialValue: desk) }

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
    .environment(\.isSearching, $isSearching)
    .tint(.primary)
    // What an agent asks shows up by itself while the app is looked at.
    .whileLookedAt {
      await desk.refresh()
      return desk.unread == nil
    }
    .tellsTrouble(of: desk, isInFront: sheets == 0)
    .sheet(isPresented: $isSearching) {
      NavigationStack { SearchView(desk: desk) }
        .tint(.primary)
        .tellsTrouble(of: desk, isInFront: sheets == 1)
        .liesOnTop()
    }
    .environment(\.sheets, $sheets)
  }

  @ViewBuilder private func root(of place: Place) -> some View {
    switch place {
    case .home: WaitingView(desk: desk)
    case .projects: ProjectsView(desk: desk)
    case .done: DoneView(desk: desk)
    }
  }
}

/// What a tab opens.
enum Place: CaseIterable {
  case home, projects, done

  var title: String {
    switch self {
    case .home: words("Home")
    case .projects: words("Projects")
    case .done: words("Done")
    }
  }
  var glyph: Glyph {
    switch self {
    case .home: .home
    case .projects: .projects
    case .done: .done
    }
  }
}

/// What is opened on top of a tab.
enum Screen: Hashable {
  case task(String)
  case project(String)
  case agents
}

extension EnvironmentValues {
  @Entry var place: Binding<Place> = .constant(.home)
  @Entry var isSearching: Binding<Bool> = .constant(false)
  @Entry fileprivate var sheets: Binding<Int> = .constant(0)
}

extension View {
  /// Every sheet says that it is there: an alert of the screen under it would close it, and take
  /// what was typed in it along. The alert waits until the sheet is gone.
  func liesOnTop() -> some View { modifier(LiesOnTop()) }

  /// Says why something didn't happen.
  fileprivate func tellsTrouble(of desk: Desk, isInFront: Bool) -> some View {
    alert(
      desk.trouble?.title ?? "",
      isPresented: .init {
        isInFront && desk.trouble != nil
      } set: {
        if !$0 { desk.dismissTrouble() }
      },
      presenting: desk.trouble
    ) { _ in
      Button(words("OK")) {}
    } message: {
      Text($0.advice)
    }
  }

  func opensScreens(_ desk: Desk) -> some View {
    navigationDestination(for: Screen.self) { screen in
      switch screen {
      case .task(let id): TaskView(task: OpenedTask(id, desk: desk), desk: desk)
      case .project(let id): ProjectView(id: id, desk: desk)
      case .agents: AgentsView(desk: desk)
      }
    }
  }

  /// The tabs, and the way to search. Only the open one shows its name, and the system's own bar
  /// keeps room for all of them.
  func placesBar(_ desk: Desk) -> some View {
    safeAreaBar(edge: .bottom) { PlacesBar(desk: desk) }
  }
}

private struct LiesOnTop: ViewModifier {
  @Environment(\.sheets) private var sheets

  func body(content: Content) -> some View {
    content
      .onAppear { sheets.wrappedValue += 1 }
      .onDisappear { sheets.wrappedValue -= 1 }
  }
}

private struct PlacesBar: View {
  let desk: Desk
  @Environment(\.isSearching) private var isSearching
  @Environment(\.place) private var current

  var body: some View {
    HStack {
      HStack(spacing: 2) {
        ForEach(Place.allCases, id: \.self) { tab(of: $0) }
      }
      .padding(4)
      .glassEffect(.regular.interactive(), in: .capsule)
      .accessibilityElement(children: .contain)
      .accessibilityAddTraits(.isTabBar)
      Spacer()
      Button {
        isSearching.wrappedValue = true
      } label: {
        Icon(.search).frame(width: 52, height: 52).contentShape(.circle)
          .glassEffect(.regular.interactive(), in: .circle)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(words("Search"))
    }
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .padding(.horizontal, 16).padding(.bottom, 4)
  }

  private func tab(of place: Place) -> some View {
    let isOpen = place == current.wrappedValue
    return Button {
      current.wrappedValue = place
    } label: {
      HStack(spacing: 7) {
        Icon(place.glyph)
          .foregroundStyle(
            place == .done ? AnyShapeStyle(Paint.finished) : AnyShapeStyle(.primary))
        if isOpen { Text(place.title).letters(.label).lineLimit(1) }
      }
      .padding(.horizontal, 15).frame(minHeight: 44)
      .background(.primary.opacity(isOpen ? 0.16 : 0), in: .capsule)
      .contentShape(.capsule)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      place == .home && desk.waiting > 0
        ? "\(place.title), \(words("Waiting for you")) \(desk.waiting)" : place.title
    )
    .accessibilityAddTraits(isOpen ? .isSelected : [])
    .accessibilityShowsLargeContentViewer { Text(place.title) }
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

/// Says above the cards that it may be out of date. An empty one says so in its middle.
struct UnreadLabel: View {
  let desk: Desk
  var needsPast = false

  var body: some View {
    if let trouble = desk.unread ?? (needsPast ? desk.unreadPast : nil) {
      Label(trouble.title, systemImage: "wifi.exclamationmark")
        .letters(.label).foregroundStyle(Quiet())
        .padding(.horizontal, 8)
    }
  }
}

/// What a list shows when it has nothing: still loading, out of reach, or empty.
struct NothingView: View {
  let desk: Desk
  let title: String
  var advice: String?
  var needsPast = false

  var body: some View {
    if let trouble = desk.unread ?? (needsPast ? desk.unreadPast : nil) {
      Notice(title: trouble.title, advice: trouble.advice) { await desk.refresh() }
    } else if desk.isRead && (desk.isPastRead || !needsPast) {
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
      Text(title).letters(.question)
      if let advice { Text(advice).letters(.label).foregroundStyle(Quiet()) }
      if let tryAgain {
        Button(words("Try again")) { Task { await tryAgain() } }
          .buttonStyle(.glass).letters(.label).padding(.top, 8)
      }
    }
    .multilineTextAlignment(.center)
    .padding(.horizontal, 32)
  }
}
