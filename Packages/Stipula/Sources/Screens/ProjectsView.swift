import Stipula
import SwiftUI

/// Every project as a box, those that wait for the person first.
struct ProjectsView: View {
  let desk: Desk
  @State private var isAdding = false

  var body: some View {
    let asked = desk.projects.filter { !desk.questions(in: $0).isEmpty }
    let others = desk.projects.filter { desk.questions(in: $0).isEmpty }
    Cards(tone: .none) {
      ScreenTitle(title: Place.projects.title) {
        NavigationLink(value: Screen.agents) { RoundLabel(glyph: .agent) }
          .accessibilityLabel(words("Agents"))
      }
      if desk.projects.isEmpty {
        NothingView(
          desk: desk, title: words("No projects"),
          advice: words("Add a project, then a task for an agent to start on.")
        )
        .frame(maxWidth: .infinity, minHeight: 260)
      } else {
        UnreadLabel(desk: desk)
      }
      if desk.isRead {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
          ForEach(asked + others, id: \.id) { ProjectBox(project: $0, desk: desk) }
          addBox
        }
      }
    }
    .buttonStyle(.plain)
    .placesBar(desk)
    .opensScreens(desk)
    .navigationTitle(Place.projects.title)
    #if os(iOS)
      .toolbarVisibility(.hidden, for: .navigationBar)
    #endif
    .sheet(isPresented: $isAdding) {
      NavigationStack { NewProjectView(desk: desk) }.tint(.primary)
    }
    .refreshable { await desk.refresh() }
  }

  private var addBox: some View {
    Button {
      isAdding = true
    } label: {
      VStack(alignment: .leading) {
        Icon(.add, size: 20).keepsInShape().frame(width: 42, height: 42)
        Spacer(minLength: 12)
        Text(words("New project")).letters(.row)
      }
      .foregroundStyle(Quiet())
      .padding(16)
      .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading)
      .contentShape(.rect)
      .overlay {
        RoundedRectangle(cornerRadius: 28)
          .strokeBorder(.primary.opacity(0.3), style: .init(lineWidth: 1.5, dash: [5, 5]))
      }
    }
  }
}

private struct ProjectBox: View {
  let project: Project
  let desk: Desk

  var body: some View {
    let startable = desk.tasks(in: project, .startable).count
    NavigationLink(value: Screen.project(project.id)) {
      VStack(alignment: .leading) {
        HStack(alignment: .top) {
          ProjectMark(project, size: 42).accessibilityHidden(true)
          Spacer(minLength: 0)
          if startable > 0 {
            Text(verbatim: "\(startable)").letters(.label).foregroundStyle(Quiet())
              .accessibilityLabel(words("\(String(startable)) can be started"))
          }
        }
        Spacer(minLength: 12)
        VStack(alignment: .leading, spacing: 4) {
          Text(project.name).letters(.row).lineLimit(2)
          if let state {
            HStack(spacing: 6) {
              Dot(meaning: state.meaning)
              Text(state.title).letters(.caption).foregroundStyle(Quiet())
            }
          }
        }
      }
      .multilineTextAlignment(.leading)
      .padding(16)
      .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading)
      .contentShape(.rect)
      .card()
    }
    .accessibilityElement(children: .combine)
  }

  /// The one thing about it that matters most now.
  private var state: (meaning: Paint, title: String)? {
    if !desk.questions(in: project).isEmpty { return (.waiting, words("Waiting for you")) }
    if !desk.tasks(in: project, .started).isEmpty { return (.working, words("Being worked on")) }
    if !desk.tasks(in: project, .proposed).isEmpty { return (.proposed, words("Proposed")) }
    return nil
  }
}

struct ProjectView: View {
  private enum Part { case started, proposed, startable }

  let id: String
  let desk: Desk
  @State private var part: Part
  @State private var isAdding = false
  @State private var isChoosingLook = false

  /// Opens at the first part that has something in it.
  init(id: String, desk: Desk) {
    self.id = id
    self.desk = desk
    let project = desk.projects.first { $0.id == id }
    let has = { (standing: Standing) in
      project.map { !desk.tasks(in: $0, standing).isEmpty } ?? false
    }
    _part = State(
      initialValue: has(.started) ? .started : has(.proposed) ? .proposed : .startable)
  }

  var body: some View {
    let project = desk.projects.first { $0.id == id }
    Cards(tone: tone) {
      UnreadLabel(desk: desk)
      if let project {
        let questions = desk.questions(in: project)
        if !questions.isEmpty {
          Rows(items: questions, id: \.id) { question in
            NavigationLink(value: Screen.task(question.task)) {
              Row(title: question.words, caption: desk.title(of: question.task), end: .chevron) {
                Dot(meaning: .waiting).frame(width: 32)
              }
            }
            .buttonStyle(.plain)
            .accessibilityHint(words("Waiting for you"))
          }
        }
        parts(of: project)
      }
    }
    .placesBar(desk)
    .titled(project?.name ?? id) {
      Button {
        isChoosingLook = true
      } label: {
        HStack(spacing: 9) {
          ProjectMark(project, size: 26).accessibilityHidden(true)
          Text(project?.name ?? id).letters(.question).lineLimit(1)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .disabled(project == nil)
      .accessibilityHint(words("Choose its icon"))
    }
    .toolbar {
      Button(words("New task"), systemImage: "plus") { isAdding = true }.disabled(!desk.isRead)
    }
    .sheet(isPresented: $isAdding) {
      NavigationStack { NewTaskView(desk: desk, project: id) }.tint(.primary)
    }
    .sheet(isPresented: $isChoosingLook) {
      if let project {
        NavigationStack { LookView(project: project, desk: desk) }.tint(.primary)
      }
    }
    .refreshable { await desk.refresh() }
  }

  private var tone: Tone {
    switch part {
    case .started: .working
    case .proposed: .proposed
    case .startable: .none
    }
  }

  @ViewBuilder private func parts(of project: Project) -> some View {
    let started = desk.tasks(in: project, .started)
    let proposed = desk.tasks(in: project, .proposed)
    let held = desk.tasks(in: project, .waiting)
    // What it waits for will never be done, so it needs the person.
    let stuck = held.filter { $0.waits.contains(where: \.isBroken) }
    let waiting = held.filter { !$0.waits.contains(where: \.isBroken) }
    let startable = stuck + desk.tasks(in: project, .startable)
    Tabs(
      items: [
        .init(
          part: .started, title: words("Being worked on"), paint: .working, count: started.count),
        .init(part: .proposed, title: words("Proposed"), paint: .proposed, count: proposed.count),
        .init(
          part: .startable, title: words("Can be started"), paint: nil, count: startable.count),
      ], open: $part)
    switch part {
    case .started:
      if started.isEmpty {
        nothing(words("Nothing is being worked on"))
      } else {
        Rows(items: started, id: \.task.id) { open in
          StartedRow(open: open, desk: desk) {
            Icon(Glyph(place: open.holder?.place ?? ""), size: 21).keepsInShape()
              .foregroundStyle(Paint.working).frame(width: 32)
          }
        }
      }
    case .proposed:
      if proposed.isEmpty {
        nothing(words("Nothing is proposed"))
      } else {
        Rows(items: proposed, id: \.task.id) { open in
          ProposedRow(open: open, desk: desk) { KindMark(kind: open.task.kind) }
        }
      }
    case .startable:
      if startable.isEmpty && waiting.isEmpty {
        nothing(words("Nothing can be started"), words("Add a task for an agent to start on."))
      }
      if !startable.isEmpty { TaskList(tasks: startable, desk: desk) }
      if !waiting.isEmpty {
        Heading(title: Standing.waiting.title)
        TaskList(tasks: waiting, desk: desk)
      }
    }
  }

  private func nothing(_ title: String, _ advice: String? = nil) -> some View {
    NothingView(desk: desk, title: title, advice: advice)
      .frame(maxWidth: .infinity, minHeight: 260)
  }
}

/// Tasks no one is on, each with what holds it up.
struct TaskList: View {
  let tasks: [OpenTask]
  let desk: Desk

  var body: some View {
    Rows(items: tasks, id: \.task.id) { open in
      NavigationLink(value: Screen.task(open.task.id)) {
        Row(title: open.task.title, caption: caption(of: open), end: .chevron) {
          KindMark(kind: open.task.kind)
        }
      }
      .buttonStyle(.plain)
    }
  }

  /// One that will never end by itself matters more than the others.
  private func caption(of open: OpenTask) -> String? {
    (open.waits.first(where: \.isBroken) ?? open.waits.first).flatMap(desk.title(of:))
  }
}
