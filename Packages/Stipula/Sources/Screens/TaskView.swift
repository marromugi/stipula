import Stipula
import SwiftUI

/// One task: how it stands, what that asks for, and the rest in a sheet.
struct TaskView: View {
  @State private var task: OpenedTask
  private let desk: Desk
  @State private var isDropping = false
  @State private var part: TaskPart?
  /// How high the words of the task are when all of them show.
  @State private var height: CGFloat = 0
  /// The last event that was here when the task was looked at before. Nothing until it is read.
  @State private var seen: Int?

  init(task: OpenedTask, desk: Desk) {
    _task = State(initialValue: task)
    self.desk = desk
  }

  var body: some View {
    Cards(desk: desk) {
      if let reading = task.reading {
        if task.isUnread {
          Label(words("Couldn’t read this task"), systemImage: "exclamationmark.triangle")
            .font(.footnote).foregroundStyle(Quiet())
        }
        name(of: reading)
        if questions.isEmpty { work(on: reading) }
        ForEach(questions, id: \.id) { question in
          VStack(alignment: .leading, spacing: 16) {
            QuestionWords(question: question).textSelection(.enabled)
            AnswerView(question: question, desk: desk)
          }
          .padding(20)
          .card(34)
        }
        if !questions.isEmpty { sessionLink(of: reading.holder, isMain: false) }
        news(of: reading)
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
    .scrollDismissesKeyboard(.interactively)
    .safeAreaBar(edge: .bottom) { if task.reading != nil { PartsBar(open: $part) } }
    .navigationTitle(status?.title ?? desk.title(of: task.id) ?? task.id)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      .toolbarVisibility(.hidden, for: .tabBar)
    #endif
    .toolbar {
      ToolbarItem(placement: .principal) {
        if let status {
          HStack(spacing: 8) {
            Dot(meaning: status.meaning)
            Text(status.title)
          }
          .font(.subheadline.weight(.semibold))
          .padding(.horizontal, 16).frame(minHeight: 40)
          .glassEffect(.regular, in: .capsule)
          .accessibilityElement(children: .combine)
        }
      }
      if let state = task.reading?.task.state, state == .proposed || state == .ready {
        ToolbarItem(placement: .primaryAction) {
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
    }
    .sheet(item: $part) { part in
      if let reading = task.reading { PartSheet(reading: reading, desk: desk, part: part) }
    }
    .whileLookedAt {
      await task.refresh()
      look()
      return !task.isUnread
    }
    .refreshable { await task.refresh() }
  }

  private var questions: [Question] { desk.questions.filter { $0.task == task.id } }
  private var status: Status? {
    task.reading.map { Status(of: $0, isAsked: !questions.isEmpty) }
  }

  /// Keeps what was here before, and marks what is here now as seen.
  private func look() {
    guard let last = task.reading?.history.last?.seq else { return }
    let key = "seen.\(task.id)"
    if seen == nil { seen = UserDefaults.standard.integer(forKey: key) }
    UserDefaults.standard.set(last, forKey: key)
  }

  private func name(of reading: TaskReading) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(reading.task.title).font(.headline).lineSpacing(4)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      HStack(spacing: 14) {
        if let project = desk.project(of: reading.task.id) {
          HStack(spacing: 5) {
            Icon(.projects, size: 13)
            Text(project.name)
          }
        }
        if let branch = reading.holder?.branch {
          HStack(spacing: 5) {
            Icon(.branch, size: 13)
            Text(branch).lineLimit(1)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(words("Branch")).accessibilityValue(branch)
        }
      }
      .font(.caption).foregroundStyle(Quiet())
    }
    .padding(.horizontal, 8)
  }

  /// What matters while nothing is asked: what is done now, or what it is about.
  @ViewBuilder private func work(on reading: TaskReading) -> some View {
    let state = reading.task.state
    VStack(alignment: .leading, spacing: 14) {
      if let holder = reading.holder {
        let note = desk.past.notes[task.id]
        VStack(alignment: .leading, spacing: 4) {
          Text(
            verbatim:
              "\(words("Doing now")) · \(Date(milliseconds: note?.at ?? holder.lastSeen).ago)"
          )
          .font(.caption).foregroundStyle(Quiet())
          Text(note?.words ?? words("It has not said yet what it does.")).font(
            .callout.weight(.semibold)
          )
          .lineSpacing(4).lineLimit(6)
        }
        sessionLink(of: holder, isMain: true)
      } else {
        MarkdownText(text: reading.task.words).font(.subheadline).lineSpacing(4)
          .textSelection(.enabled)
          .onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: {
            height = $0
          }
          .frame(maxHeight: 260, alignment: .top).clipped()
          // Without it, a line cut through its middle looks like a fault.
          .mask {
            LinearGradient(
              colors: [.black, height > 260 ? .clear : .black],
              startPoint: .init(x: 0.5, y: 0.75), endPoint: .bottom)
          }
        if height > 260 {
          Button(words("Read all of it")) { part = .words }.buttonStyle(WideButtonStyle())
        }
      }
      if state == .proposed {
        Button(words("Accept")) { Task { await task.accept() } }
          .buttonStyle(WideButtonStyle(isMain: true))
          .disabled(desk.busy.contains(.task(task.id)))
      }
      ForEach(reading.waits, id: \.id) { WaitLabel(wait: $0, desk: desk) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(20)
    .card(34)
  }

  @ViewBuilder private func sessionLink(of holder: Holder?, isMain: Bool) -> some View {
    if let holder, let link = holder.url.flatMap(URL.init(string:)), link.scheme == "https" {
      Link(destination: link) {
        HStack(spacing: 9) {
          Icon(Glyph(place: holder.place), size: 18)
          Text(words("Open its session"))
        }
      }
      .buttonStyle(WideButtonStyle(isMain: isMain))
      .accessibilityValue(holder.place)
    }
  }

  @ViewBuilder private func news(of reading: TaskReading) -> some View {
    let all = reading.news(after: seen ?? 0)
    let news = all.prefix(5)
    if let seen, !news.isEmpty {
      Heading(title: seen == 0 ? words("Lately") : words("Since you last looked"))
      VStack(alignment: .leading, spacing: 16) {
        ForEach(news, id: \.seq) { event in
          EventRow(event: event, time: Date(milliseconds: event.at).ago)
        }
        if all.count > news.count {
          Button(words("History")) { part = .history }.buttonStyle(WideButtonStyle())
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(20)
      .card(34)
    }
  }
}

/// How a task stands, in a word.
private enum Status {
  case asked, started, proposed, startable, waiting, done, dropped

  init(of reading: TaskReading, isAsked: Bool) {
    switch reading.task.state {
    case .done: self = .done
    case .dropped: self = .dropped
    case .proposed: self = isAsked ? .asked : .proposed
    case .ready:
      self =
        if isAsked { .asked } else if reading.holder != nil {
          .started
        } else if reading.waits
          .isEmpty
        { .startable } else { .waiting }
    }
  }

  var title: String {
    switch self {
    case .asked: words("Waiting for you")
    case .started: words("Being worked on")
    case .proposed: words("Proposed")
    case .startable: words("Can be started")
    case .waiting: words("Not ready to start")
    case .done: words("Done")
    case .dropped: words("Dropped")
    }
  }
  var meaning: Meaning? {
    switch self {
    case .asked: .waiting
    case .started: .working
    case .done: .finished
    case .proposed, .startable, .waiting, .dropped: nil
    }
  }
}

/// What of a task is not needed at first sight.
enum TaskPart: CaseIterable, Identifiable {
  case words, decisions, history
  var id: Self { self }

  var title: String {
    switch self {
    case .words: Screens.words("Content")
    case .decisions: Screens.words("Decisions")
    case .history: Screens.words("History")
    }
  }
  @ViewBuilder var icon: some View {
    switch self {
    case .words: Icon(.words)
    case .decisions: Icon(.decision).foregroundStyle(Meaning.decided)
    case .history: Icon(.history)
    }
  }
}

private struct PartsBar: View {
  @Binding var open: TaskPart?

  var body: some View {
    HStack(spacing: 0) {
      ForEach(TaskPart.allCases) { part in
        Button {
          open = part
        } label: {
          HStack(spacing: 7) {
            part.icon
            Text(part.title).lineLimit(1)
          }
          .padding(.horizontal, 14).frame(minHeight: 44)
          .contentShape(.capsule)
        }
        .buttonStyle(.plain)
      }
    }
    .font(.footnote.weight(.semibold))
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .padding(4)
    .glassEffect(.regular.interactive(), in: .capsule)
    .padding(.bottom, 4)
  }
}

private struct PartSheet: View {
  let reading: TaskReading
  let desk: Desk
  @State private var part: TaskPart

  init(reading: TaskReading, desk: Desk, part: TaskPart) {
    self.reading = reading
    self.desk = desk
    _part = State(initialValue: part)
  }

  var body: some View {
    ScrollView {
      Group {
        switch part {
        case .words:
          VStack(alignment: .leading, spacing: 14) {
            MarkdownText(text: reading.task.words).font(.subheadline).lineSpacing(4)
              .textSelection(.enabled)
            ForEach(reading.waits, id: \.id) { WaitLabel(wait: $0, desk: desk) }
          }
        case .decisions: DecisionList(decisions: reading.decisions)
        case .history: HistoryList(events: reading.history.reversed())
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 22).padding(.vertical, 12)
    }
    // Each part starts at its top.
    .id(part)
    .safeAreaInset(edge: .top) { tabs }
    .presentationDetents([.large])
    .presentationDragIndicator(.visible)
  }

  private var tabs: some View {
    HStack(spacing: 0) {
      ForEach(TaskPart.allCases) { part in
        Button {
          self.part = part
        } label: {
          HStack(spacing: 7) {
            part.icon
            if part == self.part { Text(part.title).lineLimit(1) }
          }
          .frame(maxWidth: .infinity, minHeight: 44)
          .background(.primary.opacity(part == self.part ? 0.14 : 0), in: .capsule)
          .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(part.title)
        .accessibilityAddTraits(part == self.part ? .isSelected : [])
      }
    }
    .font(.footnote.weight(.semibold))
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .padding(4)
    .glassEffect(.regular, in: .capsule)
    .padding(.horizontal, 16).padding(.top, 22)
  }
}

private struct DecisionList: View {
  let decisions: [Decision]

  var body: some View {
    if decisions.isEmpty {
      Notice(title: words("Nothing was decided yet"))
        .frame(maxWidth: .infinity, minHeight: 200)
    }
    VStack(alignment: .leading, spacing: 16) {
      ForEach(Array(decisions.enumerated()), id: \.element.id) { index, decision in
        if index > 0 { Divider() }
        HStack(alignment: .firstTextBaseline, spacing: 16) {
          Text(verbatim: "\(index + 1)").font(.title3.weight(.semibold)).monospacedDigit()
            .frame(minWidth: 24, alignment: .leading)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            Text(decision.what).font(.subheadline.weight(.semibold))
            Text(decision.why).font(.footnote).foregroundStyle(Quiet())
          }
          .textSelection(.enabled)
        }
      }
    }
  }
}

private struct WaitLabel: View {
  let wait: Wait
  let desk: Desk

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
    .foregroundStyle(Quiet())
  }

  /// Its title, or its id until that is read.
  private func name(of task: String) -> String { desk.title(of: task) ?? task }
  private var title: String? {
    if wait.isBroken { return words("“\(name(of: wait.onTask ?? ""))” was dropped") }
    if let task = wait.onTask { return words("Waits for “\(name(of: task))”") }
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
