import Foundation

struct Session: Codable {
    var index: Int
    var elapsed: TimeInterval = 0
    var start: Date? = Date()
    func seconds(_ now: Date) -> Double { elapsed + max(0, start.map { now.timeIntervalSince($0) } ?? 0) }
    mutating func toggle(_ now: Date) {
        if start == nil { start = now }
        else { elapsed = seconds(now); start = nil }
    }
}

enum TaskSection: String {
    case main = "Main", side = "Side"
    static let template = main.rawValue + "\n" + side.rawValue
    static let initialSelection = NSRange(location:main.rawValue.utf16.count, length:0)
}

struct Note: Codable {
    var text = TaskSection.template
    var pinned = true
    var editing = true
    var gray = 0.13
    var opacity = 0.94
    var autoSize = true
    var frame: String?
    var session: Session?

    // A note containing only Return, spaces or tabs also looks empty to the user.
    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

    mutating func prepareForOpening() -> NSRange? {
        if isBlank {
            text = TaskSection.template
            editing = true
        }
        guard text == TaskSection.template else { return nil }
        return TaskSection.initialSelection
    }
}

struct Row {
    let range: NSRange
    let mark: NSRange
    let body: String
    let done: Bool
    let task: Bool
    let heading: Int
    let bullet: Bool
    var canFocus:Bool { task && !done && !body.trimmingCharacters(in:.whitespaces).isEmpty }
    var check: Int { mark.location + 3 }
    var isSection: Bool {
        // Bare labels keep the default editor uncluttered. Also accept Markdown headings.
        mark.location == range.location && (mark.length == 0 || heading > 0)
            && TaskSection(rawValue:body) != nil
    }

    static let pattern = try! NSRegularExpression(pattern: #"^([ \t]*)(?:([-*] \[[ xX]\] )|(#{1,6} )|([-*] )|(> ))"#)
    static func parse(_ text: String) -> [Row] {
        let ns = text as NSString
        var rows = [Row]()
        var i = 0
        while i < ns.length {
            var end = 0, next = 0
            ns.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location:i,length:0))
            let r = NSRange(location:i,length:end-i)
            let s = ns.substring(with:r) as NSString
            let match = pattern.firstMatch(in:s as String, range:NSRange(location:0,length:r.length))
            let offset = match?.range(at:1).length ?? 0
            let count = match?.range.length ?? 0
            let task = (match?.range(at:2).length ?? 0) > 0
            let mark = NSRange(location:i+offset,length:count-offset)
            rows.append(Row(range:r, mark:mark, body:s.substring(from:count),
                         done:task && ns.character(at:mark.location+3) != 32, task:task,
                         heading:max(0,(match?.range(at:3).length ?? 0)-1),
                         bullet:(match?.range(at:4).length ?? 0) > 0))
            i = next
        }
        return rows
    }
}
