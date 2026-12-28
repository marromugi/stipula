import Stipula

/// Where an open task stands, in the order the person cares.
enum Standing: CaseIterable {
  case started, proposed, startable, waiting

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
    case .waiting: words("Not ready to start")
    }
  }
}

extension Desk {
  /// The project a task is in, by the name the person gave it.
  func project(of task: String) -> Project? {
    projects.first { task.hasPrefix("\($0.id)-") }
  }
  /// The project and the task that a question comes from.
  func origin(of task: String) -> String {
    [project(of: task)?.name, title(of: task) ?? task].compactMap(\.self).joined(separator: " · ")
  }
  /// One that only waits for an answer is shown with its question.
  func tasks(in project: Project, _ standing: Standing) -> [OpenTask] {
    tasks.filter {
      $0.task.project == project.id && Standing(of: $0) == standing
        && !(standing == .waiting && $0.isAsked)
    }
  }
  func questions(in project: Project) -> [Question] {
    questions.filter { self.project(of: $0.task)?.id == project.id }
  }
}
