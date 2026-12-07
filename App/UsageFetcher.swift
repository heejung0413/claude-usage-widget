import Foundation

/// Asks Anthropic for the account's current usage, using the login Claude Code keeps in the keychain,
/// and writes the result to the feed file that the menu bar item and the desktop widget read.
enum UsageFetcher {
    enum Failure: Error {
        case noLogin
        case tokenExpired
        case http(Int)
        case badResponse
        case network(String)

        var message: String {
            switch self {
            case .noLogin: return "Claude Code 로그인 정보를 찾지 못했습니다"
            case .tokenExpired: return "로그인이 만료됐습니다. Claude Code를 한 번 쓰면 다시 갱신됩니다"
            case .http(let code): return code == 429 ? "조회가 잠시 제한됐습니다 (429)" : "조회 실패 (HTTP \(code))"
            case .badResponse: return "응답을 읽지 못했습니다"
            case .network(let text): return "네트워크 오류: \(text)"
            }
        }
    }

    static func refresh() async -> Failure? {
        do {
            let token = try accessToken()
            var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
            request.timeoutInterval = 20
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
            request.setValue("claude-usage-menubar", forHTTPHeaderField: "User-Agent")
            let (data, response): (Data, URLResponse)
            do {
                (data, response) = try await URLSession.shared.data(for: request)
            } catch {
                throw Failure.network(error.localizedDescription)
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 { throw Failure.tokenExpired }
            guard status == 200 else { throw Failure.http(status) }
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw Failure.badResponse
            }
            try write(feed(from: root))
            return nil
        } catch let failure as Failure {
            return failure
        } catch {
            return .badResponse
        }
    }

    /// Reads the token through the system `security` tool, the same way Claude Code stores it.
    /// The token stays in memory for one request and is never written anywhere.
    private static func accessToken() throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { throw Failure.noLogin }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty
        else { throw Failure.noLogin }
        if let expires = (oauth["expiresAt"] as? NSNumber)?.doubleValue,
           expires / 1000 < Date().timeIntervalSince1970 {
            throw Failure.tokenExpired
        }
        return token
    }

    private static func feed(from root: [String: Any]) throws -> [String: Any] {
        var limits: [String: Any] = [:]
        var scoped: [[String: Any]] = []
        for item in root["limits"] as? [[String: Any]] ?? [] {
            guard let percent = (item["percent_precise"] as? NSNumber ?? item["percent"] as? NSNumber)?.doubleValue
            else { continue }
            var entry: [String: Any] = ["used_percentage": percent]
            if let reset = epoch(item["resets_at"]) { entry["resets_at"] = reset }
            switch item["kind"] as? String {
            case "session": limits["five_hour"] = entry
            case "weekly_all": limits["seven_day"] = entry
            default:
                let scope = item["scope"] as? [String: Any]
                let name = ((scope?["model"] as? [String: Any])?["display_name"] as? String)
                    ?? (scope?["surface"] as? String)
                    ?? (item["kind"] as? String ?? "기타")
                entry["name"] = name
                scoped.append(entry)
            }
        }
        // Older response shape, in case `limits` is missing.
        for key in ["five_hour", "seven_day"] where limits[key] == nil {
            if let window = root[key] as? [String: Any],
               let percent = (window["utilization"] as? NSNumber)?.doubleValue {
                var entry: [String: Any] = ["used_percentage": percent]
                if let reset = epoch(window["resets_at"]) { entry["resets_at"] = reset }
                limits[key] = entry
            }
        }
        guard !limits.isEmpty else { throw Failure.badResponse }
        return [
            "updated_at": Int(Date().timeIntervalSince1970),
            "rate_limits": limits,
            "scoped": scoped,
        ]
    }

    private static func epoch(_ raw: Any?) -> Int? {
        guard var text = raw as? String else { return (raw as? NSNumber)?.intValue }
        // "2026-12-07T06:20:00.085155+00:00" -> drop the fractional seconds before parsing.
        if let dot = text.firstIndex(of: "."),
           let zone = text[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            text.removeSubrange(dot..<zone)
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text).map { Int($0.timeIntervalSince1970) }
    }

    private static func write(_ feed: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: feed, options: [.sortedKeys])
        try data.write(to: UsageStore.feedURL, options: .atomic)
    }
}
