import Foundation
import Testing

@testable import Stipula

private func event(
  _ seq: Int, _ kind: String, _ detail: String, on task: String = "app-1",
  by writer: String = "session:s1"
) -> String {
  #"{"kind":"\#(kind)","seq":\#(seq),"at":\#(seq * 1000),"writer":"\#(writer)","task":"\#(task)","detail":\#(detail)}"#
}
private func added(_ seq: Int, _ task: String, _ title: String) -> String {
  event(
    seq, "taskAdded", #"{"title":"\#(title)","words":"Do it","state":"ready"}"#, on: task)
}
private func ended(_ seq: Int, _ task: String, _ after: String = "done") -> String {
  event(seq, "stateChanged", #"{"before":"ready","after":"\#(after)"}"#, on: task)
}
private func part(_ events: [String], isComplete: Bool = true) -> (Int, String) {
  (200, #"{"events":[\#(events.joined(separator: ","))],"isComplete":\#(isComplete)}"#)
}
private func read(_ made: MadeUpServer) async -> Desk {
  let desk = Desk(server: made.server, signedOut: {})
  await desk.refresh()
  return desk
}

struct PastTests {
  @Test func `finds what each answer was given to`() throws {
    let decided = #""what":"Yes","why":"","source":"developer""#
    let events = [
      event(1, "asked", #"{"question":4,"words":"Delete?","options":[],"kind":"approval"}"#),
      event(2, "decided", #"{"decision":7,"question":4,\#(decided)}"#),
      event(3, "decided", #"{"decision":8,\#(decided)}"#),
      event(4, "decided", #"{"decision":9,"question":5,\#(decided)}"#),
    ]
    let all = Data("[\(events.joined(separator: ","))]".utf8)
    let read = try JSONDecoder().decode([Event].self, from: all)
    #expect(read.questionsAnswered == [7: "Delete?"])
  }
  @Test func `tells an agreement that was written again from one that overturns a decision`() throws
  {
    func decided(_ id: Int, by source: String, over old: Int? = nil) -> String {
      let replaces = old.map { #","replaces":\#($0)"# } ?? ""
      return event(
        id, "decided",
        #"{"decision":\#(id),"what":"Yes","why":"","source":"\#(source)"\#(replaces)}"#)
    }
    let events = [
      decided(1, by: "session"), decided(2, by: "session", over: 1),
      decided(3, by: "heard", over: 2), decided(4, by: "heard", over: 3),
      decided(5, by: "developer", over: 4), decided(6, by: "heard"),
    ]
    let all = Data("[\(events.joined(separator: ","))]".utf8)
    let read = try JSONDecoder().decode([Event].self, from: all)
    #expect(read.agreementsRewritten == [4, 5])
  }
  @Test func `asks for something until the session says more or lets go`() throws {
    func after(_ events: String...) throws -> Past.Note? {
      let asks = [
        event(1, "claimed", #"{"claim":1,"touches":[]}"#),
        event(2, "noted", #"{"note":"Opened it","needs":"Look"}"#),
      ]
      var past = Past()
      let all = "[\((asks + events).joined(separator: ","))]"
      past.take(try JSONDecoder().decode([Event].self, from: Data(all.utf8)))
      return past.notes["app-1"]
    }
    #expect(try after()?.needs == "Look")
    let merged = try after(event(3, "noted", #"{"note":"Merged it"}"#))
    #expect(merged?.words == "Merged it")
    #expect(merged?.needs == nil)
    #expect(try after(event(3, "claimEnded", #"{"claim":1,"why":"Gone"}"#)) == nil)
  }
  @Test func `keeps what was finished, and when, under its last title`() async {
    let edited = #"{"before":{"title":"One","words":""},"after":{"title":"First","words":""}}"#
    let desk = await read(
      MadeUpServer([
        "GET /v1/history?after=0": part([
          added(1, "app-1", "One"), added(2, "app-2", "Two"), added(3, "app-3", "Three"),
          ended(4, "app-2"), event(5, "taskEdited", edited), ended(6, "app-1"),
          ended(7, "app-3", "dropped"),
        ])
      ]))
    #expect(
      desk.past.finished == [
        .init(id: "app-2", title: "Two", at: 4000), .init(id: "app-1", title: "First", at: 6000),
      ])
  }
  @Test func `reads every part, and after that only what is new`() async {
    let made = MadeUpServer([
      "GET /v1/history?after=0": part([added(1, "app-1", "One")], isComplete: false),
      "GET /v1/history?after=1": part([ended(2, "app-1")]),
      "GET /v1/history?after=2": part([]),
    ])
    let desk = await read(made)
    #expect(desk.past.finished.map(\.id) == ["app-1"])
    await desk.refresh()
    #expect(desk.unread == nil && desk.past.finished.map(\.id) == ["app-1"])
    #expect(
      made.asked.map(\.line).filter { $0.contains("history") } == [
        "GET /v1/history?after=0", "GET /v1/history?after=1", "GET /v1/history?after=2",
      ])
  }
  @Test func `shows the rest when the past can't be read, and goes on from where it stopped`()
    async
  {
    let question =
      #"{"id":7,"task":"app-1","words":"Which?","options":[],"kind":"direction"}"#
    let made = MadeUpServer([
      "GET /v1/questions": (200, #"{"questions":[\#(question)]}"#),
      "GET /v1/history?after=0": part(
        [added(1, "app-1", "One"), ended(2, "app-1")], isComplete: false),
    ])
    let desk = await read(made)
    #expect(desk.questions.count == 1 && desk.isRead && desk.unread == nil)
    #expect(desk.past.finished.map(\.id) == ["app-1"])
    #expect(!desk.isPastRead && desk.unreadPast == .offline)
    made.answer("GET /v1/history?after=2", 200, part([event(3, "new", "{}")]).1)
    await desk.refresh()
    #expect(desk.unreadPast == .broken && desk.unread == nil)
    made.answer("GET /v1/history?after=2", 200, part([ended(3, "app-1", "ready")]).1)
    await desk.refresh()
    #expect(desk.isPastRead && desk.unreadPast == nil && desk.past.finished.isEmpty)
    #expect(desk.title(of: "app-1") == "One")
    #expect(made.asked.filter { $0.line.hasSuffix("after=0") }.count == 1)
  }
  @Test func `reads the last words of the session at work from the task's own history`() throws {
    let claimed = #"{"claim":1,"touches":[]}"#
    let history = [
      event(1, "claimed", claimed), event(2, "noted", #"{"note":"Reading"}"#),
      event(3, "claimed", claimed), event(4, "noted", #"{"note":"Building"}"#),
      event(5, "noted", #"{"note":"Testing"}"#),
    ]
    let json =
      #"{"task":{"id":"app-1","project":"app","title":"A task","words":"Do it","version":1,"state":"ready"},"waits":[],"agreements":[],"decisions":[],"questions":[],"history":[\#(history.joined(separator: ","))]}"#
    let reading = try JSONDecoder().decode(TaskReading.self, from: Data(json.utf8))
    #expect(reading.note == .init(words: "Testing", at: 5000))
  }
  @Test func `is not taken back by an older read that comes late`() async throws {
    let line = "GET /v1/history?after=0"
    let first = [added(1, "app-1", "One"), ended(2, "app-1")]
    let made = MadeUpServer([line: part(first)])
    let desk = Desk(server: made.server, signedOut: {})
    made.hold(line)
    let older = Task { await desk.refresh() }
    try await until { made.isHolding(line) }
    made.answer(line, 200, part(first + [ended(3, "app-1", "ready")]).1)
    await desk.refresh()
    #expect(desk.isPastRead && desk.past.finished.isEmpty)
    made.letGo(line)
    await older.value
    #expect(desk.past.finished.isEmpty)
  }
  @Test func `does not say that it is missing when only an older read failed`() async throws {
    let line = "GET /v1/history?after=0"
    let made = MadeUpServer([line: (500, #"{"code":"broken"}"#)])
    let desk = Desk(server: made.server, signedOut: {})
    made.hold(line)
    let older = Task { await desk.refresh() }
    try await until { made.isHolding(line) }
    made.answer(line, 200, part([]).1)
    await desk.refresh()
    made.letGo(line)
    await older.value
    #expect(desk.isPastRead && desk.unreadPast == nil)
  }
  @Test func `stops when the server does not get any further`() async {
    let desk = await read(
      MadeUpServer(["GET /v1/history?after=0": part([], isComplete: false)]))
    #expect(desk.unreadPast == .broken && !desk.isPastRead)
  }
  @Test func `tells what the session at work says, and nothing of the one before`() async {
    let claimed = #"{"claim":1,"touches":[]}"#
    var events = [
      event(1, "claimed", claimed), event(2, "noted", #"{"note":"Reading"}"#),
      event(3, "noted", #"{"note":"Building"}"#),
      event(4, "noted", #"{"note":"Mine"}"#, by: "developer"),
    ]
    let first = await read(MadeUpServer(["GET /v1/history?after=0": part(events)]))
    #expect(first.past.notes == ["app-1": .init(words: "Building", at: 3000)])
    events.append(event(5, "claimEnded", #"{"claim":1,"why":"gone"}"#))
    let second = await read(MadeUpServer(["GET /v1/history?after=0": part(events)]))
    #expect(second.past.notes.isEmpty)
    events[4] = event(5, "claimed", claimed)
    let third = await read(MadeUpServer(["GET /v1/history?after=0": part(events)]))
    #expect(third.past.notes.isEmpty)
  }
  @Test func `finds open and finished tasks by all the words`() async {
    let task =
      #"{"task":{"id":"app-3","project":"app","title":"Sort the Seeds","words":"by name","version":1,"state":"ready"},"isAsked":false,"waits":[],"isStartable":true}"#
    let desk = await read(
      MadeUpServer([
        "GET /v1/tasks": (200, #"{"tasks":[\#(task)]}"#),
        "GET /v1/history?after=0": part([
          added(1, "app-1", "Draw seeds"), added(2, "app-2", "Sort seeds"), ended(3, "app-1"),
          ended(4, "app-2"),
        ]),
      ]))
    func found(_ words: String) -> [String] {
      let found = desk.find(words)
      return found.open.map(\.task.id) + found.finished.map(\.id)
    }
    #expect(found("seeds") == ["app-3", "app-2", "app-1"])
    #expect(found("sort  SEED") == ["app-3", "app-2"] && found("name") == ["app-3"])
    #expect(found(" ").isEmpty && found("roots").isEmpty)
  }
}
