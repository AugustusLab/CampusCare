import Foundation
import SwiftUI
import Combine

class DeepSeekService: ObservableObject {
    static let shared = DeepSeekService()
    
    @Published private(set) var isLoading = false
    @Published private(set) var apiKey = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"] ?? ""
    private let session: URLSession
    init(session: URLSession = .shared) { self.session = session }

    private var history: [[String: String]] = []
    private var pending: Task<Void, Never>?

    func configure(_ key: String) {
        apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func sendMessage(_ text: String, completion: @escaping (String) -> Void) {
        guard !isLoading, !apiKey.isEmpty else { return }
        isLoading = true
        var request = URLRequest(url: URL(string: "https://api.deepseek.com/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let user = ["role": "user", "content": text]
        let system = ["role": "system", "content": "Help a student with everyday wellness and study questions. Use only information shared in chat. Do not diagnose or prescribe. Encourage a trusted adult or clinician for concerning symptoms."]
        let messages = [system] + Array(history.suffix(6)) + [user]
        pending = Task {
            defer { if !Task.isCancelled { isLoading = false } }
            do {
                request.httpBody = try JSONSerialization.data(withJSONObject: [
                    "model": "deepseek-flash", "messages": messages,
                    "thinking": ["type": "disabled"], "max_tokens": 600
                ])
                let (data, response) = try await session.data(for: request)
                try Task.checkCancellation()
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                switch status {
                case 200..<300: break
                case 401, 403: completion("Access denied. Check your DeepSeek API key."); return
                case 402: completion("DeepSeek reports insufficient API balance."); return
                case 429: completion("Too many requests. Please try again later."); return
                default: completion("DeepSeek returned HTTP \(status). Please try again."); return
                }
                let result = try JSONDecoder().decode(DeepSeekResponse.self, from: data)
                guard let reply = result.choices.first?.message.content, !reply.isEmpty else {
                    completion("DeepSeek returned an empty reply."); return
                }
                history += [user, ["role": "assistant", "content": reply]]
                completion(reply)
            } catch {
                if !Task.isCancelled { completion("Could not read a DeepSeek reply. Please try again.") }
            }
        }
    }

    func clearHistory() {
        pending?.cancel()
        pending = nil
        isLoading = false
        history.removeAll()
    }
}

// MARK: - DeepSeek API 响应模型
struct DeepSeekResponse: Codable {
    let choices: [DeepSeekChoice]
}

struct DeepSeekChoice: Codable {
    let message: DeepSeekMessage
}

struct DeepSeekMessage: Codable {
    let content: String
}
