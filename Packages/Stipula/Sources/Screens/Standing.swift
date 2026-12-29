import Foundation
import Stipula

/// Where an open task stands, in the order the person cares.
enum Standing {
  case asked, started, proposed, startable, waiting

  init(of open: OpenTask) {
    self =
      if open.isAsked {
        .asked
      } else if open.task.state == .proposed {
        .proposed
      } else if open.holder != nil {
        .started
      } else if open.isStartable {
        .startable
      } else {
        .waiting
      }
  }
  var title: String {
    switch self {
    case .asked: words("Waiting for you")
    case .started: words("Being worked on")
    case .proposed: words("Proposed")
    case .startable: words("Can be started")
    case .waiting: words("Not ready to start")
    }
  }
}

extension OpenTask {
  /// What it waits for will never be done, so it needs the person.
  var isStuck: Bool { waits.contains(where: \.isBroken) }
}

extension Desk {
  /// The project a task is in, by the name the person gave it.
  func project(of task: String) -> Project? {
    projects.first { task.hasPrefix("\($0.id)-") }
  }
  /// What a wait is on, by its title, or by its id until that is read.
  func title(of wait: Wait) -> String? {
    if let task = wait.onTask {
      let name = title(of: task) ?? task
      return wait.isBroken ? words("“\(name)” was dropped") : words("Waits for “\(name)”")
    }
    return wait.until.map {
      let date = Date(milliseconds: $0).formatted(date: .abbreviated, time: .shortened)
      return words("Waits until \(date)")
    }
  }
  func tasks(in project: Project, _ standing: Standing) -> [OpenTask] {
    tasks.filter { $0.task.project == project.id && Standing(of: $0) == standing }
  }
  /// What can be started, after what is stuck.
  func startable(in project: Project) -> [OpenTask] {
    tasks(in: project, .waiting).filter(\.isStuck) + tasks(in: project, .startable)
  }
  func questions(in project: Project) -> [Question] {
    questions.filter { self.project(of: $0.task)?.id == project.id }
  }
}
