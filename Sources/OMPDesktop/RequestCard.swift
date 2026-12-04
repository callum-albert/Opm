import SwiftUI
import AppKit
import WebKit

struct RequestCard: View {
    @Bindable var store: AppStore
    let request: UIRequest
    @ViewState private var input = ""
    @ViewState private var answers: [String: Set<String>] = [:]
    @ViewState private var custom: [String: String] = [:]
    var body: some View {
        Group {
            if request.isApproval { confirmation }
            else { generic }
        }
        .onAppear { input = request.frame["prefill"].string }
        .background(RequestKeyboard(request: request) { fields in store.respond(request, fields: fields) }.frame(width: 0, height: 0))
    }
    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "hand.raised.fill").font(.system(size: 15)).foregroundStyle(.orange).frame(width: 20)
                VStack(alignment: .leading, spacing: 5) {
                    Text(request.method == "select" ? "允许这次操作？" : request.frame["title"].string.isEmpty ? "OMP 需要你的确认" : request.frame["title"].string).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            ScrollView {
                Text(request.method == "select" ? request.frame["title"].string : request.frame["message"].string)
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(3).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 92)
            HStack(spacing: 8) {
                let extra = request.frame["options"].array.filter { $0.string != request.approvalOption && $0.string != "Deny" }
                if request.method == "select", !extra.isEmpty {
                    Menu("更多授权") {
                        ForEach(Array(extra.enumerated()), id: \.offset) { _, option in
                            Button(option.string) { store.respond(request, fields: ["value": option]) }
                        }
                    }.menuStyle(.borderlessButton).fixedSize()
                }
                Spacer()
                Button("拒绝 · Esc") { store.respond(request, fields: request.approvalResponse(allow: false)) }
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                Button("允许一次 ↵") { store.respond(request, fields: request.approvalResponse(allow: true)) }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .frame(maxWidth: 460, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
    private var generic: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Image(systemName: "bubble.left.and.text.bubble.right").foregroundStyle(Color.accentColor); Text(request.frame["title"].string.isEmpty ? "OMP 需要你的确认" : request.frame["title"].string).font(.system(size: 12.5, weight: .semibold)); Spacer(); Button("取消") { store.respond(request, fields: ["cancelled": .bool(true)]) }.font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(.secondary) }
            switch request.method {
            case "select":
                ScrollView { VStack(alignment: .leading, spacing: 8) { ForEach(Array(request.frame["options"].array.enumerated()), id: \.offset) { _, option in
                    Button { store.respond(request, fields: ["value": option]) } label: { Text(option.string).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading).padding(10).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8)) }.buttonStyle(.plain)
                } } }.frame(maxHeight: 220)
            case "input", "editor":
                if request.frame["secret"].bool { SecureField(request.frame["placeholder"].string, text: $input).textFieldStyle(.roundedBorder) }
                else { TextField(request.frame["placeholder"].string, text: $input, axis: .vertical).lineLimit(2...6).textFieldStyle(.roundedBorder) }
                HStack { Spacer(); Button("提交") { store.respond(request, fields: ["value": .string(input)]) }.buttonStyle(.borderedProminent) }
            case "ask":
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        ForEach(Array(request.frame["questions"].array.enumerated()), id: \.offset) { _, q in
                            Text(q["question"].string).font(.system(size: 12, weight: .medium))
                            ForEach(Array(q["options"].array.enumerated()), id: \.offset) { _, option in
                                let key = q["id"].string; let label = option["label"].string
                                Toggle(isOn: Binding(get: { answers[key, default: []].contains(label) }, set: { on in if q["multi"].bool { if on { answers[key, default: []].insert(label) } else { answers[key, default: []].remove(label) } } else { answers[key] = on ? [label] : [] } })) { VStack(alignment: .leading, spacing: 3) { Text(label); if !option["description"].string.isEmpty { Text(option["description"].string).foregroundStyle(.secondary) } }.font(.system(size: 11)) }.toggleStyle(.checkbox)
                            }
                            TextField("补充回答…", text: Binding(get: { custom[q["id"].string] ?? "" }, set: { custom[q["id"].string] = $0 })).textFieldStyle(.roundedBorder)
                        }
                    }
                }.frame(maxHeight: 250)
                HStack { Spacer(); Button("提交回答") {
                    let values = request.frame["questions"].array.map { q -> JSON in let key = q["id"].string; return .object(["id": .string(key), "selectedOptions": .array(Array(answers[key, default: []]).sorted().map(JSON.string)), "customInput": .string(custom[key] ?? "")]) }
                    store.respond(request, fields: ["answers": .array(values)])
                }.buttonStyle(.borderedProminent) }
            case "form":
                NativeForm(html: request.frame["html"].string) { fields in store.respond(request, fields: ["data": fields]) }.frame(height: 250)
            case "open_url":
                Text(request.frame["instructions"].string).font(.system(size: 12)).foregroundStyle(.secondary)
                Text(request.frame["url"].string).font(.system(size: 10, design: .monospaced)).textSelection(.enabled).lineLimit(3)
                Button("在浏览器中打开登录页面") { let value = request.frame["launchUrl"].string.isEmpty ? request.frame["url"].string : request.frame["launchUrl"].string; if let url = URL(string: value), ["http", "https"].contains(url.scheme ?? "") { NSWorkspace.shared.open(url) }; store.requests.removeAll { $0.id == request.id } }.buttonStyle(.borderedProminent)
            default: EmptyView()
            }
        }.padding(14).frame(maxWidth: 560).glassPanel(14)
    }
}
// Bind keys to this card's window and current request, including consecutive select approvals.
struct RequestKeyboard: NSViewRepresentable {
    let request: UIRequest
    var respond: ([String: JSON]) -> Void
    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) { view.request = request; view.respond = respond }
    static func dismantleNSView(_ view: KeyView, coordinator: ()) { view.removeMonitor() }
    final class KeyView: NSView {
        var request: UIRequest?
        var respond: (([String: JSON]) -> Void)?
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }
        func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, NSApp.keyWindow === window,
                  (window.firstResponder as? NSTextView)?.hasMarkedText() != true,
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  let fields = request?.keyboardResponse(keyCode: event.keyCode) else { return false }
            if !event.isARepeat { respond?(fields) }
            return true
        }
        func removeMonitor() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
        deinit { removeMonitor() }
    }
}
struct NativeForm: NSViewRepresentable {
    let html: String; var submit: (JSON) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(submit: submit) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "submit")
        let web = WKWebView(frame: .zero, configuration: config); web.navigationDelegate = context.coordinator
        let wrapped = """
        <html><head><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:"><style>:root{color-scheme:light dark}body{font:13px -apple-system;background:transparent;margin:8px}input,select,textarea,button{font:inherit;padding:8px;border:1px solid #8885;border-radius:7px;margin:5px}label{display:block;margin:8px 0}button{cursor:pointer}</style></head><body><form id="omp-host">\(html)</form><script>document.addEventListener('submit',e=>{e.preventDefault();const f=e.target;const out={};for(const el of f.elements){if(!el.name||el.disabled)continue;if(el.type==='checkbox'){if(!out[el.name])out[el.name]=[];if(el.checked)out[el.name].push(el.value)}else if(el.type==='radio'){if(el.checked)out[el.name]=el.value}else if(el.tagName==='SELECT'&&el.multiple){out[el.name]=Array.from(el.selectedOptions).map(o=>o.value)}else if(!['submit','button'].includes(el.type)){out[el.name]=el.value}}window.webkit.messageHandlers.submit.postMessage(out)})</script></body></html>
        """
        web.loadHTMLString(wrapped, baseURL: nil); return web
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var submit: (JSON) -> Void; init(submit: @escaping (JSON) -> Void) { self.submit = submit }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) { if let d = try? JSONSerialization.data(withJSONObject: message.body), let j = try? JSONDecoder().decode(JSON.self, from: d) { submit(j) } }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { decisionHandler(navigationAction.request.url?.scheme == "about" ? .allow : .cancel) }
    }
}
