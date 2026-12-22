import Foundation

// Lancé par Claude Code à chaque étape d'une session (hooks, voir ClaudeHooks.swift). Lit l'étape
// sur l'entrée standard et prévient canif: quelle session, quelle étape, quel projet. Rien de la
// conversation n'est transmis ni gardé. Si canif ne tourne pas, rien ne se passe.

let input = FileHandle.standardInput.readDataToEndOfFile()
let environment = ProcessInfo.processInfo.environment
guard let step = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
      let session = step["session_id"] as? String, let name = step["hook_event_name"] as? String
else { exit(0) }

var message: [String: Any] = [
    "session": session, "name": name, "pid": getppid(), "isAgent": step["agent_id"] != nil,
    "project": environment["CLAUDE_PROJECT_DIR"] ?? step["cwd"] as? String ?? "",
]
message["tool"] = step["tool_name"]
// Le fichier de la session, où canif lit combien de jetons elle occupe.
message["transcript"] = step["transcript_path"]
message["app"] = environment["__CFBundleIdentifier"]
message["entry"] = environment["CLAUDE_CODE_ENTRYPOINT"]

let path = URL.applicationSupportDirectory.appending(path: "canif/claude.sock").path
var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
guard let data = try? JSONSerialization.data(withJSONObject: message),
      path.utf8.count < MemoryLayout.size(ofValue: address.sun_path)
else { exit(0) }
withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
let channel = socket(AF_UNIX, SOCK_DGRAM, 0)
_ = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
        data.withUnsafeBytes { sendto(channel, $0.baseAddress, $0.count, MSG_DONTWAIT, address, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
}
exit(0)
