import Foundation

/// Direct device-to-provider BYOK Cloud AI parser supporting OpenAI-compatible and Google Gemini native endpoints.
public enum CloudBYOKParser {
    public enum CloudError: Error, LocalizedError, Equatable {
        case unavailableInRegion
        case missingAPIKey
        case consentRequired
        case invalidURL
        case httpError(Int, String)
        case invalidResponsePayload

        public var errorDescription: String? {
            switch self {
            case .unavailableInRegion:
                return String(localized: "Cloud AI is not available in this region.", bundle: .module)
            case .missingAPIKey:
                return String(localized: "Cloud AI API key is not configured.", bundle: .module)
            case .consentRequired:
                return String(localized: "Please consent to third-party cloud AI data sharing in Settings first.", bundle: .module)
            case .invalidURL:
                return String(localized: "Invalid API Base URL.", bundle: .module)
            case .httpError(let code, let body):
                let preview = String(body.prefix(160))
                return String(localized: "Cloud AI request failed (HTTP \(code)): \(preview)", bundle: .module)
            case .invalidResponsePayload:
                return String(localized: "Could not parse structured JSON from Cloud AI response.", bundle: .module)
            }
        }
    }

    private struct CloudJSONPayload: Decodable {
        let title: String?
        let subtitle: String?
        let providerName: String?
        let category: String?
        let timeMode: String?
        let startDate: String?
        let startTime: String?
        let endDate: String?
        let endTime: String?
        let confirmationCode: String?
        let accessPin: String?
        let seatOrRoomInfo: String?
        let locationName: String?
        let address: String?
        let notes: String?
    }

    private static let systemPrompt = """
    You extract structured travel voucher metadata from tickets, onsen reservations, train/bus passes, or hotel confirmations.
    Return ONLY a strict JSON object with these keys (use empty string "" if absent):
    {
      "title": "Concise name (prefer Chinese or original proper noun)",
      "subtitle": "Short info like party size, room type, train number",
      "providerName": "Issuer/platform like Klook, JR West, Booking.com",
      "category": "ticket | onsen | transport | hotel | dining | other",
      "timeMode": "exact | singleDay | multiDaySpan | flexiblePass",
      "startDate": "YYYY-MM-DD (printed local wall-clock date, never shift timezone)",
      "startTime": "HH:mm (24h printed local time)",
      "endDate": "YYYY-MM-DD (check-out or expiry date if any)",
      "endTime": "HH:mm (arrival or check-out time if any)",
      "confirmationCode": "Booking/order/confirmation number",
      "accessPin": "Door PIN / self check-in passcode if any",
      "seatOrRoomInfo": "Seat, coach, gate, or room info",
      "locationName": "Venue, station, or hotel name",
      "address": "Full address for navigation",
      "notes": "Short practical check-in/redemption note (<= 120 chars)"
    }
    """

    public static func parse(
        bundle: ExtractedInputBundle,
        config: AIConfiguration,
        isChinaMainland: Bool = StorefrontCompliance.isChinaMainland,
        apiKeyOverride: String? = nil
    ) async throws -> ParsedVoucherDraft {
        // Hard defense-in-depth gate: never allow outbound third-party Cloud AI requests in China Mainland.
        guard !isChinaMainland else { throw CloudError.unavailableInRegion }
        guard config.hasConsentedToCloudAIDataSharing else { throw CloudError.consentRequired }
        let apiKey = (apiKeyOverride ?? config.activeAPIKey).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { throw CloudError.missingAPIKey }

        let jsonString: String
        let source: ParseEngineSource

        switch config.cloudProvider {
        case .openAICompatible:
            jsonString = try await callOpenAICompatible(bundle: bundle, config: config, apiKey: apiKey)
            source = .cloudOpenAI
        case .geminiNative:
            jsonString = try await callGeminiNative(bundle: bundle, config: config, apiKey: apiKey)
            source = .cloudGemini
        }

        let cleaned = stripMarkdownCodeFence(jsonString)
        guard let jsonData = cleaned.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(CloudJSONPayload.self, from: jsonData) else {
            throw CloudError.invalidResponsePayload
        }

        let validStartDate = WallClockDate.parse(decoded.startDate)?.isoString
        let validEndDate = WallClockDate.parse(decoded.endDate)?.isoString
        let validStartTime = WallClockTime.parse(decoded.startTime)?.formatted
        let validEndTime = WallClockTime.parse(decoded.endTime)?.formatted

        let category = VoucherCategory(rawValue: (decoded.category ?? "").lowercased()) ?? .other
        var mode = VoucherTimeMode(rawValue: decoded.timeMode ?? "") ?? .exact
        if mode == .exact && validStartTime == nil && validStartDate != nil {
            mode = category == .hotel ? .multiDaySpan : .singleDay
        }
        if validStartDate == nil && mode != .flexiblePass {
            mode = .flexiblePass
        }

        return ParsedVoucherDraft(
            category: category,
            title: (decoded.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "New Travel Voucher", bundle: .module),
            subtitle: decoded.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            providerName: decoded.providerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            timeMode: mode,
            startDateString: validStartDate,
            startTimeString: validStartTime,
            endDateString: validEndDate,
            endTimeString: validEndTime,
            confirmationCode: decoded.confirmationCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            accessPin: decoded.accessPin?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            seatOrRoomInfo: decoded.seatOrRoomInfo?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            locationName: decoded.locationName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            address: decoded.address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            sourceURL: bundle.sourceURLString,
            notes: decoded.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            barcodes: bundle.barcodes,
            attachments: bundle.attachments,
            parseSource: source
        )
    }

    // MARK: - OpenAI Compatible

    private static func callOpenAICompatible(
        bundle: ExtractedInputBundle,
        config: AIConfiguration,
        apiKey: String
    ) async throws -> String {
        let base = config.openAIBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(base)/chat/completions") else {
            throw CloudError.invalidURL
        }

        var userContent: [[String: Any]] = []
        let textPrompt = buildUserTextPrompt(bundle: bundle)
        userContent.append(["type": "text", "text": textPrompt])

        if !config.sendOCRTextOnlyToCloud {
            for jpeg in bundle.aiPreviewJPEGs.prefix(2) {
                let b64 = jpeg.base64EncodedString()
                userContent.append([
                    "type": "image_url",
                    "image_url": ["url": "data:image/jpeg;base64,\(b64)"]
                ])
            }
        }

        let body: [String: Any] = [
            "model": config.openAIModel.isEmpty ? CloudAIProviderKind.openAICompatible.defaultModel : config.openAIModel,
            "temperature": 0.1,
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent]
            ]
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 35
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw CloudError.httpError(status, String(data: data, encoding: .utf8) ?? "")
        }

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw CloudError.invalidResponsePayload
        }
        return content
    }

    // MARK: - Google Gemini Native

    private static func callGeminiNative(
        bundle: ExtractedInputBundle,
        config: AIConfiguration,
        apiKey: String
    ) async throws -> String {
        let base = config.geminiBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let model = config.geminiModel.isEmpty ? CloudAIProviderKind.geminiNative.defaultModel : config.geminiModel
        guard let url = URL(string: "\(base)/models/\(model):generateContent") else {
            throw CloudError.invalidURL
        }

        var parts: [[String: Any]] = [
            ["text": systemPrompt + "\n\n" + buildUserTextPrompt(bundle: bundle)]
        ]

        if !config.sendOCRTextOnlyToCloud {
            for jpeg in bundle.aiPreviewJPEGs.prefix(2) {
                parts.append([
                    "inline_data": [
                        "mime_type": "image/jpeg",
                        "data": jpeg.base64EncodedString()
                    ]
                ])
            }
        }

        let body: [String: Any] = [
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": [
                "temperature": 0.1,
                "responseMimeType": "application/json"
            ]
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 35
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw CloudError.httpError(status, String(data: data, encoding: .utf8) ?? "")
        }

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = obj["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let resParts = content["parts"] as? [[String: Any]],
              let text = resParts.compactMap({ $0["text"] as? String }).first else {
            throw CloudError.invalidResponsePayload
        }
        return text
    }

    private static func buildUserTextPrompt(bundle: ExtractedInputBundle) -> String {
        var chunks: [String] = ["Extract travel voucher fields from this input."]
        if !bundle.originalFilename.isEmpty {
            chunks.append("Filename: \(bundle.originalFilename)")
        }
        if !bundle.sourceURLString.isEmpty {
            chunks.append("URL: \(bundle.sourceURLString)")
        }
        if !bundle.extractedText.isEmpty {
            chunks.append("Extracted OCR/PDF Text:\n\(bundle.extractedText.prefix(5000))")
        }
        return chunks.joined(separator: "\n\n")
    }

    private static func stripMarkdownCodeFence(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            if let firstNewline = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: firstNewline)...])
            }
            if s.hasSuffix("```") {
                s = String(s.dropLast(3))
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
