import Foundation
import UIKit
import Vision
import ImageIO

// MARK: - 端末内 OCR

enum OCR {
    static func recognize(_ image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "" }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["ja-JP", "en-US"]
                req.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
                try? handler.perform([req])
                let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                cont.resume(returning: lines.joined(separator: "\n"))
            }
        }
    }

    /// 保存用に縮めた JPEG
    static func jpeg(_ image: UIImage, maxSide: CGFloat = 1600) -> Data? {
        let s = image.size
        let scale = min(1, maxSide / max(s.width, s.height))
        let size = CGSize(width: s.width * scale, height: s.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return img.jpegData(compressionQuality: 0.6)
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

// MARK: - 文から題名・科目・期限を取り出す

struct ParsedTask {
    var title: String
    var subject: Subject?
    var due: Date?
}

enum QuickParser {
    /// 科目のよくある呼び方 → 科目名に含まれる語
    static let keywords: [(String, String)] = [
        ("英作", "英"), ("英語", "英"), ("LANDMARK", "英"), ("英コミュ", "英"), ("論表", "論理"),
        ("数学", "数学"), ("数II", "数学"), ("世界史", "世界史"), ("日本史", "日本史"), ("地学", "地学"),
        ("古典", "古典"), ("古文", "古典"), ("漢文", "古典"), ("化学", "化学"), ("物理", "物理"),
        ("生物", "生物"), ("現代文", "国語"), ("現国", "国語"), ("体育", "体育"), ("保健", "保健")
    ]

    static func parse(_ text: String, subjects: [Subject], now: Date = .now) -> ParsedTask {
        var rest = text
        let due = takeDate(&rest, now: now)
        let subject = takeSubject(&rest, subjects: subjects)
        var title = rest.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { title = subject.map { "\($0.label)の課題" } ?? "（題名なし）" }
        return ParsedTask(title: title, subject: subject, due: due)
    }

    /// OCR の文字から候補を作る
    static func parseOCR(_ text: String, subjects: [Subject], now: Date = .now) -> ParsedTask {
        let lines = text.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let dueWords = ["期限", "締切", "締め切り", "〆切", "提出日", "Due", "due", "まで"]
        var due: Date?
        for l in lines where dueWords.contains(where: { l.contains($0) }) {
            var tmp = l
            if let d = takeDate(&tmp, now: now) { due = d; break }
        }
        if due == nil {
            var all = text
            due = takeDate(&all, now: now)
        }
        var whole = text
        let subject = takeSubject(&whole, subjects: subjects)
        let taskWords = ["課題", "レポート", "ワーク", "プリント", "宿題", "提出", "Assignment", "assignment", "感想文", "ノート"]
        var title = lines.first(where: { l in taskWords.contains(where: { l.contains($0) }) && l.count >= 3 })
            ?? lines.first(where: { $0.count >= 3 }) ?? "スクショから取り込んだ課題"
        for w in dueWords where title.contains(w) {
            if let r = title.range(of: w) { title = String(title[..<r.lowerBound]) }
        }
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " ・:：　"))
        if title.count > 40 { title = String(title.prefix(40)) }
        if title.isEmpty { title = "スクショから取り込んだ課題" }
        return ParsedTask(title: title, subject: subject, due: due)
    }

    // MARK: 内部

    private static func firstMatch(_ pattern: String, in s: String) -> (NSRange, [String])? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var groups: [String] = []
        for i in 0..<m.numberOfRanges {
            let r = m.range(at: i)
            groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
        }
        return (m.range, groups)
    }

    private static func remove(_ r: NSRange, from s: inout String) {
        let ns = s as NSString
        s = ns.replacingCharacters(in: r, with: " ")
    }

    static func takeDate(_ s: inout String, now: Date) -> Date? {
        let words: [(String, Int)] = [("明後日", 2), ("あさって", 2), ("明日", 1), ("あした", 1), ("今日", 0), ("きょう", 0)]
        for (w, n) in words {
            if let r = s.range(of: w) {
                s.replaceSubrange(r, with: " ")
                return D.endOfDay(D.add(n, to: now))
            }
        }
        if case let (r, g)? = firstMatch("(\\d{1,2})\\s*[/月]\\s*(\\d{1,2})日?(?:\\s*[（(][日月火水木金土][)）])?", in: s),
           let m = Int(g[1]), let d = Int(g[2]), (1...12).contains(m), (1...31).contains(d) {
            remove(r, from: &s)
            let y = D.cal.component(.year, from: now)
            var comps = DateComponents(year: y, month: m, day: d)
            if let date = D.cal.date(from: comps), D.offset(date, from: now) < -60 {
                comps.year = y + 1
            }
            return D.cal.date(from: comps).map(D.endOfDay)
        }
        if case let (r, g)? = firstMatch("(来週)?\\s*([日月火水木金土])曜日?", in: s),
           let idx = D.weekdays.firstIndex(of: g[2]) {
            remove(r, from: &s)
            let today = D.weekday(now) - 1
            var diff = (idx - today + 7) % 7
            if diff == 0 { diff = 7 }
            if !g[1].isEmpty && diff < 7 { diff += 7 }
            return D.endOfDay(D.add(diff, to: now))
        }
        return nil
    }

    static func takeSubject(_ s: inout String, subjects: [Subject]) -> Subject? {
        // 正式名 → 略称 → よくある呼び方 の順で探す
        for sub in subjects where !sub.name.isEmpty {
            if let r = s.range(of: sub.name) { s.replaceSubrange(r, with: " "); return sub }
        }
        for sub in subjects where !sub.short.isEmpty {
            if let r = s.range(of: sub.short) { s.replaceSubrange(r, with: " "); return sub }
        }
        for (k, v) in keywords {
            guard let r = s.range(of: k) else { continue }
            if let sub = subjects.first(where: { $0.name.contains(v) || $0.short.contains(v) }) {
                s.replaceSubrange(r, with: " ")
                return sub
            }
        }
        return nil
    }
}
