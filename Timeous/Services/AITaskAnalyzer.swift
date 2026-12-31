import Foundation

public struct AIConfiguration: Sendable, Equatable {
    public var baseURL: String
    public var apiKey: String?
    public var model: String
    public var customContext: String

    public init(
        baseURL: String,
        apiKey: String?,
        model: String,
        customContext: String = ""
    ) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.customContext = customContext
    }

    public var isConfigured: Bool {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty, !trimmedModel.isEmpty else { return false }
        // Local, LAN, or Tailscale endpoints do not strictly require an API key (though one is sent if provided).
        if let url = URL(string: trimmedURL), let host = url.host?.lowercased(),
           host == "localhost" || host == "127.0.0.1" || host.hasSuffix(".local") ||
           host.hasPrefix("192.168.") || host.hasPrefix("10.") || host.hasPrefix("100.") {
            return true
        }
        return !(apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    public func chatCompletionsURL() -> URL? {
        var cleaned = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("/") { cleaned.removeLast() }
        if cleaned.hasSuffix("/chat/completions") {
            return URL(string: cleaned)
        }
        return URL(string: "\(cleaned)/chat/completions")
    }
}

public struct AITaskAssessment: Sendable, Equatable {
    public let reminderExternalID: String
    public let estimatedMinutes: Int
    public let isSplittable: Bool
    public let minChunkMinutes: Int
    public let preferredChunkMinutes: Int
    public let priorityScore: Int
    public let energy: EnergyLevel
    public let preferredTime: TimeOfDayPreference
    public let tags: [String]
    public let rationale: String
    public let fromAI: Bool

    public init(
        reminderExternalID: String,
        estimatedMinutes: Int,
        isSplittable: Bool,
        minChunkMinutes: Int,
        preferredChunkMinutes: Int,
        priorityScore: Int,
        energy: EnergyLevel,
        preferredTime: TimeOfDayPreference,
        tags: [String],
        rationale: String,
        fromAI: Bool
    ) {
        self.reminderExternalID = reminderExternalID
        let clampedDur = max(15, min(480, ((estimatedMinutes + 2) / 5) * 5))
        self.estimatedMinutes = clampedDur
        self.isSplittable = isSplittable
        let clampedMin = max(15, min(clampedDur, min(120, ((minChunkMinutes + 2) / 5) * 5)))
        self.minChunkMinutes = clampedMin
        self.preferredChunkMinutes = max(clampedMin, min(clampedDur, min(180, ((preferredChunkMinutes + 2) / 5) * 5)))
        self.priorityScore = max(1, min(100, priorityScore))
        self.energy = energy
        self.preferredTime = preferredTime
        self.tags = Array(Set(tags.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        self.rationale = rationale
        self.fromAI = fromAI
    }
}

public enum AIAnalyzerError: LocalizedError, Sendable {
    case invalidBaseURL
    case notConfigured
    case httpError(Int, String)
    case malformedResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "Invalid API base URL. Expected something like https://api.openai.com/v1 or http://localhost:11434/v1."
        case .notConfigured:
            return "AI provider is not configured. Add a model and API key (or local endpoint) in Settings."
        case .httpError(let code, let snippet):
            return "AI API returned HTTP \(code): \(snippet)"
        case .malformedResponse(let detail):
            return "Could not parse AI JSON response: \(detail)"
        }
    }
}

/// Deterministic offline estimator so Timeous delivers full value even without an external AI key.
public enum HeuristicTaskEstimator {
    public static func estimate(for reminder: ReminderSnapshot, now: Date = Date()) -> AITaskAssessment {
        let combined = "\(reminder.title) \(reminder.notes ?? "") \(reminder.listTitle)".lowercased()

        // 1. Parse explicit inline duration hints (e.g., "30m", "2h", "1.5 hours", "45 min")
        var minutes = parseExplicitMinutes(from: combined)
        var energy: EnergyLevel = .medium
        var preferredTime: TimeOfDayPreference = .anytime
        var tags: [String] = []

        // 2. Keyword inference when no explicit duration or to set energy/tags
        let quickKeywords = ["call ", "email", "reply", "text ", "ping", "book ", "pay ", "send ", "confirm", "schedule "]
        let deepKeywords = ["write", "draft", "paper", "grant", "report", "design", "architect", "code", "implement", "debug", "analyze", "research", "study", "prepare talk", "slides", "review manuscript"]
        let errandKeywords = ["buy", "grocer", "pharmacy", "pickup", "pick up", "post office", "bank", "laundry", "clean", "dentist", "doctor"]
        let sportsKeywords = ["run", "gym", "workout", "swim", "bike", "yoga", "exercise", "tennis", "climb"]

        if sportsKeywords.contains(where: { combined.contains($0) }) {
            energy = .errand
            preferredTime = .evening
            tags.append("sports")
            minutes = minutes ?? 60
        } else if quickKeywords.contains(where: { combined.contains($0) }) {
            energy = .shallow
            preferredTime = .afternoon
            tags.append("admin")
            minutes = minutes ?? 25
        } else if errandKeywords.contains(where: { combined.contains($0) }) {
            energy = .errand
            preferredTime = .afternoon
            tags.append("errand")
            minutes = minutes ?? 30
        } else if deepKeywords.contains(where: { combined.contains($0) }) {
            energy = .deepFocus
            preferredTime = .morning
            tags.append("deep-work")
            minutes = minutes ?? 90
        } else {
            minutes = minutes ?? 45
        }

        let listLower = reminder.listTitle.lowercased()
        if !listLower.isEmpty {
            tags.append(listLower.replacingOccurrences(of: " ", with: "-"))
        }

        // 3. Priority from Apple priority + deadline urgency
        var priority: Int
        switch reminder.applePriority {
        case 1...4: priority = 85
        case 5: priority = 65
        case 6...9: priority = 35
        default: priority = 50
        }

        if combined.contains("urgent") || combined.contains("asap") || combined.contains("deadline") {
            priority = max(priority, 88)
        }

        if let due = reminder.dueDate {
            let hoursUntilDue = due.timeIntervalSince(now) / 3600
            if hoursUntilDue <= 0 {
                priority = min(100, priority + 25)
            } else if hoursUntilDue <= 24 {
                priority = min(100, priority + 18)
            } else if hoursUntilDue <= 72 {
                priority = min(95, priority + 10)
            }
        }

        let dur = minutes ?? 45
        let splittable = dur >= 60 && energy != .errand
        let prefChunk = splittable ? min(60, max(30, dur / 2)) : dur
        let minChunk = splittable ? 25 : dur

        return AITaskAssessment(
            reminderExternalID: reminder.externalID,
            estimatedMinutes: dur,
            isSplittable: splittable,
            minChunkMinutes: minChunk,
            preferredChunkMinutes: prefChunk,
            priorityScore: priority,
            energy: energy,
            preferredTime: preferredTime,
            tags: tags,
            rationale: "Estimated locally from title, list, priority, and due date.",
            fromAI: false
        )
    }

    public static func parseExplicitMinutes(from text: String) -> Int? {
        // Matches e.g. "1.5h", "2 hours", "2hr", "45m", "30 min", "90 mins"
        let hourPattern = #"(\d+(?:\.\d+)?)\s*(?:h|hr|hrs|hour|hours)\b"#
        if let regex = try? NSRegularExpression(pattern: hourPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text),
           let val = Double(text[range]), val > 0, val <= 8 {
            return Int(round(val * 60))
        }

        let minPattern = #"(\d+)\s*(?:m|min|mins|minute|minutes)\b"#
        if let regex = try? NSRegularExpression(pattern: minPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text),
           let val = Int(text[range]), val >= 5, val <= 480 {
            return val
        }

        return nil
    }
}

public actor AITaskAnalyzer {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Tests connectivity against the configured OpenAI-compatible endpoint.
    public func testConnection(config: AIConfiguration) async throws -> String {
        guard config.isConfigured else { throw AIAnalyzerError.notConfigured }
        guard let url = config.chatCompletionsURL() else { throw AIAnalyzerError.invalidBaseURL }

        let payload = ChatCompletionRequest(
            model: config.model,
            temperature: 0.0,
            max_tokens: 16,
            response_format: nil,
            messages: [
                .init(role: "user", content: "Reply with exactly: OK")
            ]
        )

        let rawContent = try await executeChatRequest(url: url, apiKey: config.apiKey, payload: payload)
        return rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Analyzes a batch of reminders via the OpenAI-compatible API, falling back cleanly if unconfigured or offline.
    public func analyze(
        reminders: [ReminderSnapshot],
        config: AIConfiguration,
        now: Date = Date()
    ) async throws -> [AITaskAssessment] {
        guard !reminders.isEmpty else { return [] }
        guard config.isConfigured else {
            return reminders.map { HeuristicTaskEstimator.estimate(for: $0, now: now) }
        }
        guard let url = config.chatCompletionsURL() else { throw AIAnalyzerError.invalidBaseURL }

        // Process in batches of up to 15 reminders to keep latency and token windows crisp.
        var results: [AITaskAssessment] = []
        let batchSize = 15
        var index = 0
        while index < reminders.count {
            let end = min(index + batchSize, reminders.count)
            let batch = Array(reminders[index..<end])
            let batchAssessments = try await analyzeBatch(batch, url: url, config: config, now: now)
            results.append(contentsOf: batchAssessments)
            index = end
        }
        return results
    }

    private func analyzeBatch(
        _ reminders: [ReminderSnapshot],
        url: URL,
        config: AIConfiguration,
        now: Date
    ) async throws -> [AITaskAssessment] {
        let iso = ISO8601DateFormatter()
        let itemsPayload = reminders.map { rem -> [String: Any] in
            var dict: [String: Any] = [
                "id": rem.externalID,
                "title": rem.title,
                "list": rem.listTitle,
                "apple_priority": rem.applePriority
            ]
            if let notes = rem.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                dict["notes"] = String(notes.prefix(400))
            }
            if let due = rem.dueDate {
                dict["due_date"] = iso.string(from: due)
            }
            return dict
        }

        let inputJSONData = try JSONSerialization.data(withJSONObject: itemsPayload, options: [.sortedKeys])
        let inputJSONString = String(data: inputJSONData, encoding: .utf8) ?? "[]"

        var systemPrompt = """
        You are Timeous, an expert behavioral-science task scheduler.
        Analyze each Apple Reminder and estimate realistic scheduling metadata.
        Current timestamp: \(iso.string(from: now))

        Return ONLY valid JSON matching this exact structure:
        {
          "tasks": [
            {
              "id": "<exact input id>",
              "estimated_minutes": 60,
              "is_splittable": true,
              "min_chunk_minutes": 30,
              "preferred_chunk_minutes": 45,
              "priority_score": 72,
              "energy": "deep_focus" | "medium" | "shallow" | "errand",
              "preferred_time": "morning" | "midday" | "afternoon" | "evening" | "anytime",
              "tags": ["research", "writing"],
              "rationale": "Short 1-sentence reason"
            }
          ]
        }

        Guidelines:
        - estimated_minutes: integer 15..480 (multiples of 5).
        - is_splittable: true for tasks >= 60m that can be done in multiple sessions; false for short or atomic tasks (calls, appointments, quick errands).
        - priority_score: integer 1..100 weighing urgency, deadline proximity, apple_priority (1-4=high, 5=med, 6-9=low, 0=none), and impact.
        - tags: 1 to 3 concise lowercase tags (use "sports" or "lunch" if applicable).
        """

        let trimmedContext = config.customContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContext.isEmpty {
            systemPrompt += "\n\nUser context:\n\(trimmedContext)"
        }

        let payload = ChatCompletionRequest(
            model: config.model,
            temperature: 0.2,
            max_tokens: nil,
            response_format: .init(type: "json_object"),
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: "Analyze these reminders:\n\(inputJSONString)")
            ]
        )

        let rawContent = try await executeChatRequest(url: url, apiKey: config.apiKey, payload: payload)
        return try Self.parseAssessments(from: rawContent, reminders: reminders, now: now)
    }

    private func executeChatRequest(
        url: URL,
        apiKey: String?,
        payload: ChatCompletionRequest
    ) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError where urlError.code == .secureConnectionFailed || urlError.code == .serverCertificateUntrusted {
            throw AIAnalyzerError.malformedResponse("TLS/HTTPS handshake failed (\(urlError.localizedDescription)). If your local or Tailscale server serves plain HTTP, use http:// instead of https://.")
        }
        guard let http = response as? HTTPURLResponse else {
            throw AIAnalyzerError.malformedResponse("No HTTP response")
        }
        guard (200...299).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw AIAnalyzerError.httpError(http.statusCode, String(bodyText.prefix(280)))
        }

        let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content, !content.isEmpty else {
            throw AIAnalyzerError.malformedResponse("Empty assistant content")
        }
        return content
    }

    /// Parses an OpenAI-compatible JSON payload (even if wrapped in markdown code fences).
    public static func parseAssessments(
        from rawContent: String,
        reminders: [ReminderSnapshot],
        now: Date = Date()
    ) throws -> [AITaskAssessment] {
        let cleaned = extractJSONObject(from: rawContent)
        guard let data = cleaned.data(using: .utf8) else {
            throw AIAnalyzerError.malformedResponse("Invalid UTF-8 content")
        }

        let wrapper: AITaskBatchResponse
        do {
            wrapper = try JSONDecoder().decode(AITaskBatchResponse.self, from: data)
        } catch {
            throw AIAnalyzerError.malformedResponse(error.localizedDescription)
        }

        let byID = Dictionary(wrapper.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return reminders.map { reminder in
            if let dto = byID[reminder.externalID] {
                return AITaskAssessment(
                    reminderExternalID: reminder.externalID,
                    estimatedMinutes: dto.estimated_minutes,
                    isSplittable: dto.is_splittable,
                    minChunkMinutes: dto.min_chunk_minutes ?? 25,
                    preferredChunkMinutes: dto.preferred_chunk_minutes ?? min(60, dto.estimated_minutes),
                    priorityScore: dto.priority_score,
                    energy: EnergyLevel(rawValue: dto.energy) ?? .medium,
                    preferredTime: TimeOfDayPreference(rawValue: dto.preferred_time ?? "anytime") ?? .anytime,
                    tags: dto.tags ?? [],
                    rationale: dto.rationale ?? "Assessed by AI",
                    fromAI: true
                )
            } else {
                return HeuristicTaskEstimator.estimate(for: reminder, now: now)
            }
        }
    }

    /// Strips optional ```json ... ``` markdown fences and extracts the outermost JSON object.
    public static func extractJSONObject(from raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            if let closing = text.range(of: "```", options: .backwards) {
                text = String(text[..<closing.lowerBound])
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let firstBrace = text.firstIndex(of: "{"),
           let lastBrace = text.lastIndex(of: "}") {
            return String(text[firstBrace...lastBrace])
        }
        return text
    }
}

// MARK: - OpenAI Chat Completions Wire DTOs

private struct ChatCompletionRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct ResponseFormat: Encodable {
        let type: String
    }

    let model: String
    let temperature: Double
    let max_tokens: Int?
    let response_format: ResponseFormat?
    let messages: [Message]
}

private struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message
    }
    let choices: [Choice]
}

private struct AITaskBatchResponse: Decodable {
    struct Item: Decodable {
        let id: String
        let estimated_minutes: Int
        let is_splittable: Bool
        let min_chunk_minutes: Int?
        let preferred_chunk_minutes: Int?
        let priority_score: Int
        let energy: String
        let preferred_time: String?
        let tags: [String]?
        let rationale: String?
    }
    let tasks: [Item]
}
