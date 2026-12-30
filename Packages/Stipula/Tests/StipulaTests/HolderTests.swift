import Foundation
import Testing

@testable import Stipula

@Suite struct HolderTests {
  private func holder(url: String? = nil, branchUrl: String? = nil) -> Holder {
    Holder(
      claim: 1, task: "app-1", session: "first", place: "cloud", url: url, branch: "sort",
      branchUrl: branchUrl, touches: [], lastSeen: 0)
  }

  @Test func opensItsSessionAndItsBranchEachAtItsOwnPage() {
    let holder = holder(
      url: "https://example.com/first", branchUrl: "https://example.com/tree/sort")
    #expect(holder.sessionPage?.absoluteString == "https://example.com/first")
    #expect(holder.branchPage?.absoluteString == "https://example.com/tree/sort")
  }
  @Test func opensNothingForABranchThatIsNotOnTheRemote() {
    #expect(holder(url: "https://example.com/first").branchPage == nil)
  }
  @Test(arguments: ["http://example.com/sort", "tel:1", "sort", ""])
  func opensNothingButAWebPage(address: String) {
    let holder = holder(url: address, branchUrl: address)
    #expect(holder.sessionPage == nil)
    #expect(holder.branchPage == nil)
  }

  private func place(holder: Holder?, agreedAt url: String?) -> String? {
    let agreement = Agreement(
      id: 1, task: "app-1", what: "By date", why: "", source: .heard,
      session: .init(id: "second", place: "mac", url: url))
    let reading = TaskReading(
      task: .init(
        id: "app-1", project: "app", title: "Sort", words: "", version: 1, state: .ready),
      holder: holder, waits: [], agreements: [agreement], decisions: [], questions: [], history: [])
    return reading.placeToChange(agreement).map { "\($0.place) \($0.page.absoluteString)" }
  }
  @Test func changesAnAgreementWithTheSessionThatHoldsTheTask() {
    let holder = holder(url: "https://example.com/first")
    #expect(
      place(holder: holder, agreedAt: "https://example.com/second")
        == "cloud https://example.com/first")
  }
  @Test func changesAnAgreementWithTheOneItWasMadeWithWhenNobodyHoldsTheTask() {
    #expect(
      place(holder: nil, agreedAt: "https://example.com/second")
        == "mac https://example.com/second")
    #expect(place(holder: nil, agreedAt: "tel:1") == nil)
    #expect(place(holder: holder(), agreedAt: "https://example.com/second") == nil)
  }
}
