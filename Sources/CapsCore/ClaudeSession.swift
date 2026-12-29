import Foundation

/// Tells from the end of a Claude Code session file whether Claude is mid-task.
public enum ClaudeSession {
    private struct Entry: Decodable {
        struct Message: Decodable {
            let stop_reason: String?
            let content: Content?
        }
        let type: String
        let isMeta: Bool?
        let message: Message?
    }

    /// Only the opening text matters; it marks interruptions and local commands.
    private struct Content: Decodable {
        struct Block: Decodable { let text: String? }
        let text: String
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let text = try? value.decode(String.self) {
                self.text = text
            } else {
                text = (try? value.decode([Block].self))?.lazy.compactMap(\.text).first ?? ""
            }
        }
    }

    /// Nil if the data holds no message, so the caller should look further back.
    /// The first line may be cut off; lines that don't parse are skipped.
    public static func isWorking(tail: Data) -> Bool? {
        let decoder = JSONDecoder()
        for line in tail.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let entry = try? decoder.decode(Entry.self, from: line), entry.isMeta != true else { continue }
            let text = entry.message?.content?.text ?? ""
            switch entry.type {
            case "assistant":
                // No reason yet, or a tool to run, means there is more to come.
                return [nil, "tool_use", "pause_turn"].contains(entry.message?.stop_reason)
            case "user":
                return !["[Request interrupted by user", "<command-name>", "<local-command"].contains { text.hasPrefix($0) }
            default:
                continue
            }
        }
        return nil
    }
}
