import Observation

/// One task with its history, while it is looked at.
@Observable
package final class OpenedTask {
  package let id: String
  package private(set) var reading: TaskReading?
  package private(set) var isUnread = false
  private var lastRead = 0
  private var shownRead = 0
  private let desk: Desk

  package init(_ id: String, desk: Desk) {
    self.id = id
    self.desk = desk
  }

  package func refresh() async {
    lastRead += 1
    let thisRead = lastRead
    let read: TaskReading?
    do throws(Trouble) { read = try await desk.read(id) } catch { read = nil }
    guard !Task.isCancelled, thisRead > shownRead else { return }
    if let read {
      shownRead = thisRead
      reading = read
    }
    isUnread = read == nil
  }
  package func accept() async {
    await desk.accept(id)
    await refresh()
  }
  package func drop() async {
    await desk.drop(id)
    await refresh()
  }
}
