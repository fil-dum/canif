import Foundation
import JavaScriptCore

/// Les « hooks » de canif dans les réglages de Claude Code (`~/.claude/settings.json`): à chaque
/// étape, Claude Code lance `claude-signal`, qui prévient canif.
public struct ClaudeHooks {
    /// Le programme lancé, à une adresse qui ne dépend pas de l'endroit où se trouve canif.
    public static var program: URL { URL.applicationSupportDirectory.appending(path: "canif/claude-signal") }
    public static var socket: URL { URL.applicationSupportDirectory.appending(path: "canif/claude.sock") }
    public static var settings: URL { FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json") }

    /// Sans canif, la commande ne fait rien. `exec`: le parent du programme est alors Claude Code.
    static let command = #"[ ! -x "$HOME/Library/Application Support/canif/claude-signal" ] || exec "$HOME/Library/Application Support/canif/claude-signal""#
    static let marker = "canif/claude-signal"

    /// Les étapes écoutées, et les outils qui les concernent.
    static let events: [(name: String, matcher: String?)] = [
        ("UserPromptSubmit", nil),
        ("PreToolUse", ClaudeEvent.askingTools.joined(separator: "|")),
        ("PermissionRequest", nil),
        ("PostToolUse", nil),
        ("PostToolUseFailure", nil),
        ("Stop", nil),
        ("StopFailure", nil),
        ("Interrupt", nil),
        ("SessionEnd", nil),
    ]

    public enum Failure: Error { case unreadable }

    private let file: URL

    public init(file: URL = Self.settings) { self.file = file }

    public var isConnected: Bool {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        return text.contains(Self.marker)
    }

    public func connect() throws { try edit(adding: true) }
    public func disconnect() throws { try edit(adding: false) }

    private func edit(adding: Bool) throws {
        // Le fichier peut être un lien vers un dossier partagé: on écrit dans l'original.
        let target = file.resolvingSymlinksInPath()
        let exists = FileManager.default.fileExists(atPath: target.path)
        if !exists, !adding { return }
        let old = exists ? try String(contentsOf: target, encoding: .utf8) : "{}"
        let new = try Self.edited(old, adding: adding)
        if !exists { try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true) }
        try new.write(to: target, atomically: true, encoding: .utf8)
    }

    /// JavaScript garde l'ordre des clés et écrit le fichier comme Claude Code l'écrit lui-même.
    static func edited(_ json: String, adding: Bool) throws -> String {
        let script = """
        (function (text, marker, command, events, adding) {
          const root = text.trim() ? JSON.parse(text) : {};
          if (typeof root !== "object" || root === null || Array.isArray(root)) throw new Error("forme");
          const hooks = root.hooks ?? {};
          for (const name of Object.keys(hooks)) {
            if (!JSON.stringify(hooks[name]).includes(marker)) continue;
            hooks[name] = hooks[name]
              .map(group => ({ ...group, hooks: group.hooks.filter(hook => !(hook.command ?? "").includes(marker)) }))
              .filter(group => group.hooks.length);
            if (!hooks[name].length) delete hooks[name];
          }
          if (adding) for (const [name, matcher] of events) {
            const group = { hooks: [{ type: "command", command, timeout: 5 }] };
            (hooks[name] ??= []).push(matcher ? { matcher, ...group } : group);
          }
          if (Object.keys(hooks).length) root.hooks = hooks; else delete root.hooks;
          return JSON.stringify(root, null, 2) + (text.endsWith("\\n") ? "\\n" : "");
        })
        """
        let context = JSContext()
        let arguments: [Any] = [json, marker, command, events.map { [$0.name, $0.matcher ?? ""] }, adding]
        guard let result = context?.evaluateScript(script)?.call(withArguments: arguments),
              context?.exception == nil, result.isString, let text = result.toString()
        else { throw Failure.unreadable }
        return text
    }
}
