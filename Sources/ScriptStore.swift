import Foundation

/// Scripts are plain Markdown files in ~/Documents/Cue Scripts.
final class ScriptStore {
    let folder: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        folder = docs.appendingPathComponent("Cue Scripts", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if scripts().isEmpty {
            let url = folder.appendingPathComponent("Welcome to Cue.md")
            try? Self.welcome.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func scripts() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles])) ?? []
        return urls
            .filter { ["md", "markdown", "txt"].contains($0.pathExtension.lowercased()) }
            .sorted { modified($0) > modified($1) }
    }

    func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    func load(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    /// Writes a new script, naming it from its first line.
    func create(text: String) -> URL {
        let firstLine = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#*_> \t")) }
            .first(where: { !$0.isEmpty }) ?? "Script"
        let cleaned = firstLine.filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }
        var base = String(cleaned.prefix(40)).trimmingCharacters(in: .whitespaces)
        if base.isEmpty { base = "Script" }
        var url = folder.appendingPathComponent(base + ".md")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).md")
            n += 1
        }
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static let welcome = """
    # Welcome to Cue

    This is your teleprompter. It sits just under the camera, so your eyes stay close to the lens while you speak. [PAUSE]

    Scripts are plain Markdown files in the Cue Scripts folder in your Documents. Edit them in any editor. Cue reloads a script the moment you save it.

    ## Cues

    Square brackets make a cue. [SLIDE] In constant-speed mode, a pause holds the scroll for a moment. [PAUSE 3] Anything else becomes a coloured marker, like this one. [LOOK UP]

    Wrap words in asterisks to give them **real emphasis**. Lines that start with two slashes are notes to yourself, and Cue hides them.

    // This line won't appear on the prompter.

    ## Shortcuts

    Control Option Return plays and pauses. Control Option P shows and hides the prompter. Control Option up and down change the speed. Control Option left and right jump back or forward a line. Control Option V switches to voice mode, where Cue follows what you say and waits when you stop.

    You can also click the prompter to play or pause, and scroll over it to nudge your place.

    That's it. Go and say something worth hearing.
    """
}
