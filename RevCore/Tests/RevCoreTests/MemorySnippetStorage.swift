import Foundation
@testable import RevCore

final class MemorySnippetStorage: SnippetStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var storedData: Data?

    init(data: Data? = nil) {
        storedData = data
    }

    var data: Data? {
        lock.lock(); defer { lock.unlock() }
        return storedData
    }

    func load() throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return storedData
    }

    func save(_ data: Data) throws {
        lock.lock(); defer { lock.unlock() }
        storedData = data
    }
}
