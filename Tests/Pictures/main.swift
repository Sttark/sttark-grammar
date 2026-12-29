import AppKit

// Translate and the rewrites on a selection with pictures in it, in a real text box of this test's own (off
// screen). Claude is mocked and key presses go straight to the box, so nothing reaches the app in front.
final class MockAnthropic: URLProtocol {
    static var reply: (String) -> String = { $0 }
    static var system = "", sent = ""
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "api.anthropic.com" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let stream = request.httpBodyStream!
        stream.open()
        let body = try! JSONSerialization.jsonObject(with: stream) as! [String: Any]
        stream.close()
        Self.system = body["system"] as! String
        Self.sent = (body["messages"] as! [[String: Any]])[0]["content"] as! String
        let given = Self.sent.replacingOccurrences(of: "<text>\n", with: "").replacingOccurrences(of: "\n</text>", with: "")
        let out = Self.reply(given)
        let text = try! JSONSerialization.data(withJSONObject: ["chinese": out, "english": given, "message": out, "prompt": out])
        let data = try! JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": String(data: text, encoding: .utf8)!]], "usage": ["input_tokens": 1, "output_tokens": 1]] as [String: Any])
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    if !ok { print("FAIL \(what())"); exit(1) }
}

setenv("ANTHROPIC_API_KEY", "local-test-placeholder", 1)
URLProtocol.registerClass(MockAnthropic.self)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
let box = NSTextView(frame: window.contentView!.bounds)
box.allowsUndo = true
window.contentView!.addSubview(box)
window.orderBack(nil)
window.makeFirstResponder(box)
let mark = "\u{FFFC}"

/// Fills the box; each "#" is a picture. Selects `selected`, or everything.
func fill(_ s: String, select selected: NSRange? = nil) {
    let all = NSMutableAttributedString()
    for c in s {
        guard c == "#" else { all.append(NSAttributedString(string: String(c))); continue }
        let a = NSTextAttachment()
        a.image = NSImage(size: NSSize(width: 80, height: 60))
        all.append(NSAttributedString(attachment: a))
    }
    box.textStorage!.setAttributedString(all)
    box.setSelectedRange(selected ?? NSRange(location: 0, length: all.length))
}
func pictures() -> [NSTextAttachment] {
    var out: [NSTextAttachment] = []
    box.textStorage!.enumerateAttribute(.attachment, in: NSRange(location: 0, length: box.textStorage!.length)) { a, _, _ in
        if let a = a as? NSTextAttachment { out.append(a) }
    }
    return out
}
func spin(_ seconds: Double = 8, until ok: () -> Bool) {
    let end = Date().addingTimeInterval(seconds)
    while !ok() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
}

func textArea(_ e: AXUIElement) -> AXUIElement? {
    if AX.string(e, kAXRoleAttribute) == "AXTextArea" { return e }
    for c in AX.children(e) { if let hit = textArea(c) { return hit } }
    return nil
}
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
AX.testBox = (AX.attr(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute) as? [AXUIElement])?.compactMap(textArea).first
check(AX.testBox != nil, "can't read this test's own text box: \(AX.attr(AXUIElementCreateApplication(getpid()), kAXRoleAttribute) as? String ?? "no app") \((AX.attr(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute) as? [AXUIElement])?.count ?? -1) windows")

let controller = Controller()
let menu = NSStatusBar.system.statusItem(withLength: 0)
controller.statusItem = menu
Controller.pressKey = { code, flags in
    DispatchQueue.main.async {              // like a real key press, it lands a moment later
        switch (code, flags) {
        case (9, .maskCommand): box.pasteAsPlainText(nil)
        case (51, []): box.deleteBackward(nil)
        default: check(false, "unexpected key \(code)")
        }
    }
}
let translator = controller.translator
translator.pictures = controller.pictureAccess
let clipboard = NSPasteboard.general.string(forType: .string)

/// Translates the selection and gives back whether it was replaced.
func translate() -> Bool {
    var replaced: Bool?
    var access = controller.pictureAccess
    let go = access.replace
    access.replace = { p, reply, done in go(p, reply) { replaced = $0; done($0) } }
    translator.pictures = access
    let around = translator.pictures.find()
    check(around != nil, "the picture in the selection wasn't seen")
    translator.run("unused", editable: true, anchor: .zero, around: around)
    spin { replaced != nil }
    check(replaced != nil, "no answer")
    return replaced!
}
let chinese = ["Please check this part.": "请检查这个零件。", "The hole is too small.": "孔太小了。", "Thanks": "谢谢"]
let toChinese = { (s: String) in chinese.reduce(s) { $0.replacingOccurrences(of: $1.key, with: $1.value) } }

MockAnthropic.reply = toChinese
fill("Please check this part.\n#\nThe hole is too small.\n#\nThanks")
var before = pictures()
check(translate(), "not replaced")
check(MockAnthropic.sent == "Please check this part.\n\n[picture 1]\n\nThe hole is too small.\n\n[picture 2]\n\nThanks", "sent \(MockAnthropic.sent.debugDescription)")
check(MockAnthropic.system.contains("[picture 1]"), "Claude wasn't told about the picture lines")
check(box.string == "请检查这个零件。\n\(mark)\n孔太小了。\n\(mark)\n谢谢", "box has \(box.string.debugDescription)")
check(zip(pictures(), before).allSatisfy { $0 === $1 } && pictures().count == 2, "the pictures changed")
check(!translator.result.contains("[picture") && NSPasteboard.general.string(forType: .string) == translator.result, "clipboard or card has picture lines")
print("PASS Translate keeps the pictures between the lines it replaces")

fill("#\nPlease check this part.\n#")
before = pictures()
check(translate(), "not replaced")
check(!MockAnthropic.system.contains("[picture 1]"), "picture lines rule sent with none in the text")
check(box.string == "\(mark)\n请检查这个零件。\n\(mark)" && zip(pictures(), before).allSatisfy { $0 === $1 }, "box has \(box.string.debugDescription)")
print("PASS pictures at the ends of the selection stay")

fill("Hi. Please check this part.\n#\nP11345\n#\nThanks Bob", select: NSRange(location: 4, length: 45 - 4))
check(translate(), "not replaced")
check(box.string == "Hi. 请检查这个零件。\n\(mark)\nP11345\n\(mark)\n谢谢 Bob" && pictures().count == 2, "box has \(box.string.debugDescription)")
print("PASS only the selected part changes; a piece that stays the same is left alone")

for bad in ["零件。\n\n孔太小了。", "[picture 1]\n零件。孔太小了。", "零件。\n[picture 2]\n孔太小了。"] {
    MockAnthropic.reply = { _ in bad }
    fill("Please check this part.\n#\nThe hole is too small.")
    let text = box.string
    check(!translate() && box.string == text && pictures().count == 1, "pasted \(bad.debugDescription)")
}
MockAnthropic.reply = { s in DispatchQueue.main.sync { box.setSelectedRange(NSRange(location: 0, length: 3)) }; return toChinese(s) }
fill("Please check this part.\n#\nThe hole is too small.")
check(!translate() && pictures().count == 1 && box.string.hasPrefix("Please"), "pasted over a changed selection")
print("PASS nothing is pasted when Claude loses a picture or the selection changes")

for rewriter in [controller.communicationRewriter, controller.promptRewriter] {
    rewriter.pictures = controller.pictureAccess
    MockAnthropic.reply = { $0.replacingOccurrences(of: "chk this", with: "Please check this part.").replacingOccurrences(of: "hole 2 small", with: "The hole is too small.") }
    fill("chk this\n#\nhole 2 small")
    before = pictures()
    rewriter.rewriteSelection(anchor: .zero, model: .haiku)
    spin { rewriter.presentation == "notice" }
    check(box.string == "Please check this part.\n\(mark)\nThe hole is too small." && zip(pictures(), before).allSatisfy { $0 === $1 }, "box has \(box.string.debugDescription)")
    check((rewriter.panel.contentView as? ClickThroughHostingView<PromptNotice>)?.rootView.message.hasSuffix("pictures kept") == true, "wrong notice")
    rewriter.close()
}
print("PASS both rewrites keep the picture")

fill("No picture here")
check(controller.picturesInSelection() == nil, "saw a picture in plain text")
fill("#")
check(controller.picturesInSelection()?.text == "", "a picture alone counts as text")
fill("Text\n#", select: NSRange(location: 0, length: 4))
check(controller.picturesInSelection() == nil, "a picture outside the selection counted")
print("PASS a selection with no picture goes the usual way")

if let clipboard { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(clipboard, forType: .string) }
