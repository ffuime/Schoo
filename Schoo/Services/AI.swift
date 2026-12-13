import Foundation
import Security
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - AI の結果

/// AI が画像や文字から読み取った課題
struct AITask {
    var title: String
    var subject: String
    var due: Date?
    var how: String
    var estMinutes: Int
    var steps: [String]
}

enum AIEngine: String, CaseIterable, Identifiable {
    case device, claude
    var id: String { rawValue }
    var label: String { self == .device ? "端末内（Apple）" : "Claude" }
}

enum AIError: LocalizedError {
    case unavailable(String)
    case noKey
    case refused
    case http(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .unavailable(let why): return why
        case .noKey: return "設定で Claude の API キーを入れてください"
        case .refused: return "AI がこの内容を扱えませんでした"
        case .http(let code, let msg): return "Claude との通信に失敗しました（\(code)）\(msg.isEmpty ? "" : "：" + msg)"
        case .badResponse: return "AI の返事を読み取れませんでした"
        }
    }
}

// MARK: - AI の窓口

enum AI {
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "ai.enabled") as? Bool ?? true
    }

    static var engine: AIEngine {
        AIEngine(rawValue: UserDefaults.standard.string(forKey: "ai.engine") ?? "") ?? .device
    }

    /// いまの設定で使えるか。使えないときは理由を返す
    static func status(_ e: AIEngine = engine) -> String? {
        switch e {
        case .device: return DeviceAI.unavailableReason
        case .claude: return Keychain.apiKey == nil ? AIError.noKey.errorDescription : nil
        }
    }

    static var ready: Bool { enabled && status() == nil }

    /// 取り込んだ画像（と読み取った文字）から課題を読み取る
    static func extractTasks(ocrText: String, image: UIImage?, subjects: [String], now: Date = .now) async throws -> [AITask] {
        let prompt = Prompts.extract(ocrText: ocrText, subjects: subjects, now: now)
        switch engine {
        case .device:
            return try await DeviceAI.extract(prompt: prompt)
        case .claude:
            return try await ClaudeAI.extract(prompt: prompt, image: image)
        }
    }

    /// 課題を、すぐ取りかかれる小さな手順に分ける
    static func breakDown(title: String, subject: String, memo: String, due: Date?, now: Date = .now) async throws -> [String] {
        let prompt = Prompts.breakDown(title: title, subject: subject, memo: memo, due: due, now: now)
        switch engine {
        case .device: return try await DeviceAI.steps(prompt: prompt)
        case .claude: return try await ClaudeAI.steps(prompt: prompt)
        }
    }

    /// "2026-12-18" → 日付（その日の終わり）
    static func parseDay(_ s: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: s.trimmingCharacters(in: .whitespaces)) else { return nil }
        return D.endOfDay(d)
    }

    static func dayString(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd (EEE)"
        return f.string(from: d)
    }
}

// MARK: - 指示文

enum Prompts {
    static let system = """
    あなたは日本の高校生の課題管理を手伝うアシスタントです。
    プリント・黒板・スクリーンショットなどから、提出しなければならない課題だけを取り出します。
    書かれていないことは推測で埋めず、分からない項目は空にします。
    """

    static func extract(ocrText: String, subjects: [String], now: Date) -> String {
        """
        今日は \(AI.dayString(now)) です。
        登録されている科目：\(subjects.joined(separator: "、"))

        次の文字（画像から読み取ったもの。誤字が混じることがあります）から課題を取り出してください。
        - title：短い題名（例：「数学ワーク P128〜133」）
        - subject：上の科目名のどれか。当てはまらなければ空
        - due：提出期限を yyyy-MM-dd で。「来週月曜」「明日」なども今日から計算する。書かれていなければ空
        - how：提出方法（「紙で提出」「Classroom」「ノート提出」など）。分からなければ空
        - estMinutes：かかりそうな時間（分）。分からなければ 30
        - steps：取りかかる手順を 2〜5 個（短く）
        課題が見つからなければ tasks は空にします。

        ---
        \(ocrText.isEmpty ? "（文字は読み取れませんでした。画像を見て判断してください）" : ocrText)
        """
    }

    static func breakDown(title: String, subject: String, memo: String, due: Date?, now: Date) -> String {
        """
        今日は \(AI.dayString(now)) です。
        課題：\(title)
        科目：\(subject.isEmpty ? "不明" : subject)
        期限：\(due.map { AI.dayString($0) } ?? "なし")
        メモ：\(memo.isEmpty ? "なし" : memo)

        この課題を、高校生がすぐ取りかかれる小さな手順 3〜6 個に分けてください。
        それぞれ 20 文字くらいまでの短い文にします。
        """
    }
}

// MARK: - 端末内の AI（Apple Foundation Models）

enum DeviceAI {
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return "この端末は Apple Intelligence に対応していません。設定で Claude に切り替えられます"
        case .unavailable(.appleIntelligenceNotEnabled):
            return "iPhone の設定で Apple Intelligence をオンにしてください"
        case .unavailable(.modelNotReady):
            return "端末内の AI を準備しています。しばらくしてからもう一度試してください"
        case .unavailable:
            return "端末内の AI を使えません"
        }
        #else
        return "この iOS では端末内の AI を使えません"
        #endif
    }

    static func extract(prompt: String) async throws -> [AITask] {
        #if canImport(FoundationModels)
        if let why = unavailableReason { throw AIError.unavailable(why) }
        let session = LanguageModelSession(instructions: Prompts.system)
        let r = try await session.respond(to: prompt, generating: GenTaskList.self)
        return r.content.tasks.map {
            AITask(title: $0.title, subject: $0.subject, due: AI.parseDay($0.due), how: $0.how,
                   estMinutes: max(5, $0.estMinutes), steps: $0.steps)
        }
        #else
        throw AIError.unavailable(unavailableReason ?? "")
        #endif
    }

    static func steps(prompt: String) async throws -> [String] {
        #if canImport(FoundationModels)
        if let why = unavailableReason { throw AIError.unavailable(why) }
        let session = LanguageModelSession(instructions: Prompts.system)
        let r = try await session.respond(to: prompt, generating: GenSteps.self)
        return r.content.steps
        #else
        throw AIError.unavailable(unavailableReason ?? "")
        #endif
    }
}

#if canImport(FoundationModels)
@Generable
struct GenTask {
    @Guide(description: "短い題名")
    var title: String
    @Guide(description: "登録されている科目名のどれか。当てはまらなければ空")
    var subject: String
    @Guide(description: "提出期限 yyyy-MM-dd。分からなければ空")
    var due: String
    @Guide(description: "提出方法。分からなければ空")
    var how: String
    @Guide(description: "かかりそうな時間（分）")
    var estMinutes: Int
    @Guide(description: "取りかかる手順", .maximumCount(5))
    var steps: [String]
}

@Generable
struct GenTaskList {
    @Guide(description: "見つかった課題", .maximumCount(6))
    var tasks: [GenTask]
}

@Generable
struct GenSteps {
    @Guide(description: "小さな手順", .maximumCount(6))
    var steps: [String]
}
#endif

// MARK: - Claude（利用者が自分で入れた API キーで呼ぶ。キーはアプリに入っていない）

enum ClaudeAI {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let model = "claude-opus-5-5"

    static let taskSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "tasks": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "title": ["type": "string"],
                        "subject": ["type": "string"],
                        "due": ["type": "string", "description": "yyyy-MM-dd or empty"],
                        "how": ["type": "string"],
                        "estMinutes": ["type": "integer"],
                        "steps": ["type": "array", "items": ["type": "string"]]
                    ],
                    "required": ["title", "subject", "due", "how", "estMinutes", "steps"],
                    "additionalProperties": false
                ]
            ]
        ],
        "required": ["tasks"],
        "additionalProperties": false
    ]

    static let stepsSchema: [String: Any] = [
        "type": "object",
        "properties": ["steps": ["type": "array", "items": ["type": "string"]]],
        "required": ["steps"],
        "additionalProperties": false
    ]

    static func extract(prompt: String, image: UIImage?) async throws -> [AITask] {
        var content: [[String: Any]] = []
        if let image, let data = OCR.jpeg(image, maxSide: 1568) {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": data.base64EncodedString()]
            ])
        }
        content.append(["type": "text", "text": prompt])
        let json = try await send(content: content, schema: taskSchema)
        guard let arr = json["tasks"] as? [[String: Any]] else { throw AIError.badResponse }
        return arr.map { t in
            AITask(title: t["title"] as? String ?? "",
                   subject: t["subject"] as? String ?? "",
                   due: AI.parseDay(t["due"] as? String ?? ""),
                   how: t["how"] as? String ?? "",
                   estMinutes: max(5, t["estMinutes"] as? Int ?? 30),
                   steps: t["steps"] as? [String] ?? [])
        }
        .filter { !$0.title.isEmpty }
    }

    static func steps(prompt: String) async throws -> [String] {
        let json = try await send(content: [["type": "text", "text": prompt]], schema: stepsSchema)
        return json["steps"] as? [String] ?? []
    }

    /// Messages API に 1 回送り、構造化出力（JSON）を辞書で返す
    private static func send(content: [[String: Any]], schema: [String: Any]) async throws -> [String: Any] {
        guard let key = Keychain.apiKey else { throw AIError.noKey }
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 8000,
            "system": Prompts.system,
            // 安全上の理由で断られたときは、サーバー側で別のモデルに引き継ぐ
            "fallbacks": "default",
            "output_config": [
                // 読み取りと手順分けは単純な作業なので、考える量を少なくして速く安くする
                "effort": "low",
                "format": ["type": "json_schema", "schema": schema]
            ],
            "messages": [["role": "user", "content": content]]
        ]
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard code == 200 else {
            let msg = (obj["error"] as? [String: Any])?["message"] as? String ?? ""
            throw AIError.http(code, msg)
        }
        if obj["stop_reason"] as? String == "refusal" { throw AIError.refused }
        // 考えた過程（thinking）などは飛ばし、text のブロックだけを読む
        let blocks = obj["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard let d = text.data(using: .utf8),
              let out = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw AIError.badResponse
        }
        return out
    }
}

// MARK: - API キーの保存先（キーチェーン）

enum Keychain {
    private static let service = "com.ffuime.schoo.anthropic"
    private static let account = "api-key"

    static var apiKey: String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let d = out as? Data, let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    static func save(_ key: String) {
        delete()
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(key.utf8)
        ]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(q as CFDictionary)
    }
}
