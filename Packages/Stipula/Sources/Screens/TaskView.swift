import Stipula
import SwiftUI

struct TaskView: View {
  let task: String
  let desk: Desk
  @State private var reading: TaskReading?
  @State private var isUnread = false
  @State private var isDropping = false

  var body: some View {
    List {
      if let reading { sections(of: reading) }
    }
    .overlay {
      if reading == nil {
        if isUnread {
          ContentUnavailableView {
            Label(words("Couldn’t read this task"), systemImage: "exclamationmark.triangle")
          } actions: {
            Button(words("Try again")) { Task { await read() } }
          }
        } else {
          ProgressView()
        }
      }
    }
    .navigationTitle(task)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .task(id: task) { await read() }
    .refreshable { await read() }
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
          Button(words("Accept")) { change { await desk.accept(task) } }
        }
        Button(words("Drop"), role: .destructive) { isDropping = true }
          .confirmationDialog(
            words("Drop this task?"), isPresented: $isDropping, titleVisibility: .visible
          ) {
            Button(words("Drop"), role: .destructive) { change { await desk.drop(task) } }
          } message: {
            Text(words("It ends undone, and whoever is on it is taken off."))
          }
      }
      .disabled(desk.busy.contains(.task(task)))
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

  private func read() async {
    isUnread = false
    let read = await desk.read(task)
    guard !Task.isCancelled else { return }
    if let read { reading = read } else { isUnread = true }
  }
  private func change(_ act: @escaping () async -> Void) {
    Task {
      await act()
      await read()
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
