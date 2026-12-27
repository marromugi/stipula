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
            .font(.footnote).foregroundStyle(.secondary)
            .bareRow()
        }
        sections(of: reading)
      }
    }
    .overlay {
      if task.reading == nil {
        if task.isUnread {
          Notice(title: words("Couldn’t read this task")) { await task.refresh() }
        } else {
          ProgressView()
        }
      }
    }
    .onBackdrop(isLit: desk.waiting > 0)
    .placesBar(waiting: desk.waiting)
    .navigationTitle(task.id)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      if let state = task.reading?.task.state, state == .proposed || state == .ready {
        Menu(words("More"), systemImage: "ellipsis") {
          Button(words("Drop"), systemImage: "xmark", role: .destructive) { isDropping = true }
        }
        .disabled(desk.busy.contains(.task(task.id)))
        .confirmationDialog(
          words("Drop this task?"), isPresented: $isDropping, titleVisibility: .visible
        ) {
          Button(words("Drop"), role: .destructive) { Task { await task.drop() } }
        } message: {
          Text(words("It ends undone, and whoever is on it is taken off."))
        }
      }
    }
    .whileLookedAt {
      await task.refresh()
      return !task.isUnread
    }
    .refreshable { await task.refresh() }
  }

  @ViewBuilder private func sections(of reading: TaskReading) -> some View {
    Text(reading.task.title).font(.mincho(22, relativeTo: .title2)).lineSpacing(5)
      .bareRow()
    let questions = desk.questions.filter { $0.task == task.id }
    ForEach(questions, id: \.id) { question in
      // A link in a row would get the row's own arrow beside the button.
      ZStack {
        NavigationLink {
          QuestionView(question: question, desk: desk)
        } label: {
          EmptyView()
        }
        .opacity(0)
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(words("Waits for your answer"))
            if questions.count > 1 { Text(question.words).font(.caption.bold()).lineLimit(1) }
          }
          Spacer()
          Image(systemName: "chevron.right").font(.footnote.bold())
        }
        .font(.subheadline.weight(.heavy)).foregroundStyle(.black)
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(.signal, in: .rect(cornerRadius: 23))
        .accessibilityHidden(true)
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel(words("Waits for your answer"))
      .accessibilityValue(questions.count > 1 ? question.words : "")
      .bareRow()
    }
    if reading.task.state == .proposed {
      Button(words("Accept")) { Task { await task.accept() } }
        .buttonStyle(SignalButtonStyle())
        .disabled(desk.busy.contains(.task(task.id)))
        .bareRow()
    }
    if let holder = reading.holder {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: 28) { facts(of: holder) }
        VStack(alignment: .leading, spacing: 8) { facts(of: holder) }
      }
      .plainRow()
      if let link = holder.url.flatMap(URL.init(string:)), link.scheme == "https" {
        Link(words("Open its session"), destination: link).font(.footnote.bold()).plainRow()
      }
    }
    Text(reading.task.words).font(.subheadline).lineSpacing(4).textSelection(.enabled)
      .bareRow()
    ForEach(reading.waits, id: \.id) { WaitLabel(wait: $0).bareRow() }
    if !reading.decisions.isEmpty {
      Heading(title: words("Decisions"), count: reading.decisions.count)
      ForEach(reading.decisions, id: \.id) { decision in
        VStack(alignment: .leading, spacing: 3) {
          Text(decision.what).font(.subheadline.bold())
          Text(decision.why).font(.caption).foregroundStyle(.secondary)
        }
        .plainRow()
      }
    }
    Heading(title: words("History"), count: reading.history.count)
    ForEach(reading.history.reversed(), id: \.seq) { event in
      HStack(alignment: .firstTextBaseline, spacing: 14) {
        Text(Date(milliseconds: event.at).stamp)
          .font(.condensed(.footnote)).foregroundStyle(.secondary)
          .frame(minWidth: 44, alignment: .leading)
        VStack(alignment: .leading, spacing: 3) {
          Text(event.title).font(.subheadline.bold())
          if let detail = event.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
      }
      .accessibilityElement(children: .combine)
      .plainRow()
    }
  }

  @ViewBuilder private func facts(of holder: Holder) -> some View {
    Fact(name: words("On it"), value: holder.place)
    if let branch = holder.branch { Fact(name: words("Branch"), value: branch) }
    Fact(name: words("Last seen"), value: Date(milliseconds: holder.lastSeen).ago)
  }
}

private struct Fact: View {
  let name: String
  let value: String

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(name).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.condensed(.callout))
    }
    .accessibilityElement(children: .combine)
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
