import Foundation

struct LedgerRecord {
    let state: String
    let day: String
}

enum LedgerError: Error, CustomStringConvertible {
    case invalidService
    case invalidOperation
    case missingDay
    case invalidDay
    case guardUnavailable
    case commandFailed(Int32)
    case invalidResponse
    case unexpectedState(String)

    var description: String {
        switch self {
        case .invalidService:
            return "unsupported service"
        case .invalidOperation:
            return "unsupported ledger operation"
        case .missingDay:
            return "ledger writes require a day"
        case .invalidDay:
            return "day must be a valid YYYY-MM-DD date"
        case .guardUnavailable:
            return "guard.py is unavailable"
        case .commandFailed(let status):
            return "guard.py failed with exit status \(status)"
        case .invalidResponse:
            return "guard.py returned an invalid response"
        case .unexpectedState(let state):
            return "guard.py returned an unexpected state: \(state)"
        }
    }
}

struct Ledger {
    let root: URL

    private static let services: Set<String> = ["doubao", "workbuddy"]
    private static let readOperations: Set<String> = ["status"]
    private static let writeOperations: Set<String> = ["reserve", "confirm", "already"]
    private static let states: Set<String> = [
        "ready", "reserved", "pending", "confirmed", "already", "expired"
    ]

    init(root: URL) {
        self.root = root
    }

    func run(_ operation: String, service: String, day: String? = nil) throws -> LedgerRecord {
        guard Self.services.contains(service) else {
            throw LedgerError.invalidService
        }
        guard Self.readOperations.contains(operation) || Self.writeOperations.contains(operation) else {
            throw LedgerError.invalidOperation
        }
        if Self.writeOperations.contains(operation), day == nil {
            throw LedgerError.missingDay
        }
        if let day, !Self.isValidDay(day) {
            throw LedgerError.invalidDay
        }

        let guardURL = root.appendingPathComponent("guard.py", isDirectory: false)
        guard FileManager.default.isReadableFile(atPath: guardURL.path) else {
            throw LedgerError.guardUnavailable
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        var arguments = ["-I", "-B", guardURL.path, operation, "--service", service]
        if let day {
            arguments += ["--day", day]
        }
        process.arguments = arguments

        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do {
            try process.run()
        } catch {
            throw LedgerError.guardUnavailable
        }
        process.waitUntilExit()
        let stdout = output.fileHandleForReading.readDataToEndOfFile()
        _ = errors.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw LedgerError.commandFailed(process.terminationStatus)
        }

        guard let object = try? JSONSerialization.jsonObject(with: stdout),
              let response = object as? [String: Any],
              let state = response["state"] as? String,
              let returnedDay = response["day"] as? String,
              Self.states.contains(state),
              Self.isValidDay(returnedDay),
              day == nil || day == returnedDay else {
            throw LedgerError.invalidResponse
        }
        return LedgerRecord(state: state, day: returnedDay)
    }

    private static func isValidDay(_ value: String) -> Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: value) else {
            return false
        }
        return formatter.string(from: date) == value
    }
}
