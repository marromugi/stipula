package import Foundation

extension Holder {
  /// Where the person can open the session.
  package var sessionPage: URL? { page(at: url) }
  /// Where the person can see the branch, once it is on the remote.
  package var branchPage: URL? { page(at: branchUrl) }
}

extension TaskReading {
  /// Where the person can say that an agreement isn't what they meant. Only the session that holds the
  /// task can write it again; when none does, the one they agreed on it with knows it best.
  package func placeToChange(_ agreement: Agreement) -> (place: String, page: URL)? {
    let session = holder.map { ($0.place, $0.url) } ?? agreement.session.map { ($0.place, $0.url) }
    guard let (place, url) = session, let page = page(at: url) else { return nil }
    return (place, page)
  }
}

/// A session wrote the address, so it opens nothing but a web page.
private func page(at address: String?) -> URL? {
  guard let page = address.flatMap(URL.init(string:)), page.scheme == "https" else { return nil }
  return page
}
