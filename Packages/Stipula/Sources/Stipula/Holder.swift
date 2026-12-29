package import Foundation

extension Holder {
  /// Where the person can open the session.
  package var sessionPage: URL? { Self.page(at: url) }
  /// Where the person can see the branch, once it is on the remote.
  package var branchPage: URL? { Self.page(at: branchUrl) }

  /// A session wrote the address, so it opens nothing but a web page.
  private static func page(at address: String?) -> URL? {
    guard let page = address.flatMap(URL.init(string:)), page.scheme == "https" else { return nil }
    return page
  }
}
