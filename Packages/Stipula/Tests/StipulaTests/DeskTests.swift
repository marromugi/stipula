import Testing

@testable import Stipula

private let asking = #"{"id":"a1","name":"Agent","host":"localhost","code":"0042","askedAt":1}"#
private let open =
  #"{"id":7,"task":"app-1","words":"Which?","options":["This","That"],"recommended":0,"kind":"direction"}"#
private let answered =
  #"{"id":8,"task":"app-1","words":"Done?","options":[],"kind":"approval","decision":3}"#
private let task =
  #"{"task":{"id":"app-1","project":"app","title":"A task","words":"Do it","version":1,"state":"ready"},"isAsked":true,"waits":[],"isStartable":false}"#

private func read(_ made: MadeUpServer) async -> Desk {
  let desk = Desk(server: made.server, signedOut: {})
  await desk.refresh()
  return desk
}

struct DeskTests {
  @Test func `shows what waits for the person, and what does not`() async {
    let desk = await read(
      MadeUpServer([
        "GET /v1/connections": (200, #"{"asking":[\#(asking)],"allowed":[]}"#),
        "GET /v1/questions": (200, #"{"questions":[\#(open),\#(answered)]}"#),
        "GET /v1/tasks": (200, #"{"tasks":[\#(task)]}"#),
      ]))
    #expect(desk.asking.map(\.code) == ["0042"])
    #expect(desk.questions.map(\.id) == [7])
    #expect(desk.waiting == 2 && desk.isRead)
    #expect(desk.title(of: "app-1") == "A task" && desk.title(of: "app-2") == nil)
  }
  @Test func `allows an agent and shows it let in`() async {
    let made = MadeUpServer([
      "GET /v1/connections": (200, #"{"asking":[\#(asking)],"allowed":[]}"#),
      "POST /v1/connections/a1/allow": (204, ""),
    ])
    let desk = await read(made)
    guard let first = desk.asking.first else { return #expect(Bool(false), "nobody asks") }
    made.answer("GET /v1/connections", 200, #"{"asking":[],"allowed":[]}"#)
    await desk.allow(first)
    #expect(made.changes == ["POST /v1/connections/a1/allow"])
    #expect(desk.asking.isEmpty && desk.busy.isEmpty && desk.trouble == nil)
    #expect(made.asked.allSatisfy { $0.authorization == "Bearer a token" })
  }
  @Test func `says why an answer did not arrive, and sends it again`() async {
    let made = MadeUpServer(["GET /v1/questions": (200, #"{"questions":[\#(open)]}"#)])
    let desk = await read(made)
    guard let first = desk.questions.first else { return #expect(Bool(false), "no question") }
    #expect(await desk.answer(first, "This") == false)
    #expect(desk.trouble == .offline)
    made.answer("PUT /v1/questions/7/answer", 409, #"{"code":"changedSince"}"#)
    #expect(await desk.answer(first, "This") == false)
    #expect(desk.trouble == .changed)
    made.answer("PUT /v1/questions/7/answer", 200, #"{"decision":1}"#)
    #expect(await desk.answer(first, "This"))
    #expect(made.asked.last { $0.line.hasPrefix("PUT") }?.body.contains("This") == true)
  }
  @Test func `signs out when the server no longer knows the token`() async {
    var out = false
    let made = MadeUpServer(["GET /v1/tasks": (401, #"{"code":"signedOut"}"#)])
    let desk = Desk(server: made.server, signedOut: { out = true })
    await desk.refresh()
    #expect(out && desk.trouble == nil && !desk.isRead)
  }
  @Test func `does not call an answer it cannot read a lost connection`() async {
    for answer in [(500, "<html>"), (200, "{}"), (500, #"{"code":"broken"}"#)] {
      let desk = await read(MadeUpServer(["GET /v1/tasks": answer]))
      #expect(desk.trouble == .broken && !desk.isRead)
    }
  }
}
