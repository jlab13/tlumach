import OSLog

/// Diagnostics: `log stream --predicate 'subsystem == "com.jlab13.tlumach"' --level debug`.
/// Never logs the text being translated.
enum Log {
    static let panel = Logger(subsystem: "com.jlab13.tlumach", category: "panel")
    static let input = Logger(subsystem: "com.jlab13.tlumach", category: "input")
}
