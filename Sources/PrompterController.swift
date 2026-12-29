import AppKit

/// Owns the script, the scroll position and the speech follower.
@MainActor
final class PrompterController {
    let settings: AppSettings
    let store: ScriptStore
    let window: PrompterWindowController
    let speech: SpeechFollower
    var view: PrompterView { window.view }

    private(set) var currentURL: URL?
    private(set) var playing = false {
        didSet {
            if playing != oldValue {
                updateSpeech()
                updateActivity()
            }
        }
    }
    private var activity: NSObjectProtocol?
    var isVisible: Bool { window.isVisible }

    private var script = ParsedScript()
    private var currentModified = Date.distantPast
    private var index: Double = 0          // fractional word index shown on the eye line
    private var target: Double = 0         // where voice mode wants to be
    private var displayedY: CGFloat = 0
    private var scrollY: CGFloat = 0        // content y on the eye line (target)
    private var seenGeneration = -1
    private var holdRemaining: Double = 0
    private var consumedHolds = Set<Int>()
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var lastMode: ScrollMode
    private var lastLocale: String
    private var speechStatus = ""
    private var frameTimer: Timer?
    private var watchTimer: Timer?

    init() {
        let s = AppSettings.shared
        settings = s
        store = ScriptStore()
        window = PrompterWindowController()
        speech = SpeechFollower()
        lastMode = s.scrollMode
        lastLocale = s.speechLocale

        speech.onWords = { [weak self] words in self?.heard(words) }
        speech.onStatus = { [weak self] text in self?.speechStatus = text }
        view.onClick = { [weak self] in self?.togglePlay() }
        view.onScroll = { [weak self] dy in self?.scroll(by: dy) }
        window.onMoved = { [weak self] origin in
            guard let self, self.settings.displayMode == .floating else { return }
            self.settings.floatingOrigin = origin
        }

        applySettings()
        let urls = store.scripts()
        if let url = urls.first(where: { $0.lastPathComponent == s.lastScript }) ?? urls.first {
            open(url)
        }

        // Frames come from the display (in step with the screen's refresh).
        // The timer is only a fallback if the display link isn't firing.
        view.onFrame = { [weak self] in self?.tick() }
        view.startFrames()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if ProcessInfo.processInfo.systemUptime - self.lastTick > 0.05 { self.tick() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer

        watchTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForEdits() }
        }
    }

    // MARK: - Scripts

    func open(_ url: URL) {
        currentURL = url
        settings.lastScript = url.lastPathComponent
        currentModified = store.modified(url)
        view.title = url.deletingPathExtension().lastPathComponent
        load(store.load(url), keepPosition: false)
    }

    private func load(_ text: String, keepPosition: Bool) {
        script = ScriptParser.parse(text)
        view.setScript(script, fontSize: CGFloat(settings.fontSize))
        if keepPosition {
            let count = Double(script.words.count)
            index = min(index, count)
            target = min(target, count)
            scrollY = view.y(at: index)
        } else {
            restart()
        }
    }

    private func checkForEdits() {
        guard let url = currentURL else { return }
        let modified = store.modified(url)
        guard modified > currentModified else { return }
        currentModified = modified
        load(store.load(url), keepPosition: true)
    }

    // MARK: - Commands

    func show() {
        window.apply(settings)
        window.show()
        updateSpeech()
    }

    func hide() {
        playing = false
        window.hide()
        updateSpeech()
    }

    func toggleWindow() {
        if window.isVisible { hide() } else { show() }
    }

    func togglePlay() {
        guard !script.words.isEmpty else { return }
        if !window.isVisible { show() }
        if !playing && index >= Double(script.words.count) - 0.01 { restart() }
        playing.toggle()
    }

    func restart() {
        playing = false
        index = 0
        target = 0
        holdRemaining = 0
        consumedHolds.removeAll()
        scrollY = view.y(at: 0)
        displayedY = scrollY
        view.contentOffset = displayedY
    }

    func changeSpeed(by delta: Double) {
        settings.wpm = min(300, max(50, settings.wpm + delta))
    }

    func toggleMode() {
        settings.scrollMode = settings.scrollMode == .voice ? .constant : .voice
    }

    /// Jump to the start of the previous or next line.
    func moveLine(_ direction: Int) {
        let starts = view.lineStarts
        guard !starts.isEmpty else { return }
        let current = Int(index.rounded(.down))
        let line = starts.lastIndex(where: { $0 <= current }) ?? 0
        let newLine = min(max(0, line + direction), starts.count - 1)
        jump(to: Double(starts[newLine]))
    }

    private func scroll(by delta: CGFloat) {
        let y = view.y(at: index) - delta
        jump(to: view.index(forY: y))
        displayedY = scrollY
    }

    private func jump(to newIndex: Double) {
        index = min(max(0, newIndex), Double(script.words.count))
        target = index
        scrollY = view.y(at: index)
        holdRemaining = 0
        let reached = Int(index.rounded(.down))
        consumedHolds = consumedHolds.filter { $0 <= reached }
    }

    // MARK: - Settings

    func applySettings() {
        window.apply(settings)
        view.setFontSize(CGFloat(settings.fontSize))
        if settings.scrollMode != lastMode {
            lastMode = settings.scrollMode
            target = index
            scrollY = view.y(at: index)
            holdRemaining = 0
        }
        if settings.speechLocale != lastLocale {
            lastLocale = settings.speechLocale
            if speech.active { speech.stop() }
        }
        updateSpeech()
    }

    /// Stops macOS slowing Cue's timer (App Nap) while the script is scrolling.
    private func updateActivity() {
        if playing && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical],
                reason: "Scrolling the teleprompter")
        } else if !playing, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }

    private func updateSpeech() {
        let want = playing && settings.scrollMode == .voice && window.isVisible
        if want && !speech.active {
            speechStatus = ""
            speech.start(localeID: settings.speechLocale)
        } else if !want && speech.active {
            speech.stop()
            speechStatus = ""
        }
    }

    // MARK: - Voice

    private func heard(_ words: [String]) {
        guard playing, settings.scrollMode == .voice else { return }
        let current = Int(target.rounded(.down))
        if let next = VoiceMatcher.nextIndex(spoken: words, script: script.norms, current: current),
           Double(next) > target {
            target = min(Double(next), Double(script.words.count))
        }
    }

    // MARK: - Animation

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(now - lastTick, 0.1)
        lastTick = now
        guard window.isVisible else { return }

        let count = Double(script.words.count)
        if view.layoutGeneration != seenGeneration {
            seenGeneration = view.layoutGeneration
            scrollY = view.y(at: index)
            displayedY = scrollY
        }

        if playing {
            switch settings.scrollMode {
            case .constant:
                // Plain, steady scroll: the text moves up at a fixed speed in points
                // per second, averaged so the script takes as long as the wpm says.
                if holdRemaining > 0 {
                    holdRemaining -= dt
                } else if index < count {
                    let before = Int(index.rounded(.down))
                    let speed = view.pointsPerWord * CGFloat(settings.wpm / 60.0)
                    scrollY = min(view.y(at: count), scrollY + speed * CGFloat(dt))
                    var next = view.index(forY: scrollY)
                    let after = Int(next.rounded(.down))
                    if after > before {
                        for k in (before + 1)...after {
                            if let hold = script.holds[k], !consumedHolds.contains(k) {
                                consumedHolds.insert(k)
                                holdRemaining = hold
                                next = Double(k)
                                scrollY = view.y(at: next)
                                break
                            }
                        }
                    }
                    index = next
                    target = next
                } else {
                    playing = false
                }
            case .voice:
                let diff = target - index
                index = abs(diff) < 0.01 ? target : index + diff * min(1, dt * 6)
                scrollY = view.y(at: index)
            }
        }

        if settings.scrollMode == .constant {
            displayedY = scrollY
        } else {
            let dy = scrollY - displayedY
            displayedY = abs(dy) < 0.3 ? scrollY : displayedY + dy * CGFloat(min(1, dt * 10))
        }
        view.contentOffset = displayedY
        updateStatus(count: count)
    }

    private func updateStatus(count: Double) {
        view.progress = count > 0 ? index / count : 0
        if settings.scrollMode == .voice {
            if playing {
                view.status = "● " + (speechStatus.isEmpty ? "Listening" : speechStatus)
            } else {
                view.status = "Voice · paused"
            }
        } else {
            let wpm = max(settings.wpm, 1)
            let seconds = Int(max(0, count - index) / wpm * 60)
            let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
            if !playing {
                view.status = "Paused · \(Int(wpm)) wpm · \(time)"
            } else if holdRemaining > 0 {
                view.status = "Pause · \(time) left"
            } else {
                view.status = "\(Int(wpm)) wpm · \(time) left"
            }
        }
    }
}
