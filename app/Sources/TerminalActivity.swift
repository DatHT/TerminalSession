import AppKit

/// Store only tab identifiers and last-use times. Commands and keystrokes are
/// never read, and the record survives restarting the menu-bar app.
enum TerminalActivity {
    struct Observation {
        let backend: String
        let pid: pid_t
        let time: Date
    }

    private static let queue = DispatchQueue(label: "TerminalSessions.activity", qos: .utility)
    private static let storageKey = "terminalTabActivity"

    static func currentTerminal() -> Observation? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let backend: String
        switch app.bundleIdentifier {
        case "com.apple.Terminal": backend = "terminal"
        case "com.googlecode.iterm2": backend = "iterm"
        default: return nil
        }
        return Observation(backend: backend, pid: app.processIdentifier, time: Date())
    }

    static func sample(_ observation: Observation, completion: @escaping () -> Void) {
        queue.async {
            _ = updateHistory(observing: observation)
            DispatchQueue.main.async(execute: completion)
        }
    }

    static func history(observing observation: Observation?) -> [String: Date] {
        queue.sync { updateHistory(observing: observation) }
    }

    static func cutoff(at now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    static func recentUse(of tab: TabRow, in history: [String: Date], from cutoff: Date, through now: Date) -> Date? {
        guard let used = history[tab.tabId], used >= cutoff, used <= now else { return nil }
        // A new Terminal.app tab can reuse the TTY of a closed tab.
        if let start = tab.startedAt, used < start { return nil }
        return used
    }

    private static func updateHistory(observing observation: Observation?) -> [String: Date] {
        let defaults = UserDefaults.standard
        let previous = defaults.dictionary(forKey: storageKey) as? [String: Double] ?? [:]
        let now = Date()
        let minimum = cutoff(at: now).timeIntervalSince1970
        var records = previous.filter { $0.value >= minimum && $0.value <= now.timeIntervalSince1970 }

        if let observation,
           NSWorkspace.shared.frontmostApplication?.processIdentifier == observation.pid,
           let id = Engine.activeTabID(in: observation.backend),
           NSWorkspace.shared.frontmostApplication?.processIdentifier == observation.pid {
            records[id] = max(records[id] ?? 0, observation.time.timeIntervalSince1970)
        }

        if records != previous { defaults.set(records, forKey: storageKey) }
        return records.mapValues { Date(timeIntervalSince1970: $0) }
    }
}
