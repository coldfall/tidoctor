import Foundation

/// Accumulates OpenAI-compatible SSE deltas. Tool calls are returned only after
/// the stream has finished, so the consultation engine can validate the entire batch.
struct QwenStream {
    private struct PartialCall {
        var id = ""
        var name = ""
        var arguments = ""
    }

    private(set) var text = ""
    private var calls = [Int: PartialCall]()
    private var input = 0
    private var output = 0
    private var finishReason: String?
    private(set) var done = false

    /// Returns true when new user-visible text has arrived.
    mutating func consume(_ line: String) throws -> Bool {
        guard !done, line.hasPrefix("data:") else { return false }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
        if payload == "[DONE]" { done = true; return false }
        guard let event = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              event["error"] == nil,
              let choices = event["choices"] as? [[String: Any]] else { throw Qwen.Failure.invalid }
        if let usage = event["usage"] as? [String: Any] {
            input = usage["prompt_tokens"] as? Int ?? input
            output = usage["completion_tokens"] as? Int ?? output
        }
        guard let choice = choices.first else { return false }
        guard choices.count == 1, (choice["index"] as? Int ?? 0) == 0,
              let delta = choice["delta"] as? [String: Any] else { throw Qwen.Failure.invalid }
        if let reason = choice["finish_reason"] as? String { finishReason = reason }
        if let fragments = delta["tool_calls"] as? [[String: Any]] {
            for fragment in fragments {
                guard let index = fragment["index"] as? Int, (0..<Diagnostic.allCases.count).contains(index) else { throw Qwen.Failure.invalid }
                var call = calls[index] ?? PartialCall()
                if let kind = fragment["type"] as? String, kind != "function" { throw Qwen.Failure.invalid }
                if let id = fragment["id"] as? String { call.id += id }
                if let function = fragment["function"] as? [String: Any] {
                    if let name = function["name"] as? String { call.name += name }
                    if let arguments = function["arguments"] as? String { call.arguments += arguments }
                }
                calls[index] = call
            }
        }
        if let content = delta["content"] as? String, !content.isEmpty {
            text += content
            return calls.isEmpty
        }
        return false
    }

    func response() throws -> ModelResponse {
        let validFinish = calls.isEmpty ? (finishReason == "stop" || finishReason == "length") : finishReason == "tool_calls"
        guard done, validFinish else { throw Qwen.Failure.invalid }
        var completed = [ToolCall]()
        for index in calls.keys.sorted() {
            guard let call = calls[index], !call.id.isEmpty, !call.name.isEmpty, !call.arguments.isEmpty else { throw Qwen.Failure.invalid }
            completed.append(ToolCall(id: call.id, name: call.name, arguments: call.arguments))
        }
        return ModelResponse(text: text, calls: completed, input: input, output: output)
    }
}
