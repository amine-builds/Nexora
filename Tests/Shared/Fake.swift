import Foundation
import Network

/// Talks to Tests/fake_controller.py. Plain sockets, so it works in every test process.
enum Fake {
    struct Problem: Error { let text: String }

    private final class Box: @unchecked Sendable {
        let done = DispatchSemaphore(value: 0)
        var data = Data()
        var error: Error?
    }

    @discardableResult
    static func get(_ path: String, timeout: TimeInterval = 8) throws -> String {
        let connection = NWConnection(host: "127.0.0.1", port: 8080, using: .tcp)
        let box = Box()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.send(content: Data("GET \(path) HTTP/1.0\r\nHost: localhost\r\n\r\n".utf8),
                                completion: .contentProcessed { _ in })
                read(connection, box)
            case .failed(let error), .waiting(let error):
                box.error = error
                box.done.signal()
            default:
                break
            }
        }
        connection.start(queue: .global())
        defer { connection.cancel() }
        guard box.done.wait(timeout: .now() + timeout) == .success else {
            throw Problem(text: "The fake light controller doesn't answer")
        }
        if let error = box.error { throw error }
        let text = String(decoding: box.data, as: UTF8.self)
        guard let gap = text.range(of: "\r\n\r\n") else { throw Problem(text: "Odd answer: \(text.prefix(80))") }
        return String(text[gap.upperBound...])
    }

    private static func read(_ connection: NWConnection, _ box: Box) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { chunk, _, complete, error in
            if let chunk { box.data.append(chunk) }
            if complete || error != nil {
                box.done.signal()
            } else {
                read(connection, box)
            }
        }
    }

    /// Every command the app sent since the last reset, oldest first, such as "state on=0".
    /// Without the time zone, which the app sends by itself.
    static func commands() throws -> [String] {
        try allCommands().filter { !$0.hasPrefix("timer tz=") }
    }

    static func allCommands() throws -> [String] {
        try get("/test/commands").split(separator: "\n").map(String.init)
    }
}
