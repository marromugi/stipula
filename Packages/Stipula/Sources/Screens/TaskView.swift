import Stipula
import SwiftUI

/// One task: how it stands, what that asks for, its words, and the rest in a sheet.
struct TaskView: View {
  @State private var task: OpenedTask
  private let desk: Desk
  @State private var isDropping = false
  @State private var part: TaskPart?

  init(task: OpenedTask, desk: Desk) {
    _task = State(initialValue: task)
    self.desk = desk
  }

  var body: some View {
    Cards(tone: status?.tone ?? .none, isBare: true) {
      if let reading = task.reading {
        if task.isUnread {
          Label(words("Couldn’t read this task"), systemImage: "exclamationmark.triangle")
            .letters(.label).foregroundStyle(Quiet())
        }
        VStack(alignment: .leading, spacing: 20) {
          name(of: reading)
          if reading.holder != nil, let needs = reading.note?.needs { NeedsCard(needs: needs) }
          now(in: reading)
        }
        .padding(.horizontal, 6)
        ForEach(questions, id: \.id) { question in
          VStack(alignment: .leading, spacing: 16) {
            QuestionWords(question: question).textSelection(.enabled)
            AnswerView(question: question, desk: desk)
          }
          .padding(18)
          .card()
        }
        content(of: reading)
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
    .safeAreaBar(edge: .bottom) { if let reading = task.reading { bar(for: reading) } }
    #if os(iOS)
      .toolbarVisibility(.hidden, for: .tabBar)
    #endif
    .titled(status?.title ?? desk.title(of: task.id) ?? task.id) {
      if let status {
        HStack(spacing: 8) {
          Dot(meaning: status.meaning)
          Text(status.title)
        }
        .letters(.row)
        // The words of the task go by behind it.
        .padding(.horizontal, 14).padding(.vertical, 7)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine)
      }
    }
    .toolbar {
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
      if let reading = task.reading {
        PartSheet(reading: reading, part: part).liesOnTop()
      }
    }
    .whileLookedAt {
      await task.refresh()
      return !task.isUnread
    }
    .refreshable { await task.refresh() }
  }

  private var questions: [Question] { desk.questions.filter { $0.task == task.id } }
  private var status: Status? {
    task.reading.map { Status(of: $0, isAsked: !questions.isEmpty) }
  }

  private func name(of reading: TaskReading) -> some View {
    let project = desk.project(of: reading.task.id)
    return HStack(alignment: .top, spacing: 14) {
      ProjectMark(project).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 6) {
        Text(reading.task.title).letters(.title).fontWeight(.semibold).lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        HStack(spacing: 14) {
          if let project { Text(project.name) }
          if let holder = reading.holder { BranchLabel(holder: holder) }
        }
        .letters(.caption).foregroundStyle(Quiet())
      }
      .padding(.top, 3)
    }
  }

  /// What is done now, or what kind of work is proposed, unless a question matters more.
  @ViewBuilder private func now(in reading: TaskReading) -> some View {
    if questions.isEmpty {
      if let holder = reading.holder {
        let note = reading.note
        progress(
          words("Progress"), dot: .working, at: note?.at ?? holder.lastSeen,
          note.map { Block.firstPieces(of: $0.words) ?? [Piece(text: $0.words)] }
            ?? [Piece(text: words("It has not said yet what it does."))])
      } else if reading.task.state == .proposed, let kind = reading.task.kind,
        let first = reading.history.first
      {
        progress(kind.title, dot: nil, at: first.at, [])
      }
    }
  }

  private func progress(_ title: String, dot: Paint?, at time: Int64, _ said: [Piece])
    -> some View
  {
    VStack(spacing: 12) {
      Divider()
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
          if let dot { Dot(meaning: dot) }
          Text(title)
          Spacer(minLength: 0)
          Text(Date(milliseconds: time).ago).fixedSize()
        }
        .letters(.caption).foregroundStyle(Quiet())
        if !said.isEmpty { Text(AttributedString(said)).letters(.row).lineSpacing(4).lineLimit(2) }
      }
      .accessibilityElement(children: said.contains { $0.link != nil } ? .contain : .combine)
      Divider()
    }
  }

  /// What it waits for, and then all of its words, which can be long.
  private func content(of reading: TaskReading) -> some View {
    VStack(alignment: .leading, spacing: 24) {
      if !reading.waits.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          ForEach(reading.waits, id: \.id) { WaitLabel(wait: $0, desk: desk) }
        }
      }
      MarkdownText(text: reading.task.words).letters(.row).lineSpacing(6)
        .textSelection(.enabled)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 6).padding(.vertical, 8)
  }

  /// The one thing to do with it, in reach however long its words are, and the rest of it.
  private func bar(for reading: TaskReading) -> some View {
    HStack(spacing: 8) {
      if reading.task.state == .proposed {
        Button(words("Accept")) { Task { await task.accept() } }
          .buttonStyle(BarButtonStyle(isMain: true))
          .disabled(desk.busy.contains(.task(task.id)))
      } else if let holder = reading.holder, let link = holder.sessionPage {
        Link(destination: link) {
          HStack(spacing: 9) {
            Icon(Glyph(place: holder.place), size: 18)
            Text(words("Open its session"))
          }
        }
        .buttonStyle(BarButtonStyle(isMain: questions.isEmpty))
        .accessibilityValue(holder.place)
      } else {
        Spacer(minLength: 0)
      }
      ForEach(TaskPart.allCases) { part in
        Button {
          self.part = part
        } label: {
          part.icon.keepsInShape()
            .frame(width: 48, height: 48)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(part.title)
        .accessibilityShowsLargeContentViewer { Text(part.title) }
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 4)
    // What scrolls is gone before it comes between or under the buttons.
    .background {
      Rectangle().fill(Ink(isOnButton: true))
        .mask {
          VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
              .frame(height: 28)
            Color.black
          }
        }
        // Behind the keyboard too, whose corners are round.
        .ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
    }
  }
}

/// What the developer has to do themselves. They tell the session there, so nothing is pressed here.
private struct NeedsCard: View {
  let needs: String

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Icon(.bell, size: 18).foregroundStyle(Paint.waiting)
        Text(words("For you to do")).letters(.heading).fontWeight(.semibold)
          .accessibilityAddTraits(.isHeader)
      }
      MarkdownText(text: needs).letters(.row).lineSpacing(6).textSelection(.enabled)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(18)
    .card()
    .padding(.horizontal, -6)
  }
}

/// The branch the work is on, which opens once it is on the remote.
private struct BranchLabel: View {
  let holder: Holder

  var body: some View {
    if let branch = holder.branch {
      Group {
        if let page = holder.branchPage {
          Link(destination: page) {
            name(of: branch, opens: true).contentShape(.rect)
          }
          .buttonStyle(.plain)
        } else {
          name(of: branch, opens: false).accessibilityElement(children: .ignore)
        }
      }
      .accessibilityLabel(words("Branch")).accessibilityValue(branch)
    }
  }

  private func name(of branch: String, opens: Bool) -> some View {
    HStack(spacing: 5) {
      Icon(.branch, size: 13)
      Text(branch).lineLimit(1)
      if opens { Image(systemName: "arrow.up.right").imageScale(.small) }
    }
  }
}

/// Lies over what scrolls, so nothing shows through it.
private struct BarButtonStyle: ButtonStyle {
  let isMain: Bool
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .letters(.row).lineLimit(1)
      .foregroundStyle(isMain ? AnyShapeStyle(Ink(isOnButton: true)) : AnyShapeStyle(.primary))
      .padding(.horizontal, 16)
      .frame(maxWidth: .infinity, minHeight: 48)
      .background(
        isMain ? AnyShapeStyle(Ink()) : AnyShapeStyle(Paint(light: 0xE4E4E8, dark: 0x3A3A40)),
        in: .capsule
      )
      .contentShape(.capsule)
      .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
      .background(Ink(isOnButton: true), in: .capsule)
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
  var meaning: Paint? {
    switch self {
    case .asked: .waiting
    case .started: .working
    case .proposed: .proposed
    case .done: .finished
    case .startable, .waiting, .dropped: nil
    }
  }
  var tone: Tone {
    switch self {
    case .asked: .waiting
    case .started: .working
    case .proposed: .proposed
    case .done: .finished
    case .startable, .waiting, .dropped: .none
    }
  }
}

/// What of a task is not needed at first sight.
enum TaskPart: CaseIterable, Identifiable {
  case decisions, history
  var id: Self { self }

  var title: String {
    switch self {
    case .decisions: words("Decisions")
    case .history: words("History")
    }
  }
  @ViewBuilder var icon: some View {
    switch self {
    case .decisions: Icon(.decision).foregroundStyle(Paint.decided)
    case .history: Icon(.history)
    }
  }
}

private struct PartSheet: View {
  let reading: TaskReading
  @State private var part: TaskPart

  init(reading: TaskReading, part: TaskPart) {
    self.reading = reading
    _part = State(initialValue: part)
  }

  var body: some View {
    ScrollView {
      Group {
        switch part {
        case .decisions:
          DecisionList(decisions: reading.decisions, answered: reading.history.questionsAnswered)
        case .history:
          HistoryList(
            events: reading.history.reversed(), answered: reading.history.questionsAnswered)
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
    .letters(.label)
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .padding(4)
    .glassEffect(.regular, in: .capsule)
    .padding(.horizontal, 16).padding(.top, 22)
  }
}

private struct DecisionList: View {
  let decisions: [Decision]
  let answered: [Int: String]

  var body: some View {
    if decisions.isEmpty {
      Notice(title: words("Nothing was decided yet"))
        .frame(maxWidth: .infinity, minHeight: 200)
    }
    VStack(alignment: .leading, spacing: 0) {
      ForEach(decisions, id: \.id) { decision in
        if decision.id != decisions.first?.id { EntryDivider() }
        let choice = Choice(decision)
        Entry(glyph: choice.glyph, paint: choice.paint) {
          VStack(alignment: .leading, spacing: 8) {
            Text(choice.title).letters(.caption).foregroundStyle(Quiet())
            if let question = answered[decision.id] { AnsweredLine(question: question) }
            MarkdownText(text: decision.what).letters(.row).lineSpacing(4)
            if !decision.why.isEmpty {
              Text(words("Why")).letters(.caption).foregroundStyle(Quiet()).padding(.top, 8)
              MarkdownText(text: decision.why).letters(.row).lineSpacing(4)
                .foregroundStyle(Quiet())
            }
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
        if let title = desk.title(of: wait) { Text(title) }
        if !wait.why.isEmpty { Text(wait.why) }
      }
    } icon: {
      Image(systemName: image)
    }
    .letters(.caption)
    .foregroundStyle(Quiet())
  }

  private var image: String {
    if wait.isBroken { return "exclamationmark.triangle" }
    return wait.onTask == nil ? "calendar" : "hourglass"
  }
}
