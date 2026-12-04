import Foundation
import Testing
@testable import OMPDesktop

struct SessionNavigationTests {
    @Test func treeRetainsBranchesAndFindsVisibleAncestorOfHiddenLeaf() throws {
        let snapshot = try JSONDecoder().decode(JSON.self, from: Data("""
        {"leafId":"meta","tree":[{"entry":{"id":"root","type":"custom"},"children":[
          {"entry":{"id":"a","parentId":"root","type":"message","message":{"role":"user","content":"first"}},"children":[]},
          {"entry":{"id":"b","parentId":"root","type":"message","message":{"role":"assistant","content":"other branch"}},"children":[
            {"entry":{"id":"meta","parentId":"b","type":"custom"},"children":[]}
          ]}
        ]}]}
        """.utf8))
        let rows = SessionTreeRow.parse(snapshot)
        #expect(rows.map(\.id) == ["a", "b"])
        #expect(rows.allSatisfy { $0.depth == 1 })
        #expect(rows.first(where: \.active)?.id == "b")
        #expect(rows[0].title == "first")
    }
    @Test @MainActor func btwStreamsIntoLatestFollowUpWithoutChangingMainTask() throws {
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.selectedID = UUID(); store.beginTask(); store.busy = true
        let task = store.activeTaskID
        let record = try JSONDecoder().decode(JSON.self, from: Data("""
        {"id":"topic","question":"original","answer":"original answer","status":"complete",
         "followUps":[{"question":"follow up","answer":"","status":"running"}]}
        """.utf8))
        store.handle(.object(["type": .string("btw_record"), "record": record]))
        store.handle(.object(["type": .string("btw_delta"), "recordId": .string("topic"), "delta": .string("side answer")]))
        #expect(store.btwTopics[0].raw["answer"].string == "original answer")
        #expect(store.btwTopics[0].turns.last?["answer"].string == "side answer")
        #expect(store.messages.isEmpty)
        #expect(store.busy && store.activeTaskID == task)
        store.btwTopics[0].interrupt()
        store.handle(.object(["type": .string("btw_delta"), "recordId": .string("topic"), "delta": .string("late")]))
        #expect(store.btwTopics[0].status == "interrupted")
        #expect(store.btwTopics[0].turns.last?["answer"].string == "side answer")
    }
    @Test func treeAndBtwAreDiscoverableEvenBeforeEngineCatalogLoads() {
        let names = SlashCommands.suggestions("/", commands: SlashCommands.catalog([])).map { $0["name"].string }
        #expect(names.contains("tree"))
        #expect(names.contains("btw"))
        #expect(SlashCommands.suggestions("/bt", commands: SlashCommands.catalog([])).first?["name"].string == "btw")
    }
    @Test @MainActor func startedBtwAcknowledgementCannotOverwriteCompletedStream() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let executable = dir.appendingPathComponent("fixture")
        try """
        #!/usr/bin/python3
        import json,sys
        for line in sys.stdin:
            request=json.loads(line)
            assert request['type']=='btw'
            record={'id':'topic','question':request['question'],'answer':'','status':'running'}
            final=dict(record,answer='finished answer',status='complete')
            frames=[{'type':'btw_record','record':record},
                    {'type':'response','id':request['id'],'success':True,'data':{'record':record}},
                    {'type':'btw_record','record':final}]
            sys.stdout.write(''.join(json.dumps(f)+'\\n' for f in frames));sys.stdout.flush()
        """.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let store = AppStore(stateDirectory: dir)
        try await store.rpc.start(executable: executable.path, cwd: dir.path, session: nil, approval: "write", plan: false)
        defer { store.rpc.stop() }
        store.connected = true; store.busy = true
        store.showInspector = true
        store.askBtw("why?")
        for _ in 0..<40 {
            if store.btwTopics.first?.status == "complete" && !store.btwStarting { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(store.btwTopics.first?.raw["answer"].string == "finished answer")
        #expect(!store.btwRunning)
        #expect(store.messages.isEmpty && store.busy)
        #expect(store.showBtw && !store.showInspector)
    }
}
