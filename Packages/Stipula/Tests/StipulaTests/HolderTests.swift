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
}
