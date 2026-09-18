import Foundation
import Testing

@testable import SlotRemind

@Suite("KeychainStore")
struct KeychainStoreTests {
    @Test("writes, reads, overwrites and deletes one item")
    func roundTrip() throws {
        let store = KeychainStore(service: "com.slotremind.app.tests")
        let key = "test.\(UUID().uuidString)"
        defer { try? store.delete(key) }

        #expect(try store.read(key) == nil)
        try store.write("first", key: key)
        #expect(try store.read(key) == "first")
        try store.write("second", key: key)
        #expect(try store.read(key) == "second")
        try store.delete(key)
        #expect(try store.read(key) == nil)
        try store.delete(key)  // deleting a missing item is not an error
    }

    @Test("keys do not leak into each other")
    func isolation() throws {
        let store = KeychainStore(service: "com.slotremind.app.tests")
        let first = "test.\(UUID().uuidString)"
        let second = "test.\(UUID().uuidString)"
        defer {
            try? store.delete(first)
            try? store.delete(second)
        }
        try store.write("one", key: first)
        #expect(try store.read(second) == nil)
        try store.write("two", key: second)
        try store.delete(first)
        #expect(try store.read(second) == "two")
    }
}
