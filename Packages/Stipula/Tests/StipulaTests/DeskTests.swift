import Foundation
import Testing

@testable import Stipula

private let asking = #"{"id":"a1","name":"Agent","host":"localhost","code":"0042","askedAt":1}"#
private let open =
  #"{"id":7,"task":"app-1","words":"Which?","options":["This","That"],"recommended":0,"kind":"direction"}"#
private let other =
  #"{"id":9,"task":"app-2","words":"When?","options":[],"kind":"direction"}"#
private let answered =
  #"{"id":8,"task":"app-1","words":"Done?","options":[],"kind":"approval","decision":3}"#
private let task =
  #"{"task":{"id":"app-1","project":"app","title":"A task","words":"Do it","version":1,"state":"ready"},"isAsked":true,"waits":[],"isStartable":false}"#

private let allowed = #"{"id":"c1","name":"Agent","host":"localhost","allowedAt":1,"lastUsed":1}"#

private func read(_ made: MadeUpServer) async -> Desk {
  let desk = Desk(server: made.server.signed(with: "a token"), signedOut: {})
  await desk.refresh()
  return desk
}

struct DeskTests {
  @Test func `shows what waits for the person, and what does not`() async {
    let desk = await read(
      MadeUpServer([
        "GET /v1/connections": (200, #"{"asking":[\#(asking)],"allowed":[\#(allowed)]}"#),
        "GET /v1/projects": (200, #"{"projects":[{"id":"app","name":"App"}]}"#),
        "GET /v1/questions": (200, #"{"questions":[\#(open),\#(answered)]}"#),
        "GET /v1/tasks": (200, #"{"tasks":[\#(task)]}"#),
      ]))
    #expect(desk.asking.map(\.code) == ["0042"])
    #expect(desk.allowed.map(\.id) == ["c1"] && desk.projects.map(\.id) == ["app"])
    #expect(desk.questions.map(\.id) == [7])
    #expect(desk.waiting == 2 && desk.isRead)
    #expect(desk.title(of: "app-1") == "A task" && desk.title(of: "app-2") == nil)
  }
  @Test func `allows an agent and shows it let in`() async throws {
    let made = MadeUpServer([
      "GET /v1/connections": (200, #"{"asking":[\#(asking)],"allowed":[]}"#),
      "POST /v1/connections/a1/allow": (204, ""),
    ])
    let desk = await read(made)
    let first = try #require(desk.asking.first)
    made.answer("GET /v1/connections", 200, #"{"asking":[],"allowed":[]}"#)
    await desk.allow(first)
    #expect(made.changes == ["POST /v1/connections/a1/allow"])
    #expect(desk.asking.isEmpty && desk.busy.isEmpty && desk.trouble == nil)
    #expect(made.asked.allSatisfy { $0.authorization == "Bearer a token" })
  }
  @Test func `says why an answer did not arrive, and sends it again`() async throws {
    let made = MadeUpServer(["GET /v1/questions": (200, #"{"questions":[\#(open)]}"#)])
    let desk = await read(made)
    let first = try #require(desk.questions.first)
    #expect(await desk.answer(first, "This") == false)
    #expect(desk.trouble == .offline)
    made.answer("PUT /v1/questions/7/answer", 409, #"{"code":"changedSince"}"#)
    #expect(await desk.answer(first, "This") == false)
    #expect(desk.trouble == .changed)
    await desk.refresh()
    #expect(desk.trouble == .changed, "the next read must not take the message away")
    desk.dismissTrouble()
    #expect(desk.trouble == nil)
    made.answer("PUT /v1/questions/7/answer", 200, #"{"decision":1}"#)
    #expect(await desk.answer(first, "This"))
    #expect(made.asked.last { $0.line.hasPrefix("PUT") }?.body.contains("This") == true)
  }
  @Test func `takes an answered question away, though the read after it fails`() async throws {
    let line = "GET /v1/questions"
    let made = MadeUpServer([
      line: (200, #"{"questions":[\#(open),\#(other)]}"#),
      "PUT /v1/questions/7/answer": (200, #"{"decision":1}"#),
    ])
    let desk = await read(made)
    let first = try #require(desk.questions.first)
    made.hold(line)
    let older = Task { await desk.refresh() }
    try await until { made.isHolding(line) }
    made.fail(line)
    #expect(await desk.answer(first, "This"))
    #expect(desk.questions.map(\.id) == [9] && desk.unread == .offline)
    made.letGo(line)
    await older.value
    #expect(desk.questions.map(\.id) == [9])
  }
  @Test func `signs out when the server no longer knows the token`() async {
    var out = false
    let made = MadeUpServer(["GET /v1/tasks": (401, #"{"code":"signedOut"}"#)])
    let desk = Desk(server: made.server, signedOut: { out = true })
    await desk.refresh()
    #expect(out && desk.trouble == nil && desk.unread == nil && !desk.isRead)
  }
  @Test func `does not call an answer it cannot read a lost connection`() async {
    for answer in [(500, "<html>"), (200, "{}"), (500, #"{"code":"broken"}"#)] {
      let desk = await read(MadeUpServer(["GET /v1/tasks": answer]))
      #expect(desk.unread == .broken && desk.trouble == nil && !desk.isRead)
    }
  }
  @Test func `asks for what was pressed, and for nothing else`() async throws {
    let made = MadeUpServer([
      "GET /v1/connections": (200, #"{"asking":[\#(asking)],"allowed":[\#(allowed)]}"#),
      "GET /v1/questions": (200, #"{"questions":[\#(open)]}"#),
    ])
    let desk = await read(made)
    let ask = try #require(desk.asking.first)
    let connection = try #require(desk.allowed.first)
    let question = try #require(desk.questions.first)
    await desk.allow(ask)
    await desk.refuse(ask)
    await desk.end(connection)
    await desk.accept("app-1")
    await desk.drop("app-2")
    _ = await desk.answer(question, "This")
    _ = await desk.add(ProjectInput(id: "app", name: "App"))
    _ = await desk.addTask(to: "app", title: "A title", words: "Some words")
    _ = await desk.set(ProjectLook(icon: "leaf", color: .green), of: "app")
    let sent = made.asked.filter { !$0.line.hasPrefix("GET") }
    #expect(
      sent.map(\.line) == [
        "POST /v1/connections/a1/allow", "POST /v1/connections/a1/refuse",
        "DELETE /v1/connections/c1", "POST /v1/tasks/app-1/accept", "POST /v1/tasks/app-2/drop",
        "PUT /v1/questions/7/answer", "POST /v1/projects", "POST /v1/tasks",
        "PUT /v1/projects/app/look",
      ])
    let bodies = try sent.suffix(4).map {
      try JSONDecoder().decode([String: String].self, from: Data($0.body.utf8))
    }
    #expect(
      bodies == [
        ["what": "This"], ["id": "app", "name": "App"],
        ["project": "app", "title": "A title", "words": "Some words"],
        ["icon": "leaf", "color": "green"],
      ])
  }
  @Test(arguments: [
    ("notFound", Trouble.changed), ("over", .changed), ("changedSince", .changed),
    ("notProposed", .changed), ("taken", .taken), ("invalid", .invalid), ("other", .broken),
  ])
  func `tells failures apart by what the person can do`(code: String, trouble: Trouble) async {
    let desk = await read(
      MadeUpServer(["POST /v1/tasks/app-1/drop": (400, #"{"code":"\#(code)"}"#)]))
    await desk.drop("app-1")
    #expect(desk.trouble == trouble && desk.busy.isEmpty)
  }
  @Test func `shows how things stand after a change was too late`() async throws {
    let made = MadeUpServer([
      "GET /v1/questions": (200, #"{"questions":[\#(open)]}"#),
      "POST /v1/tasks/app-1/drop": (409, #"{"code":"over"}"#),
    ])
    let desk = await read(made)
    made.answer("GET /v1/questions", 200, #"{"questions":[]}"#)
    await desk.drop("app-1")
    try await until { desk.questions.isEmpty }
  }
  @Test func `sends once for two presses`() async throws {
    let line = "POST /v1/tasks/app-1/drop"
    let made = MadeUpServer([line: (204, "")])
    let desk = await read(made)
    made.hold(line)
    let first = Task { await desk.drop("app-1") }
    try await until { made.isHolding(line) }
    #expect(desk.busy == [.task("app-1")])
    await desk.drop("app-1")
    made.letGo(line)
    await first.value
    #expect(made.changes == [line] && desk.busy.isEmpty)
  }
  @Test func `does not bring back what a newer read saw gone`() async throws {
    let line = "GET /v1/connections"
    let made = MadeUpServer([
      line: (200, #"{"asking":[\#(asking)],"allowed":[]}"#),
      "POST /v1/connections/a1/allow": (204, ""),
    ])
    let desk = await read(made)
    let first = try #require(desk.asking.first)
    made.hold(line)
    let older = Task { await desk.refresh() }
    try await until { made.isHolding(line) }
    made.answer(line, 200, #"{"asking":[],"allowed":[]}"#)
    await desk.allow(first)
    made.letGo(line)
    await older.value
    #expect(desk.asking.isEmpty)
  }
  @Test func `does not call it a failure when only the read after it failed`() async {
    let made = MadeUpServer(["POST /v1/tasks": (201, #"{"task":"app-1"}"#)])
    let desk = await read(made)
    made.fail("GET /v1/tasks")
    #expect(await desk.addTask(to: "app", title: "A title", words: "Some words"))
    #expect(desk.trouble == nil && desk.unread == .offline)
    made.answer("GET /v1/tasks", 200, #"{"tasks":[]}"#)
    await desk.refresh()
    #expect(desk.unread == nil)
  }
  @Test func `keeps an open task as it stands, newest read last`() async throws {
    let line = "GET /v1/tasks/app-1"
    func reading(_ state: String) -> String {
      #"{"task":{"id":"app-1","project":"app","title":"A task","words":"Do it","version":1,"state":"\#(state)"},"waits":[],"agreements":[],"decisions":[],"questions":[],"history":[]}"#
    }
    let made = MadeUpServer([
      line: (200, reading("proposed")), "POST /v1/tasks/app-1/accept": (204, ""),
    ])
    let task = OpenedTask("app-1", desk: await read(made))
    await task.refresh()
    #expect(task.reading?.task.state == .proposed && !task.isUnread)
    made.hold(line)
    let older = Task { await task.refresh() }
    try await until { made.isHolding(line) }
    made.answer(line, 200, reading("ready"))
    await task.accept()
    made.letGo(line)
    await older.value
    #expect(task.reading?.task.state == .ready)
    #expect(made.changes == ["POST /v1/tasks/app-1/accept"])
    await task.drop()
    #expect(made.changes.last == "POST /v1/tasks/app-1/drop")
    made.fail(line)
    await task.refresh()
    #expect(task.reading?.task.state == .ready && task.isUnread)
  }
  @Test func `says when a change may have arrived, and shows whether it did`() async throws {
    let made = MadeUpServer()
    let desk = await read(made)
    made.fail("POST /v1/tasks", .timedOut)
    made.answer("GET /v1/tasks", 200, #"{"tasks":[\#(task)]}"#)
    #expect(await desk.addTask(to: "app", title: "A task", words: "Do it") == false)
    #expect(desk.unadded == .unanswered && desk.trouble == nil)
    try await until { desk.tasks.count == 1 }
    desk.dismissTrouble()
    #expect(desk.unadded == nil)
    made.fail("GET /v1/tasks", .timedOut)
    await desk.refresh()
    #expect(desk.unread == .offline)
  }
  @Test func `tells on its sheet that a look was not saved`() async {
    let made = MadeUpServer()
    let desk = await read(made)
    made.fail("PUT /v1/projects/app/look")
    #expect(await desk.set(ProjectLook(icon: "house", color: .blue), of: "app") == false)
    #expect(desk.unadded == .offline && desk.trouble == nil)
  }
  @Test func `no longer holds a task whose last question was answered`() async throws {
    let made = MadeUpServer([
      "GET /v1/questions": (200, #"{"questions":[\#(open)]}"#),
      "GET /v1/tasks": (200, #"{"tasks":[\#(task)]}"#),
      "PUT /v1/questions/7/answer": (200, #"{"decision":1}"#),
    ])
    let desk = await read(made)
    let question = try #require(desk.questions.first)
    made.fail("GET /v1/tasks")
    #expect(await desk.answer(question, "This"))
    #expect(desk.unread == .offline && desk.tasks.map(\.isAsked) == [false])
  }
  @Test func `holds a task while another of its questions is open`() async throws {
    let more = other.replacingOccurrences(of: "app-2", with: "app-1")
    let made = MadeUpServer([
      "GET /v1/questions": (200, #"{"questions":[\#(open),\#(more)]}"#),
      "GET /v1/tasks": (200, #"{"tasks":[\#(task)]}"#),
      "PUT /v1/questions/7/answer": (200, #"{"decision":1}"#),
    ])
    let desk = await read(made)
    let question = try #require(desk.questions.first)
    made.fail("GET /v1/tasks")
    #expect(await desk.answer(question, "This"))
    #expect(desk.questions.map(\.id) == [9] && desk.tasks.map(\.isAsked) == [true])
  }
  @Test func `signs out when a change or an open task is refused`() async {
    let made = MadeUpServer([
      "POST /v1/tasks/app-1/drop": (401, #"{"code":"signedOut"}"#),
      "GET /v1/tasks/app-1": (401, #"{"code":"signedOut"}"#),
    ])
    var times = 0
    let desk = Desk(server: made.server, signedOut: { times += 1 })
    await desk.drop("app-1")
    #expect(times == 1 && desk.trouble == nil)
    await OpenedTask("app-1", desk: desk).refresh()
    #expect(times == 2)
  }
  @Test func `keeps an older read when a newer one was given up`() async throws {
    let line = "GET /v1/tasks"
    let made = MadeUpServer([line: (200, #"{"tasks":[\#(task)]}"#)])
    let desk = Desk(server: made.server, signedOut: {})
    made.hold(line)
    let older = Task { await desk.refresh() }
    try await until { made.isHolding(line) }
    let newer = Task { await desk.refresh() }
    newer.cancel()
    await newer.value
    #expect(!desk.isRead)
    made.letGo(line)
    await older.value
    #expect(desk.tasks.count == 1)
  }
}
