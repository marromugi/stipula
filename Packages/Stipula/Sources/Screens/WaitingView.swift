import Stipula
import SwiftUI

/// The first screen: what is being worked on, what waits for the person, and what is proposed.
struct WaitingView: View {
  private enum Part { case started, asked, proposed }

  let desk: Desk
  @State private var part = Part.started

  private func tasks(_ standing: Standing) -> [OpenTask] {
    desk.tasks.filter { Standing(of: $0) == standing }
  }

  var body: some View {
    let started = tasks(.started)
    let proposed = tasks(.proposed)
    Cards(tone: tone) {
      Tabs(
        items: [
          .init(
            part: .started, title: words("Being worked on"), paint: .working, count: started.count),
          .init(
            part: .asked, title: words("Waiting for you"), paint: .waiting, count: desk.waiting),
          .init(part: .proposed, title: words("Proposed"), paint: .proposed, count: proposed.count),
        ], open: $part)
      if desk.isRead { UnreadLabel(desk: desk) }
      switch part {
      case .started:
        if started.isEmpty {
          nothing(words("Nothing is being worked on"))
        } else {
          Rows(items: started, id: \.task.id) { open in
            StartedRow(open: open, desk: desk) {
              ProjectMark(desk.project(of: open.task.id))
            }
          }
        }
      case .asked: asked
      case .proposed:
        if proposed.isEmpty {
          nothing(words("Nothing is proposed"))
        } else {
          Rows(items: proposed, id: \.task.id) { open in
            ProposedRow(open: open, desk: desk) { ProjectMark(desk.project(of: open.task.id)) }
          }
        }
      }
    }
    .placesBar(desk)
    .opensScreens(desk)
    .navigationTitle(Place.home.title)
    #if os(iOS)
      .toolbarVisibility(.hidden, for: .navigationBar)
    #endif
    .refreshable { await desk.refresh() }
  }

  private var tone: Tone {
    switch part {
    case .started: .working
    case .asked: .waiting
    case .proposed: .proposed
    }
  }

  private func nothing(_ title: String, _ advice: String? = nil) -> some View {
    NothingView(desk: desk, title: title, advice: advice)
      .frame(maxWidth: .infinity, minHeight: 420)
  }

  @ViewBuilder private var asked: some View {
    // First, as they are gone after some minutes.
    ForEach(desk.asking, id: \.id) { AskingCard(asking: $0, desk: desk) }
    if let first = desk.questions.first {
      // What was typed or pressed for one question must not go to the next.
      FirstQuestion(question: first, desk: desk).id(first.id)
    }
    let others = Array(desk.questions.dropFirst())
    if !others.isEmpty {
      Rows(items: others, id: \.id) { question in
        NavigationLink(value: Screen.task(question.task)) {
          Row(title: question.firstLine, caption: desk.title(of: question.task), end: .chevron) {
            ProjectMark(desk.project(of: question.task))
          }
        }
        .buttonStyle(.plain)
      }
    }
    if desk.waiting == 0 {
      nothing(
        words("Nothing waits for you"), words("Questions from your agents show up here."))
    }
  }
}

/// The question that has waited longest, to be answered at once.
private struct FirstQuestion: View {
  let question: Question
  let desk: Desk

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      NavigationLink(value: Screen.task(question.task)) {
        HStack(alignment: .top, spacing: 14) {
          ProjectMark(desk.project(of: question.task))
          QuestionWords(question: question)
        }
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      AnswerView(question: question, desk: desk, takesWords: question.options.isEmpty)
    }
    .padding(18)
    .card()
  }
}

private struct AskingCard: View {
  let asking: Asking
  let desk: Desk
  @State private var isAllowing = false

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(words("An agent wants to connect")).letters(.caption).foregroundStyle(Quiet())
      HStack(spacing: 14) {
        // Nothing is fetched from an agent, its image included, before it is allowed.
        AgentFace(domain: nil)
        VStack(alignment: .leading, spacing: 2) {
          Text(asking.name).letters(.question)
          AgentOrigin(domain: asking.domain, host: asking.host)
        }
      }
      Text(asking.code)
        .font(.system(size: 40)).monospacedDigit().fixedSize()
        .accessibilityLabel(asking.code.map(String.init).joined(separator: " "))
      Text(words("Allow it only if the page you opened shows this number."))
        .letters(.label).foregroundStyle(Quiet())
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        Button(words("Refuse")) { Task { await desk.refuse(asking) } }
        // Cards move when others ask, so a tap alone could let in another agent.
        Button(words("Allow")) { isAllowing = true }
          .confirmationDialog(
            words("Allow \(asking.name)?"), isPresented: $isAllowing, titleVisibility: .visible
          ) {
            Button(words("Allow")) { Task { await desk.allow(asking) } }
          } message: {
            Text(words("Its number is \(asking.code)."))
          }
      }
      .buttonStyle(WideButtonStyle())
      .disabled(desk.busy.contains(.asking(asking.id)))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(18)
    .card()
  }
}
