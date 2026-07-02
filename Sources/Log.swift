import os

/// Lightweight unified-logging channel. View live with:
///   log stream --predicate 'subsystem == "com.uttermutter.app"' --info
enum Log {
    static let flow = Logger(subsystem: "com.uttermutter.app", category: "flow")
}
