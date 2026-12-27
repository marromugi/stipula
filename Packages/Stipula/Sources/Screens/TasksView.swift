import Stipula
import SwiftUI

struct TasksView: View {
  let desk: Desk
  @State private var sheet: Adding?

  private enum Adding: String, Identifiable {
    case task, project
    var id: String { rawValue }
  }

  var body: some View {
    List {
      if !desk.tasks.isEmpty { UnreadRow(desk: desk) }
      ForEach(Standing.allCases, id: \.self) { standing in
        let tasks = desk.tasks.filter { Standing(of: $0) == standing }
        if !tasks.isEmpty {
          Heading(title: standing.title, count: tasks.count)
          ForEach(tasks, id: \.task.id) { TaskRow(open: $0) }
        }
      }
    }
    .overlay {
      if desk.tasks.isEmpty {
        NothingView(
          desk: desk, title: words("No open tasks"),
          advice: words("Add a project, then a task for an agent to start on."))
      }
    }
    .onBackdrop(isLit: desk.waiting > 0)
    .safeAreaBar(edge: .top) {
      ScreenTitle(title: Place.tasks.title, caption: "OPEN TASKS") {
        Menu {
          Button(words("New task"), systemImage: "checklist") { sheet = .task }
            .disabled(desk.projects.isEmpty)
          Button(words("New project"), systemImage: "folder") { sheet = .project }
        } label: {
          Image(systemName: "plus").font(.body.weight(.medium)).frame(width: 30, height: 30)
        }
        .buttonStyle(.glass).buttonBorderShape(.circle)
        .accessibilityLabel(words("Add"))
        .disabled(!desk.isRead)
      }
    }
    .placesBar(waiting: desk.waiting)
    .navigationTitle(Place.tasks.title)
    #if os(iOS)
      .toolbarVisibility(.hidden, for: .navigationBar)
    #endif
    .navigationDestination(for: String.self) {
      TaskView(task: OpenedTask($0, desk: desk), desk: desk)
    }
    .sheet(item: $sheet) { sheet in
      NavigationStack {
        switch sheet {
        case .task: NewTaskView(desk: desk)
        case .project: NewProjectView(desk: desk)
        }
      }
      .tint(.primary)
    }
    .refreshable { await desk.refresh() }
  }
}

/// Where an open task stands, in the order the person cares.
enum Standing: CaseIterable {
  case proposed, started, startable, waiting

  init(of open: OpenTask) {
    self =
      if open.task.state == .proposed { .proposed } else if open.holder != nil {
        .started
      } else if open
        .isStartable
      { .startable } else { .waiting }
  }
  var title: String {
    switch self {
    case .proposed: words("Proposed by an agent")
    case .started: words("Being worked on")
    case .startable: words("Can be started")
    case .waiting: words("Waiting")
    }
  }
}

struct TaskRow: View {
  let open: OpenTask

  var body: some View {
    NavigationLink(value: open.task.id) {
      VStack(alignment: .leading, spacing: 4) {
        Text(open.task.title).font(.subheadline.bold())
        HStack(spacing: 8) {
          Text(open.task.id).font(.condensed(.footnote))
          if let holder = open.holder {
            Text(verbatim: "\(holder.place) \(Date(milliseconds: holder.lastSeen).ago)")
              .font(.caption).foregroundStyle(.secondary)
              .accessibilityLabel(
                words("\(holder.place), seen \(Date(milliseconds: holder.lastSeen).ago)"))
          }
          if open.isAsked { Tag(text: words("Waits for your answer")) }
        }
        ForEach(open.waits, id: \.id) { WaitLabel(wait: $0) }
      }
      .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
    .plainRow()
  }
}
