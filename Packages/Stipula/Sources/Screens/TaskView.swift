import Stipula
import SwiftUI

struct TaskView: View {
  @State private var task: OpenedTask
  private let desk: Desk
  @State private var isDropping = false

  init(task: OpenedTask, desk: Desk) {
    _task = State(initialValue: task)
    self.desk = desk
  }

  var body: some View {
    List {
      if let reading = task.reading {
        if task.isUnread {
          Label(words("Couldn’t read this task"), systemImage: "exclamationmark.triangle")
            .font(.subheadline).foregroundStyle(.secondary)
        }
        sections(of: reading)
      }
    }
    .overlay {
      if task.reading == nil {
        if task.isUnread {
          ContentUnavailableView {
            Label(words("Couldn’t read this task"), systemImage: "exclamationmark.triangle")
          } actions: {
            Button(words("Try again")) { Task { await task.refresh() } }
          }
        } else {
          ProgressView()
        }
      }
    }
    .navigationTitle(task.id)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .whileLookedAt {
      await task.refresh()
      return !task.isUnread
    }
    .refreshable { await task.refresh() }
  }

  @ViewBuilder private func sections(of reading: TaskReading) -> some View {
    Section {
      Text(reading.task.title).font(.headline)
      Text(reading.task.words).textSelection(.enabled)
      if let holder = reading.holder {
        LabeledContent(words("On it"), value: holder.place)
        if let branch = holder.branch { LabeledContent(words("Branch"), value: branch) }
        LabeledContent(words("Last seen"), value: Date(milliseconds: holder.lastSeen).ago)
        if let link = holder.url.flatMap(URL.init(string:)), link.scheme == "https" {
          Link(words("Open its session"), destination: link)
        }
      }
      ForEach(reading.waits, id: \.id) { WaitLabel(wait: $0) }
    }
    if reading.task.state == .proposed || reading.task.state == .ready {
      Section {
        if reading.task.state == .proposed {
          Button(words("Accept")) { Task { await task.accept() } }
        }
        Button(words("Drop"), role: .destructive) { isDropping = true }
          .confirmationDialog(
            words("Drop this task?"), isPresented: $isDropping, titleVisibility: .visible
          ) {
            Button(words("Drop"), role: .destructive) { Task { await task.drop() } }
          } message: {
            Text(words("It ends undone, and whoever is on it is taken off."))
          }
      }
      .disabled(desk.busy.contains(.task(task.id)))
    }
    if !reading.decisions.isEmpty {
      Section(words("Decisions")) {
        ForEach(reading.decisions, id: \.id) { decision in
          VStack(alignment: .leading, spacing: 4) {
            Text(decision.what)
            Text(decision.why).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }
    Section(words("History")) {
      ForEach(reading.history.reversed(), id: \.seq) { event in
        VStack(alignment: .leading, spacing: 4) {
          Text(event.title).font(.subheadline)
          if let detail = event.detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
          Text(Date(milliseconds: event.at).ago).font(.caption).foregroundStyle(.tertiary)
        }
      }
    }
  }
}

struct WaitLabel: View {
  let wait: Wait

  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: 2) {
        if let title { Text(title) }
        Text(wait.why)
      }
    } icon: {
      Image(systemName: image)
    }
    .font(.caption)
    .foregroundStyle(.secondary)
  }

  private var title: String? {
    if wait.isBroken { return words("\(wait.onTask ?? "") was dropped") }
    if let task = wait.onTask { return words("Waits for \(task)") }
    return wait.until.map {
      words(
        "Waits until \(Date(milliseconds: $0).formatted(date: .abbreviated, time: .shortened))")
    }
  }
  private var image: String {
    if wait.isBroken { return "exclamationmark.triangle" }
    return wait.onTask == nil ? "calendar" : "hourglass"
  }
}
