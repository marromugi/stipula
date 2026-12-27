#if canImport(os)
  import os
#endif

/// Says on the device what the person is only told in general. What went wrong may name what was asked, so it is private.
nonisolated func log(_ what: String, _ error: (any Error)? = nil) {
  #if canImport(os)
    let logger = Logger(subsystem: "com.marromugi.stipula", category: "server")
    logger.error("\(what, privacy: .public): \(error.map { "\($0)" } ?? "", privacy: .private)")
  #endif
}
