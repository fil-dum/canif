import Foundation

/// Le contexte d'une session: ce que la conversation occupe, sur ce qu'elle peut occuper avant que
/// Claude la résume. Claude Code note les jetons de chaque réponse dans le fichier de la session;
/// canif n'y prend que ces nombres.
public enum ClaudeContext {
    /// Ce que l'app Claude affiche comme maximum (« 156.9K / 400K », relevé le 2026-12-21).
    static let window = 400_000
    /// Une session réglée pour aller plus loin.
    static let largeWindow = 1_000_000

    /// La part occupée, de 0 à 1.
    public static func fraction(_ tokens: Int) -> Double {
        min(1, Double(tokens) / Double(tokens > window ? largeWindow : window))
    }

    /// Les jetons de la dernière réponse. Le fichier peut peser des centaines de mégaoctets: on lit
    /// sa fin, et plus loin seulement si elle ne dit rien.
    public static func tokens(at url: URL) -> Int? {
        guard let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else { return nil }
        defer { try? file.close() }
        for length in [UInt64(1) << 17, 1 << 20, 1 << 23] {
            guard (try? file.seek(toOffset: size - min(size, length))) != nil, let data = try? file.readToEnd() else { return nil }
            if let tokens = tokens(in: data) { return tokens }
            if length >= size { break }
        }
        return nil
    }

    static func tokens(in data: Data) -> Int? {
        let usage = Data(#""usage""#.utf8), summary = Data(#""compactMetadata""#.utf8)
        for line in data.split(separator: 0x0A).reversed() where line.range(of: usage) != nil || line.range(of: summary) != nil {
            guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  entry["isSidechain"] as? Bool != true
            else { continue }
            // La conversation vient d'être résumée.
            if let tokens = (entry["compactMetadata"] as? [String: Any])?["postTokens"] as? Int { return tokens }
            guard entry["type"] as? String == "assistant", let message = entry["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any]
            else { continue }
            let tokens = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
            // Zéro: un message écrit par Claude Code lui-même, comme une erreur.
            if tokens > 0 { return tokens }
        }
        return nil
    }
}
