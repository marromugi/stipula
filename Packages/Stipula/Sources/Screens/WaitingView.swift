import Stipula
import SwiftUI

struct WaitingView: View {
  let desk: Desk

  /// Nothing waits, as far as the server says right now.
  private var isClear: Bool { desk.isRead && desk.unread == nil && desk.waiting == 0 }
  private var started: [OpenTask] { desk.tasks.filter { Standing(of: $0) == .started } }

  var body: some View {
    List {
      if desk.waiting > 0 { UnreadRow(desk: desk) }
      // First, as they are gone after some minutes.
      ForEach(desk.asking, id: \.id) { AskingRow(asking: $0, desk: desk).plainRow() }
      ForEach(desk.questions, id: \.id) { question in
        NavigationLink(value: question) { QuestionRow(question: question, desk: desk) }
          .plainRow()
      }
      if desk.waiting == 0 {
        NothingView(
          desk: desk, title: words("Nothing waits for you"),
          advice: words("Questions from your agents show up here.")
        )
        .frame(maxWidth: .infinity, minHeight: 260)
        .bareRow()
        if !started.isEmpty {
          Heading(title: Standing.started.title, count: started.count)
          ForEach(started, id: \.task.id) { TaskRow(open: $0) }
        }
      }
    }
    .onBackdrop(isLit: desk.waiting > 0)
    .safeAreaBar(edge: .top) {
      ScreenTitle(
        title: Place.waiting.title,
        caption: isClear ? "ALL CLEAR" : "WAITING FOR YOU"
      ) {
        if isClear || desk.waiting > 0 {
          WaitingCount(count: desk.waiting)
        }
      }
    }
    .placesBar(waiting: desk.waiting)
    .navigationTitle(Place.waiting.title)
    #if os(iOS)
      .toolbarVisibility(.hidden, for: .navigationBar)
    #endif
    .navigationDestination(for: Question.self) { QuestionView(question: $0, desk: desk) }
    .navigationDestination(for: String.self) {
      TaskView(task: OpenedTask($0, desk: desk), desk: desk)
    }
    .refreshable { await desk.refresh() }
  }
}

private struct WaitingCount: View {
  let count: Int
  @Environment(\.colorScheme) private var colorScheme

  /// Dark enough to read on white, where the signal itself is too light for a letter.
  private var lit: Color {
    colorScheme == .dark ? .signal : Color(red: 0.89, green: 0.31, blue: 0.06)
  }

  var body: some View {
    Text(verbatim: "\(count)")
      .font(.system(size: 68, weight: .semibold).width(.condensed))
      .frame(height: 50)
      .foregroundStyle(count > 0 ? lit : .secondary)
      .contentTransition(.numericText())
  }
}

private struct QuestionRow: View {
  let question: Question
  let desk: Desk

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      QuestionKind(question: question)
      Text(question.words).font(.body.bold()).lineLimit(3)
      Text(desk.title(of: question.task) ?? question.task)
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}

/// Whether a question asks to go ahead with what can't be taken back.
struct QuestionKind: View {
  let question: Question

  var body: some View {
    if question.kind == .approval {
      VStack(alignment: .leading, spacing: 5) {
        Tag(text: words("Needs your approval"))
        Text(words("This spends money or can’t be undone.")).font(.caption.bold())
          .fixedSize(horizontal: false, vertical: true)
      }
    } else {
      Text(words("Question")).font(.caption.bold()).foregroundStyle(.secondary)
    }
  }
}

private struct AskingRow: View {
  let asking: Asking
  let desk: Desk
  @State private var isAllowing = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(words("An agent wants to connect"))
        .font(.caption.bold()).foregroundStyle(.secondary)
      HStack(spacing: 16) {
        Text(asking.code)
          .font(.system(size: 46, weight: .semibold).width(.condensed))
          .fixedSize()
          .accessibilityLabel(asking.code.map(String.init).joined(separator: " "))
        VStack(alignment: .leading, spacing: 2) {
          Text(asking.name).font(.subheadline.bold())
          Text(words("Allow it only if the page you opened shows this number."))
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      AgentOrigin(domain: asking.domain, host: asking.host)
      HStack(spacing: 10) {
        Button {
          Task { await desk.refuse(asking) }
        } label: {
          Text(words("Refuse")).frame(maxWidth: .infinity, minHeight: 30)
        }
        // Rows move when others ask, so a tap alone could let in another agent.
        Button {
          isAllowing = true
        } label: {
          Text(words("Allow")).frame(maxWidth: .infinity, minHeight: 30)
        }
        .confirmationDialog(
          words("Allow \(asking.name)?"), isPresented: $isAllowing, titleVisibility: .visible
        ) {
          Button(words("Allow")) { Task { await desk.allow(asking) } }
        } message: {
          Text(words("Its number is \(asking.code)."))
        }
      }
      .font(.subheadline.bold())
      .buttonStyle(.glass)
      .disabled(desk.busy.contains(.asking(asking.id)))
    }
    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
  }
}

/// Who an agent is, as far as anyone has checked.
struct AgentOrigin: View {
  let domain: String?
  let host: String

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if let domain {
        Label(words("Published by \(domain)"), systemImage: "checkmark.seal")
      } else {
        Label(
          words("It gave this name itself. Nobody has checked it."),
          systemImage: "questionmark.circle")
      }
      Label(words("Access goes to \(host)"), systemImage: "arrow.right.circle")
    }
    .font(.caption)
    .foregroundStyle(.secondary)
    .fixedSize(horizontal: false, vertical: true)
  }
}
