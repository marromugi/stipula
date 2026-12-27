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
      UnreadRow(desk: desk)
      ForEach(Standing.allCases, id: \.self) { standing in
        let tasks = desk.tasks.filter { Standing(of: $0) == standing }
        if !tasks.isEmpty {
          Section(standing.title) {
            ForEach(tasks, id: \.task.id) { TaskRow(open: $0) }
          }
        }
      }
    }
    .overlay {
      if desk.tasks.isEmpty {
        NothingView(
          desk: desk, title: words("No open tasks"),
          advice: words("Add a project, then a task for an agent to start on."), image: "checklist")
      }
    }
    .navigationTitle(words("Tasks"))
    .navigationDestination(for: String.self) {
      TaskView(task: OpenedTask($0, desk: desk), desk: desk)
    }
    .toolbar {
      Menu(words("Add"), systemImage: "plus") {
        Button(words("New task"), systemImage: "checklist") { sheet = .task }
          .disabled(desk.projects.isEmpty)
        Button(words("New project"), systemImage: "folder") { sheet = .project }
      }
      .disabled(!desk.isRead)
    }
    .sheet(item: $sheet) { sheet in
      NavigationStack {
        switch sheet {
        case .task: NewTaskView(desk: desk)
        case .project: NewProjectView(desk: desk)
        }
      }
    }
    .refreshable { await desk.refresh() }
  }
}

/// Where an open task stands, in the order the person cares.
private enum Standing: CaseIterable {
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

private struct TaskRow: View {
  let open: OpenTask

  var body: some View {
    NavigationLink(value: open.task.id) {
      VStack(alignment: .leading, spacing: 4) {
        Text(open.task.id).font(.caption.monospaced()).foregroundStyle(.secondary)
        Text(open.task.title)
        if open.isAsked {
          Label(words("Waits for your answer"), systemImage: "questionmark.bubble")
            .font(.caption).foregroundStyle(.tint)
        }
        ForEach(open.waits, id: \.id) { WaitLabel(wait: $0) }
        if let holder = open.holder {
          Label(
            words("\(holder.place), seen \(Date(milliseconds: holder.lastSeen).ago)"),
            systemImage: "person.wave.2"
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }
}
