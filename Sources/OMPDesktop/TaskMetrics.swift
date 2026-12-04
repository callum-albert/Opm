import SwiftUI

struct TokenUsage: Codable, Equatable {
    var input = 0.0
    var output = 0.0
    var cacheRead = 0.0
    var cacheWrite = 0.0
    init() {}
    init(_ value: JSON) {
        input = max(0, value["input"].number); output = max(0, value["output"].number)
        cacheRead = max(0, value["cacheRead"].number); cacheWrite = max(0, value["cacheWrite"].number)
    }
    var total: Double { input + output + cacheRead + cacheWrite }
    var cacheRate: Double? {
        let prompt = input + cacheRead + cacheWrite
        return prompt > 0 ? cacheRead / prompt : nil
    }
    func since(_ baseline: Self) -> Self {
        var result = Self()
        result.input = max(0, input - baseline.input); result.output = max(0, output - baseline.output)
        result.cacheRead = max(0, cacheRead - baseline.cacheRead); result.cacheWrite = max(0, cacheWrite - baseline.cacheWrite)
        return result
    }
}

struct TaskRun: Identifiable, Codable {
    var id = UUID()
    var conversationID: UUID
    var startedAt = Date()
    var endedAt: Date?
    var lastUpdated = Date()
    var interrupted = false
    var baseline: TokenUsage
    var usage = TokenUsage()
    var contextTokens: Double?
    var contextWindow: Double?
    var firstAssistantTimestamp: Double?
    var firstAssistantMessageID: String?
    var duration: TimeInterval { max(0, (endedAt ?? Date()).timeIntervalSince(startedAt)) }
    var contextWarning: Bool { (contextTokens ?? 0) >= 150_000 }
    var cacheWarning: Bool { usage.cacheRate.map { $0 < 0.5 } ?? false }
}

extension AppStore {
    var currentTaskRuns: [TaskRun] { taskRuns.filter { $0.conversationID == selectedID } }
    var activeTask: TaskRun? { taskRuns.first { $0.id == activeTaskID } }
    func beginTask(at date: Date = Date()) {
        guard activeTaskID == nil, let selectedID else { return }
        let run = TaskRun(conversationID: selectedID, startedAt: date, lastUpdated: date, baseline: usageTotals)
        taskRuns.append(run); activeTaskID = run.id
    }
    func receiveTaskMetrics(_ snapshot: JSON) {
        usageTotals = TokenUsage(snapshot["usage"])
        modelContextWindow = snapshot["contextWindow"].number
        compactionPoint = snapshot["compaction"]["tokens"]
        if snapshot["context"] != .null { context = snapshot["context"] }
        guard let i = taskRuns.firstIndex(where: { $0.id == activeTaskID }) else { return }
        taskRuns[i].usage = usageTotals.since(taskRuns[i].baseline)
        taskRuns[i].lastUpdated = Date()
        if case .number(let tokens) = snapshot["context"]["tokens"] { taskRuns[i].contextTokens = tokens }
        if modelContextWindow > 0 { taskRuns[i].contextWindow = modelContextWindow }
    }
    func finishTask(interrupted: Bool = false, at date: Date = Date()) {
        guard let i = taskRuns.firstIndex(where: { $0.id == activeTaskID }) else { return }
        taskRuns[i].endedAt = date; taskRuns[i].lastUpdated = date; taskRuns[i].interrupted = interrupted
        activeTaskID = nil
        persist()
    }
    func applyCompaction(mode: String, threshold: Int) {
        guard !busy, activeTaskID == nil else { error = "请先停止当前任务再修改自动压缩设置"; return }
        guard ["default", "off", "percent", "tokens"].contains(mode),
              !["percent", "tokens"].contains(mode) || (1...(mode == "percent" ? 99 : 10_000_000)).contains(threshold) else {
            error = "请输入有效阈值：百分比 1–99，Token 数 1–10,000,000"; return
        }
        compactionMode = mode; compactionThreshold = threshold
        UserDefaults.standard.set(mode, forKey: "compactionMode")
        UserDefaults.standard.set(threshold, forKey: "compactionThreshold")
        if currentWorkspace != nil { connect() }
    }
}

struct TaskDurationHeader: View {
    var run: TaskRun
    @ViewState private var showUsage = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if run.endedAt == nil {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    duration(max(0, timeline.date.timeIntervalSince(run.startedAt)))
                }
            } else {
                Button { showUsage.toggle() } label: {
                    HStack(spacing: 6) { duration(run.duration); Image(systemName: "chevron.down").font(.system(size: 9)) }
                }.buttonStyle(.plain)
                    .popover(isPresented: $showUsage) {
                        TaskUsageFooter(run: run, context: .null, window: run.contextWindow ?? 0).padding(18)
                    }
            }
            Divider().opacity(0.4)
        }.font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            .help("本次 Token \(TaskUsageFooter.tokens(run.usage.total))，缓存读取 \(TaskUsageFooter.tokens(run.usage.cacheRead))")
    }
    private func duration(_ elapsed: TimeInterval) -> some View {
        let seconds = run.endedAt == nil ? Int(elapsed) : max(1, Int(elapsed.rounded()))
        let time = seconds < 60 ? "\(seconds) 秒" : "\(seconds / 60) 分 \(seconds % 60) 秒"
        return Text("\(run.endedAt == nil ? "执行中" : run.interrupted ? "已停止" : "已完成")，用时 \(time)")
    }
}

struct TaskUsageFooter: View {
    var run: TaskRun?
    var context: JSON
    var window: Double
    private var contextTokens: Double? {
        if case .number(let tokens) = context["tokens"] { return tokens }
        return run?.contextTokens
    }
    var body: some View {
        HStack(spacing: 22) {
            Label(contextTokens.map { "上下文 \(Self.tokens($0))\(window > 0 ? " / \(Self.tokens(window))" : "")" } ?? "上下文 —", systemImage: "circle.dotted")
                .foregroundStyle((contextTokens ?? 0) >= 150_000 ? Color.red : Color.secondary)
                .help("当前上下文 / 模型窗口；上下文达到 150,000 Token 时标红")
            Label(usageLabel, systemImage: "internaldrive")
                .foregroundStyle(run?.endedAt != nil && run?.cacheWarning == true ? Color.red : Color.secondary)
                .help("累计本次任务已记录的输入、输出、缓存读写 Token，含工具循环、自动压缩及子任务回传用量。缓存命中率 = 缓存读取 ÷（输入 + 缓存读取 + 缓存写入）；低于 50% 标红。无输入用量时不判定缓存失效。")
        }.font(.system(size: 11)).monospacedDigit().frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
    }
    private var usageLabel: String {
        guard let run else { return "本次 Token —（缓存 —）" }
        guard run.endedAt != nil else { return "本次 Token 统计中…" }
        let rate = run.usage.cacheRate.map { " · \(Int($0 * 100))%" } ?? " · —"
        return "本次 Token \(Self.tokens(run.usage.total))（缓存 \(Self.tokens(run.usage.cacheRead))\(rate)）"
    }
    static func tokens(_ count: Double) -> String {
        count.formatted(.number.precision(.fractionLength(0)))
    }
}
