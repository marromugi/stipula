import Stipula
import SwiftUI

/// Every project as a box, those that wait for the person first.
struct ProjectsView: View {
  let desk: Desk
  @State private var isAdding = false

  private var asked: [Project] { desk.projects.filter { !desk.questions(in: $0).isEmpty } }
  private var others: [Project] { desk.projects.filter { desk.questions(in: $0).isEmpty } }

  var body: some View {
    Cards(desk: desk) {
      ScreenTitle(title: Place.projects.title) {
        NavigationLink(value: Screen.agents) { RoundLabel(glyph: .agent) }
          .accessibilityLabel(words("Agents"))
        Button {
          isAdding = true
        } label: {
          RoundLabel(glyph: .add)
        }
        .accessibilityLabel(words("New project"))
        .disabled(!desk.isRead)
      }
      .buttonStyle(.plain)
      if desk.projects.isEmpty {
        NothingView(
          desk: desk, title: words("No projects"),
          advice: words("Add a project, then a task for an agent to start on.")
        )
        .frame(maxWidth: .infinity, minHeight: 420)
      } else {
        UnreadLabel(desk: desk)
        ForEach(asked, id: \.id) { ProjectBox(project: $0, desk: desk) }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
          ForEach(others, id: \.id) { ProjectBox(project: $0, desk: desk) }
        }
      }
    }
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
}

private struct ProjectBox: View {
  let project: Project
  let desk: Desk

  var body: some View {
    let startable = desk.tasks(in: project, .startable).count
    NavigationLink(value: Screen.project(project.id)) {
      VStack(alignment: .leading) {
        HStack(alignment: .top) {
          Text(project.name).font(.callout.weight(.semibold)).lineLimit(2).padding(.top, 3)
          Spacer(minLength: 0)
          if startable > 0 {
            Text(verbatim: "\(startable)")
              .font(.caption.weight(.semibold))
              .padding(.horizontal, 8).frame(minWidth: 26, minHeight: 26)
              .background(.primary.opacity(0.1), in: .capsule)
              .accessibilityLabel(words("\(String(startable)) can be started"))
          }
        }
        Spacer(minLength: 12)
        HStack(spacing: 8) {
          Dot(meaning: state.meaning)
          Text(state.title).font(.footnote.weight(.semibold))
        }
      }
      .multilineTextAlignment(.leading)
      .padding(.leading, 20).padding(.trailing, 14).padding(.top, 14).padding(.bottom, 16)
      .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
      .contentShape(.rect)
      .card(isPressed: true)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
  }

  /// The one thing about it that matters most now.
  private var state: (meaning: Meaning?, title: String) {
    let asked = desk.questions(in: project).count
    let started = desk.tasks(in: project, .started).count
    let proposed = desk.tasks(in: project, .proposed).count
    if asked > 0 { return (.waiting, words("\(String(asked)) waiting for you")) }
    if started > 0 { return (.working, words("\(String(started)) being worked on")) }
    if proposed > 0 { return (nil, words("\(String(proposed)) proposed")) }
    return (nil, words("Nothing going on"))
  }
}

struct ProjectView: View {
  let id: String
  let desk: Desk
  @State private var isAdding = false
  @State private var showsWaiting = false

  var body: some View {
    let project = desk.projects.first { $0.id == id }
    Cards(desk: desk) {
      UnreadLabel(desk: desk)
      if let project {
        ForEach(desk.questions(in: project), id: \.id) { question in
          NavigationLink(value: Screen.task(question.task)) {
            VStack(alignment: .leading, spacing: 8) {
              HStack(spacing: 8) {
                Dot(meaning: .waiting)
                Text(words("Waiting for you"))
              }
              .font(.subheadline.weight(.semibold))
              QuestionWords(question: question)
              Text(desk.title(of: question.task) ?? question.task)
                .font(.footnote).foregroundStyle(Quiet())
            }
            .multilineTextAlignment(.leading)
            .padding(20)
            .contentShape(.rect)
            .card(34, isPressed: true)
          }
          .buttonStyle(.plain)
        }
        tasks(of: project)
      }
    }
    .overlay {
      if let project, desk.tasks.allSatisfy({ $0.task.project != project.id }) {
        NothingView(
          desk: desk, title: words("No open tasks"),
          advice: words("Add a task for an agent to start on."))
      }
    }
    .placesBar(desk)
    .navigationTitle(project?.name ?? id)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      Button(words("New task"), systemImage: "plus") { isAdding = true }.disabled(!desk.isRead)
    }
    .sheet(isPresented: $isAdding) {
      NavigationStack { NewTaskView(desk: desk, project: id) }.tint(.primary)
    }
    .refreshable { await desk.refresh() }
  }

  @ViewBuilder private func tasks(of project: Project) -> some View {
    let started = desk.tasks(in: project, .started)
    if !started.isEmpty {
      Heading(title: Standing.started.title, count: started.count)
      ForEach(started, id: \.task.id) { StartedRow(open: $0, desk: desk) }
    }
    ForEach([Standing.proposed, .startable], id: \.self) { standing in
      let tasks = desk.tasks(in: project, standing)
      if !tasks.isEmpty {
        Heading(title: standing.title, count: tasks.count)
        TaskList(tasks: tasks)
      }
    }
    let waiting = desk.tasks(in: project, .waiting)
    if !waiting.isEmpty {
      if showsWaiting || waiting.contains(where: { $0.waits.contains(where: \.isBroken) }) {
        Heading(title: Standing.waiting.title, count: waiting.count)
        TaskList(tasks: waiting)
      } else {
        Button {
          showsWaiting = true
        } label: {
          Text(verbatim: "\(words("Not ready to start")) \(waiting.count)")
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.glass)
        .frame(maxWidth: .infinity)
      }
    }
  }
}

/// Tasks under each other on one card.
struct TaskList: View {
  let tasks: [OpenTask]

  var body: some View {
    VStack(spacing: 0) {
      ForEach(tasks, id: \.task.id) { open in
        if open.task.id != tasks.first?.task.id { Divider().padding(.horizontal, 20) }
        NavigationLink(value: Screen.task(open.task.id)) { RowLabel(title: open.task.title) }
          .buttonStyle(.plain)
      }
    }
    .card()
  }
}
