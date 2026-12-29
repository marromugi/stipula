import Stipula
import SwiftUI

/// What was finished, day by day, a week at a time.
struct DoneView: View {
  let desk: Desk
  /// The last day of the week on the screen, or nothing for today.
  @State private var end: Date?
  /// The one day looked at.
  @State private var only: Date?
  @State private var isChoosing = false
  @Environment(\.calendar) private var calendar

  private var lastDay: Date { calendar.startOfDay(for: end ?? .now) }

  var body: some View {
    let days = (0..<7).reversed().compactMap {
      calendar.date(byAdding: .day, value: -$0, to: lastDay)
    }
    let finished = Dictionary(grouping: desk.past.finished.reversed()) {
      calendar.startOfDay(for: Date(milliseconds: $0.at))
    }
    let shown = days.reversed().filter { finished[$0] != nil && (only == nil || only == $0) }
    Cards(tone: .finished) {
      ScreenTitle(title: Place.done.title) {
        Button {
          isChoosing = true
        } label: {
          Text(lastDay.formatted(.dateTime.month(.wide)))
            .letters(.label)
            .padding(.horizontal, 18).frame(minHeight: 44)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityHint(words("Choose a day"))
      }
      if !shown.isEmpty { UnreadLabel(desk: desk, needsPast: true) }
      HStack(spacing: 0) {
        ForEach(days, id: \.self) { day in
          DayButton(day: day, count: finished[day]?.count ?? 0, isChosen: only == day) {
            only = only == day ? nil : day
          }
        }
      }
      .padding(5)
      .card()
      ForEach(shown, id: \.self) { day in
        let tasks = finished[day] ?? []
        Heading(title: Self.name(of: day))
        FinishedList(tasks: tasks, desk: desk)
      }
      if shown.isEmpty {
        NothingView(
          desk: desk, title: words("Nothing was finished in these days"),
          advice: words("Choose the month to look at other days."), needsPast: true
        )
        .frame(maxWidth: .infinity, minHeight: 260)
      }
    }
    .placesBar(desk)
    .opensScreens(desk)
    .navigationTitle(Place.done.title)
    #if os(iOS)
      .toolbarVisibility(.hidden, for: .navigationBar)
    #endif
    .sheet(isPresented: $isChoosing) {
      DatePicker(
        words("Choose a day"),
        selection: .init {
          lastDay
        } set: { day in
          end = calendar.isDateInToday(day) ? nil : day
          only = nil
          isChoosing = false
        },
        in: ...Date.now, displayedComponents: .date
      )
      .datePickerStyle(.graphical).labelsHidden()
      .padding()
      .tint(Paint.finished)
      .presentationDetents([.medium])
    }
    .refreshable { await desk.refresh() }
  }

  /// "Today", "Yesterday", or the date.
  private static func name(of day: Date) -> String {
    let format = DateFormatter()
    format.dateStyle = .medium
    format.doesRelativeDateFormatting = true
    return format.string(from: day)
  }
}

private struct DayButton: View {
  let day: Date
  let count: Int
  let isChosen: Bool
  let choose: () -> Void
  @Environment(\.calendar) private var calendar

  var body: some View {
    Button(action: choose) {
      VStack(spacing: 4) {
        Text(day.formatted(.dateTime.weekday(.abbreviated))).letters(.caption)
        Text(verbatim: "\(calendar.component(.day, from: day))")
          .letters(.row)
        HStack(spacing: 2) {
          // More would not fit, and need no counting.
          ForEach(0..<min(count, 4), id: \.self) { _ in
            Circle().fill(Paint.finished).frame(width: 5, height: 5)
          }
        }
        .frame(height: 5)
      }
      .dynamicTypeSize(...DynamicTypeSize.xxLarge)
      .frame(maxWidth: .infinity).padding(.vertical, 9)
      .background(.primary.opacity(isChosen ? 0.16 : 0), in: .rect(cornerRadius: 20))
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(count == 0)
    .accessibilityLabel(day.formatted(date: .long, time: .omitted))
    .accessibilityValue(words("\(String(count)) finished"))
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

struct FinishedList: View {
  let tasks: [Past.Finished]
  let desk: Desk
  /// Where no day stands over them.
  var saysDay = false

  var body: some View {
    Rows(items: tasks, id: \.id) { task in
      NavigationLink(value: Screen.task(task.id)) {
        Row(title: task.title) {
          ProjectMark(desk.project(of: task.id))
        } end: {
          Text(time(of: task)).fixedSize()
        }
      }
      .buttonStyle(.plain)
      .accessibilityHint(desk.project(of: task.id)?.name ?? "")
    }
  }

  private func time(of task: Past.Finished) -> String {
    let date = Date(milliseconds: task.at)
    return saysDay ? date.stamp : date.formatted(date: .omitted, time: .shortened)
  }
}
