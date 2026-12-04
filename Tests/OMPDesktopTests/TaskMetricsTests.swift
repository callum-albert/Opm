import Foundation
import Testing
@testable import OMPDesktop

struct TaskMetricsTests {
    private func snapshot(_ input: Double, _ output: Double, _ read: Double, _ write: Double = 0, context: Double = 42_000) -> JSON {
        .object(["usage": .object(["input": .number(input), "output": .number(output), "cacheRead": .number(read), "cacheWrite": .number(write)]),
                 "context": .object(["tokens": .number(context)]), "contextWindow": .number(200_000),
                 "compaction": .object(["tokens": .number(160_000)])])
    }
    @Test @MainActor func tasksUseIndependentUsageDeltasAndPersistFrozenTime() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AppStore(stateDirectory: dir)
        store.selectedID = UUID()
        store.receiveTaskMetrics(snapshot(100, 20, 900))
        let start = Date(timeIntervalSince1970: 1_000)
        store.beginTask(at: start)
        for timestamp in [1.0, 2.0] {
            store.handle(.object(["type": .string("message_end"), "messageId": .string("reply"), "message": .object([
                "role": .string("assistant"), "content": .string("reply"), "timestamp": .number(timestamp)
            ])]))
        }
        store.receiveTaskMetrics(snapshot(300, 80, 1700))
        store.receiveTaskMetrics(snapshot(300, 80, 1700)) // repeated publication cannot double-count
        store.finishTask(at: start.addingTimeInterval(65))
        let first = try #require(store.taskRuns.first)
        #expect(first.usage.total == 1060)
        #expect(first.usage.cacheRate == 0.8)
        #expect(first.duration == 65)
        #expect(first.firstAssistantTimestamp == 2)
        store.beginTask(at: start.addingTimeInterval(90))
        store.receiveTaskMetrics(snapshot(800, 100, 1700, 100))
        store.finishTask(at: start.addingTimeInterval(100))
        let second = try #require(store.taskRuns.last)
        #expect(second.usage.total == 620)
        #expect(second.cacheWarning)
        #expect(store.taskRuns.first?.duration == 65)
        let restored = AppStore(stateDirectory: dir)
        #expect(restored.taskRuns.count == 2)
        #expect(restored.taskRuns.first?.duration == 65)
        #expect(restored.taskRuns.first?.firstAssistantTimestamp == 2)
        #expect(restored.taskRuns.last?.usage.total == 620)
    }
    @Test @MainActor func taskTimerWaitsForSettlementAcrossBackgroundWork() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AppStore(stateDirectory: dir); store.selectedID = UUID()
        store.handle(.object(["type": .string("agent_start")]))
        let id = store.activeTaskID
        store.handle(.object(["type": .string("agent_end")]))
        store.handle(.object(["type": .string("prompt_result"), "sessionSettled": .bool(false)]))
        #expect(store.activeTaskID == id)
        #expect(store.activeTask?.endedAt == nil)
        store.handle(.object(["type": .string("agent_start")]))
        #expect(store.taskRuns.count == 1)
        store.handle(.object(["type": .string("session_settled")]))
        #expect(store.activeTaskID == nil)
        #expect(store.taskRuns.first?.endedAt != nil)
    }
    @Test @MainActor func warningsHaveExactBoundariesAndNoInputIsNotAMiss() {
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.selectedID = UUID(); store.beginTask()
        store.receiveTaskMetrics(snapshot(500, 10, 500, context: 149_999))
        #expect(store.activeTask?.cacheWarning == false)
        #expect(store.activeTask?.contextWarning == false)
        store.receiveTaskMetrics(snapshot(501, 10, 500, context: 150_000))
        #expect(store.activeTask?.cacheWarning == true)
        #expect(store.activeTask?.contextWarning == true)
        #expect(TokenUsage().cacheRate == nil)
        #expect(TokenUsage(.object(["input": .number(100)])).cacheRate == 0)
    }
    @Test @MainActor func shutdownFreezesInterruptedTask() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AppStore(stateDirectory: dir); store.selectedID = UUID(); store.beginTask()
        store.shutdown()
        #expect(store.taskRuns.first?.interrupted == true)
        #expect(AppStore(stateDirectory: dir).taskRuns.first?.endedAt != nil)
    }
    @Test @MainActor func invalidCompactionThresholdCannotChangeSettings() {
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let originalMode = store.compactionMode, originalThreshold = store.compactionThreshold
        for (mode, threshold) in [("percent", 100), ("tokens", 0), ("unknown", 80)] {
            store.applyCompaction(mode: mode, threshold: threshold)
            #expect(store.error != nil)
            #expect(store.compactionMode == originalMode)
            #expect(store.compactionThreshold == originalThreshold)
        }
    }
}
