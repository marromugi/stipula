import Stipula
import SwiftUI

/// The first screen: what waits for the person, and under it what is being worked on.
struct WaitingView: View {
  let desk: Desk

  private var started: [OpenTask] { desk.tasks.filter { Standing(of: $0) == .started } }

  var body: some View {
    Cards(desk: desk) {
      if desk.waiting > 0 {
        HStack(spacing: 8) {
          Dot(meaning: .waiting)
          Text(verbatim: "\(words("Waiting for you")) \(desk.waiting)")
        }
        .font(.subheadline.weight(.semibold))
        .padding(.leading, 8).frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
      }
      if desk.isRead { UnreadLabel(desk: desk) }
      // First, as they are gone after some minutes.
      ForEach(desk.asking, id: \.id) { AskingCard(asking: $0, desk: desk) }
      ForEach(desk.questions, id: \.id) { question in
        if question.id == desk.questions.first?.id {
          FirstQuestion(question: question, desk: desk)
        } else {
          NavigationLink(value: Screen.task(question.task)) {
            QuestionRow(question: question, desk: desk)
          }
          .buttonStyle(.plain)
        }
      }
      if desk.waiting == 0 {
        NothingView(
          desk: desk, title: words("Nothing waits for you"),
          advice: words("Questions from your agents show up here.")
        )
        .frame(maxWidth: .infinity, minHeight: started.isEmpty ? 420 : 200)
      }
      if !started.isEmpty {
        Heading(title: Standing.started.title, count: started.count)
        ForEach(started, id: \.task.id) { StartedRow(open: $0, desk: desk) }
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
}

/// The question that has waited longest, to be answered at once.
private struct FirstQuestion: View {
  let question: Question
  let desk: Desk

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      NavigationLink(value: Screen.task(question.task)) {
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(desk.origin(of: question.task)).lineLimit(1)
            Spacer()
            Image(systemName: "chevron.right").fontWeight(.semibold).foregroundStyle(.primary)
              .accessibilityHidden(true)
          }
          .font(.caption).foregroundStyle(Quiet())
          QuestionWords(question: question)
        }
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      AnswerView(question: question, desk: desk, takesWords: question.options.isEmpty)
    }
    .padding(20)
    .card(34)
  }
}

private struct QuestionRow: View {
  let question: Question
  let desk: Desk

  var body: some View {
    RowLabel(caption: desk.origin(of: question.task), title: question.words)
      .card(isPressed: true)
  }
}

/// A line of a card that opens something.
struct RowLabel: View {
  var caption: String?
  let title: String

  var body: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        if let caption { Text(caption).font(.caption).foregroundStyle(Quiet()).lineLimit(1) }
        Text(title).font(.subheadline.weight(.semibold)).lineLimit(2)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
        .accessibilityHidden(true)
    }
    .multilineTextAlignment(.leading)
    .padding(.horizontal, 20).padding(.vertical, 14)
    .frame(minHeight: 48)
    .contentShape(.rect)
  }
}

/// A task that is being worked on, with what its session does now.
struct StartedRow: View {
  let open: OpenTask
  let desk: Desk

  var body: some View {
    NavigationLink(value: Screen.task(open.task.id)) {
      HStack(spacing: 14) {
        if let holder = open.holder {
          Icon(Glyph(place: holder.place), size: 19).keepsInShape()
            .foregroundStyle(Meaning.working)
            .frame(width: 38, height: 38)
            .background(.primary.opacity(0.1), in: .circle)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(open.task.title).font(.subheadline.weight(.semibold)).lineLimit(2)
            .multilineTextAlignment(.leading)
          HStack(spacing: 0) {
            if let doing { Text(doing) }
            // A long note is cut, and never the time after it.
            if let seen { Text(verbatim: doing == nil ? seen : " · \(seen)").layoutPriority(1) }
          }
          .font(.caption).foregroundStyle(Quiet()).lineLimit(1)
        }
        Spacer(minLength: 0)
      }
      .padding(.leading, 12).padding(.trailing, 18).padding(.vertical, 11)
      .contentShape(.rect)
      .card(isPressed: true)
    }
    .buttonStyle(.plain)
  }

  private var seen: String? { open.holder.map { Date(milliseconds: $0.lastSeen).ago } }
  private var doing: String? {
    // An old note may be of a session that has left since.
    desk.unreadPast == nil ? desk.past.notes[open.task.id]?.words.firstLine : nil
  }
}

extension String {
  var firstLine: String { split(separator: "\n").first.map(String.init) ?? self }
}

private struct AskingCard: View {
  let asking: Asking
  let desk: Desk
  @State private var isAllowing = false

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(words("An agent wants to connect")).font(.caption).foregroundStyle(Quiet())
      HStack(spacing: 14) {
        // Nothing is fetched from an agent, its image included, before it is allowed.
        AgentFace(domain: nil)
        VStack(alignment: .leading, spacing: 2) {
          Text(asking.name).font(.callout.weight(.semibold))
          AgentOrigin(domain: asking.domain, host: asking.host)
        }
      }
      Text(asking.code)
        .font(.system(size: 40, weight: .semibold)).monospacedDigit().fixedSize()
        .accessibilityLabel(asking.code.map(String.init).joined(separator: " "))
      Text(words("Allow it only if the page you opened shows this number."))
        .font(.footnote).foregroundStyle(Quiet())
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
    .padding(20)
    .card(34)
  }
}
