import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

/// How the MLX engine turns context into a completion.
/// - `base`: raw text continuation against a *base* model (no template, no
///   instructions) — fast, faithful to mid-sentence flow, no steering.
/// - `instruct`: the *instruct* sibling model via its chat template, conditioned
///   on a persona + a "continue, ~N words" directive — steerable, tone-aware
///   Loads the instruct model as primary.
enum CompletionStyle: String, CaseIterable {
    case base
    case instruct

    var label: String {
        switch self {
        case .base: return String(localized: "Base")
        case .instruct: return String(localized: "Instruct")
        }
    }
}

/// Caps how much the engine generates per keystroke. Shorter = faster, less
/// drift.
enum CompletionLength: String, CaseIterable {
    case short
    case medium
    case long

    var label: String {
        switch self {
        case .short: return String(localized: "Short")
        case .medium: return String(localized: "Medium")
        case .long: return String(localized: "Long")
        }
    }

    /// Token budget handed to the sampler (the Cyrillic widener stretches it
    /// for Russian).
    var maxTokens: Int {
        switch self {
        case .short: return 6
        case .medium: return 12
        case .long: return 22
        }
    }

    /// Phrase injected into the instruct directive so the model self-limits.
    var wordsHint: String {
        switch self {
        case .short: return "at most 2–3 words"
        case .medium: return "a short phrase of at most ~6 words"
        case .long: return "at most one sentence"
        }
    }
}

/// Whether to learn and suggest the user's own words (the personal n-gram).
/// Collection only happens while on. Builds before 2026-10 stored a strength
/// (subtle/medium/strong): no case, so `@Pref` reads them as its default, on.
enum PersonalizationLevel: String {
    case off
    case on
}

/// How a completion is shown at the caret.
/// - `panel` (default): a small floating box beside the caret with the text + a
///   ⇥ hint — legible on busy backgrounds, never overlaps text, and forgiving
///   when the caret can only be estimated.
/// - `inline`: ghost text drawn on the line itself — needs an
///   accurate caret and still shows drawing glitches, so the UI marks it unstable.
enum SuggestionPresentation: String {
    case inline
    case panel
}

/// How far a suggestion reaches.
/// - `words`: the rest of the word being typed, from the user's own words and
///   the system dictionary (`WordCompletion`) — no model, nothing loaded.
/// - `sentences` (the default above 8 GB): the model continues the sentence.
enum SuggestionMode: String {
    case words
    case sentences
}

/// One-finger trigger for the composed reply: double-tap a bare modifier. The
/// chord (see `HotkeyStyle.replyLabel`) always works too — this is the reachable
/// twin, and it is a *choice* because every modifier is already somebody's
/// global hotkey (launchers, dictation, window managers).
enum ReplyGesture: String, CaseIterable {
    case option
    case shift
    case control
    case command
    case off

    var label: String {
        switch self {
        case .option: return String(localized: "Double ⌥")
        case .shift: return String(localized: "Double ⇧")
        case .control: return String(localized: "Double ⌃")
        case .command: return String(localized: "Double ⌘")
        case .off: return String(localized: "Off")
        }
    }

    /// The two physical keys to watch and the flag the modifier raises — enough
    /// to tell a press from a release, and to ignore every other modifier.
    var keys: (codes: [Int64], mask: CGEventFlags)? {
        switch self {
        case .option: return ([KeyCode.leftOption, KeyCode.rightOption], .maskAlternate)
        case .shift: return ([KeyCode.leftShift, KeyCode.rightShift], .maskShift)
        case .control: return ([KeyCode.leftControl, KeyCode.rightControl], .maskControl)
        case .command: return ([KeyCode.leftCommand, KeyCode.rightCommand], .maskCommand)
        case .off: return nil
        }
    }
}

/// Push-to-talk trigger: HOLD a bare modifier, speak, release — the transcript
/// is typed into the field you were already in.
///
/// A *hold* rather than a tap or a chord, for two reasons. The event tap only
/// watches key-DOWN (see `KeyTap`), so the one kind of key whose release we can
/// see at all is a modifier. And because `ReplyGesture` fires only on taps, a
/// hold can share a modifier with it without either one ever swallowing the
/// other — which is why the defaults (hold right ⌥ / double-tap ⌥) coexist.
///
/// Either side of the modifier counts.
///
/// This shipped right-hand-only, on the theory that the left modifier is the
/// one held while reaching for a chord. The theory was fine and the feature was
/// unusable: someone who reaches for the left key gets no pill, no error and no
/// log line — the gesture simply never fires, which is indistinguishable from
/// broken software. A chord that pauses mid-reach is handled where it should
/// be, by `DictationController.keyPressed` cancelling the capture the moment any
/// other key arrives.
enum DictationGesture: String, CaseIterable {
    case option
    case command
    case control
    case off

    var label: String {
        switch self {
        case .option: return String(localized: "Hold ⌥")
        case .command: return String(localized: "Hold ⌘")
        case .control: return String(localized: "Hold ⌃")
        case .off: return String(localized: "Off")
        }
    }

    /// Both physical keys to watch and the flag they raise — `ReplyGesture`'s
    /// table (the raw values match), so the tap-twin and the hold-twin of a
    /// modifier behave identically about which key you actually reach for.
    var keys: (codes: [Int64], mask: CGEventFlags)? { ReplyGesture(rawValue: rawValue)?.keys }
}

/// Hands-free dictation: one chord starts a capture, the next one ends it —
/// for the paragraph nobody wants to hold a key through.
///
/// A chord rather than the bare modifier `DictationGesture` uses, because both
/// one-finger meanings of a bare modifier are already spoken for: a hold is a
/// capture, a double tap is the reply flow. A third meaning on the same key
/// could only be told apart by timing the user cannot see.
///
/// The chord earns something the hold cannot have, too. `ModifierHold` waits
/// out its threshold before opening the microphone, because a modifier on its
/// way to a chord must never start recording — so the first syllable of a hold
/// is spoken into a microphone that isn't open yet. Nothing else means ⌃⌥D, so
/// a latch can open on the key-down itself.
enum DictationLatch: String, CaseIterable {
    case off
    case controlOptionD
    case controlOptionV

    var label: String {
        switch self {
        case .off: return String(localized: "Off")
        case .controlOptionD: return "⌃⌥D"
        case .controlOptionV: return "⌃⌥V"
        }
    }

    /// Both are letters on purpose. ⌃⌥Space was the obvious third option and
    /// is the wrong one: macOS binds it to "select the next input source", and
    /// this app's dictation language *follows the keyboard layout* — so the
    /// users it would break are exactly the ones the feature is built around.
    ///
    /// The key that types the letter, not the ANSI key in its place: on Dvorak
    /// the ANSI D key is labeled E, so "⌃⌥D" named a key that did nothing.
    var keyCode: Int64? {
        switch self {
        case .off: return nil
        case .controlOptionD: return Self.layoutKeyCode(typing: "d", ansi: KeyCode.d)
        case .controlOptionV: return Self.layoutKeyCode(typing: "v", ansi: KeyCode.v)
        }
    }

    /// The layout is read only once ⌃⌥ alone is down — a few key presses a
    /// day — so it is read fresh, with no input-source observer to keep.
    func matches(keyCode: Int64, flags: CGEventFlags) -> Bool {
        flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]) == [.maskControl, .maskAlternate]
            && keyCode == self.keyCode
    }

    /// Where `letter` sits in the current ASCII-capable layout, as menus
    /// resolve their shortcuts — ASCII-capable, so a Russian user (ABC or US
    /// under the Cyrillic one) keeps the ANSI keys. Text Input Sources is
    /// main-thread API, and so is the key tap that asks.
    private static func layoutKeyCode(typing letter: String, ansi: Int64) -> Int64 {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let dataPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData),
              let bytes = CFDataGetBytePtr(Unmanaged<CFData>.fromOpaque(dataPtr).takeUnretainedValue()) else {
            return ansi
        }
        return bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            // The character a key types with no modifiers, dead keys spelled out.
            keyCode(typing: letter, ansi: ansi) { code in
                var deadKeys: UInt32 = 0
                var chars = [UniChar](repeating: 0, count: 4)
                var length = 0
                guard UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                     OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys,
                                     chars.count, &length, &chars) == noErr else { return nil }
                return String(utf16CodeUnits: chars, count: length)
            }
        }
    }

    /// The key that types `letter`, by `lookup` (key code → what it types);
    /// the ANSI key when no key does — a layout that couldn't be read.
    static func keyCode(typing letter: String, ansi: Int64, lookup: (Int64) -> String?) -> Int64 {
        (0..<128).first { lookup($0) == letter } ?? ansi
    }
}

enum HotkeyStyle: String, CaseIterable {
    case tab
    case cmdSpace
    case optSpace
    case ctrlSpace

    var label: String {
        switch self {
        case .tab: return "Tab"
        case .cmdSpace: return "⌘Space"
        case .optSpace: return "⌥Space"
        case .ctrlSpace: return "⌃Space"
        }
    }

    var shiftLabel: String { "⇧" + label }

    var correctionLabel: String {
        switch self {
        case .tab: return "⌥Tab"
        case .cmdSpace: return "⌥⌘Space"
        case .optSpace: return "⌥⌘Space"
        case .ctrlSpace: return "⌥⌃Space"
        }
    }

    /// Compose-a-reply chord: the fix chord plus ⇧.
    var replyLabel: String {
        switch self {
        case .tab: return "⌥⇧Tab"
        case .cmdSpace: return "⌥⇧⌘Space"
        case .optSpace: return "⌥⇧⌘Space"
        case .ctrlSpace: return "⌃⌥⇧Space"
        }
    }

    var keyCode: Int64 {
        switch self {
        case .tab: return KeyCode.tab
        case .cmdSpace, .optSpace, .ctrlSpace: return KeyCode.space
        }
    }

    /// The accept chord's modifier; accept-all adds ⇧, the fix chord adds ⌥
    /// (⌥Space already holds ⌥, so its fix chord is ⌥⌘).
    private var base: CGEventFlags {
        switch self {
        case .tab: return []
        case .cmdSpace: return .maskCommand
        case .optSpace: return .maskAlternate
        case .ctrlSpace: return .maskControl
        }
    }

    /// Exact-modifier match, so the chords can never collide.
    private func matches(_ keyCode: Int64, _ flags: CGEventFlags, _ required: CGEventFlags) -> Bool {
        keyCode == self.keyCode
            && flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]) == required
    }

    func matchesAcceptWord(keyCode: Int64, flags: CGEventFlags) -> Bool {
        matches(keyCode, flags, base)
    }

    func matchesAcceptAll(keyCode: Int64, flags: CGEventFlags) -> Bool {
        matches(keyCode, flags, base.union(.maskShift))
    }

    /// The fix chord with ⇧ added — derived, so the two can never drift apart.
    func matchesReply(keyCode: Int64, flags: CGEventFlags) -> Bool {
        flags.contains(.maskShift)
            && matchesCorrection(keyCode: keyCode, flags: flags.subtracting(.maskShift))
    }

    func matchesCorrection(keyCode: Int64, flags: CGEventFlags) -> Bool {
        matches(keyCode, flags, self == .optSpace ? [.maskCommand, .maskAlternate] : base.union(.maskAlternate))
    }
}

/// The completion knobs, resolved with environment overrides winning over
/// stored settings so the `--eval` / `--complete` harness can A/B them without
/// touching the UI (PRETYPE_COMPLETION_STYLE / _LENGTH / _CUSTOM_INSTRUCTIONS).
struct CompletionConfig {
    var style: CompletionStyle
    var length: CompletionLength
    var instructions: String

    static func resolved() -> CompletionConfig {
        let env = ProcessInfo.processInfo.environment
        let style = env["PRETYPE_COMPLETION_STYLE"].flatMap(CompletionStyle.init(rawValue:))
            ?? Settings.completionStyle
        let length = env["PRETYPE_COMPLETION_LENGTH"].flatMap(CompletionLength.init(rawValue:))
            ?? Settings.completionLength
        let instructions = env["PRETYPE_CUSTOM_INSTRUCTIONS"] ?? Settings.customInstructions
        return CompletionConfig(style: style, length: length, instructions: instructions)
    }
}

/// One UserDefaults key and its default, stated once: a read of an unset key
/// returns the default (nothing is registered). Plist values store as
/// themselves, String-backed enums as their raw value.
@propertyWrapper
struct Pref<Value> {
    let key: String
    private let defaultValue: Value
    private let decode: (Any) -> Value?
    private let encode: (Value) -> Any

    init(_ key: String, _ defaultValue: Value) {
        self.key = key
        self.defaultValue = defaultValue
        decode = { $0 as? Value }
        encode = { $0 }
    }

    var wrappedValue: Value {
        get { Settings.store.object(forKey: key).flatMap(decode) ?? defaultValue }
        nonmutating set { Settings.store.set(encode(newValue), forKey: key) }
    }
}

extension Pref where Value: RawRepresentable, Value.RawValue == String {
    init(_ key: String, _ defaultValue: Value) {
        self.key = key
        self.defaultValue = defaultValue
        decode = { ($0 as? String).flatMap(Value.init(rawValue:)) }
        encode = { $0.rawValue }
    }
}

/// A test run's settings, in memory. The typed getters and setters come
/// through these three.
private final class TestDefaults: UserDefaults, @unchecked Sendable {
    private let values = LockedValue<[String: Any]>([:])
    override func object(forKey key: String) -> Any? { values.get()[key] }
    override func set(_ value: Any?, forKey key: String) { values.mutate { $0[key] = value } }
    override func removeObject(forKey key: String) { set(nil, forKey: key) }
}

enum Settings {
    /// Where the settings — and `Stats`' counters — are kept: the app's own
    /// defaults. A test process keeps them in memory: `UserDefaults.standard`
    /// there is the xctest tool's domain, which every test run on the Mac
    /// shares, and parallel runs (or two checkouts testing at once) rewrote
    /// each other's settings mid-test. A per-run suite in the temporary
    /// directory was no better on CI, where keys stopped taking writes for the
    /// rest of a run.
    static let store: UserDefaults = isTestProcess ? TestDefaults() : .standard
    /// XCTest is loaded only into a test process, never into the app.
    static let isTestProcess = NSClassFromString("XCTestCase") != nil
    private static let defaults = store

    /// Starter persona auto-filled from on-device system data — the account
    /// full name and the user's preferred languages — so the persona is
    /// personalized (and carries the language steering that matters for Russian)
    /// with zero typing. All local, nothing leaves the Mac; the user edits it in
    /// the menu. Measured: a personal persona lifts the instruct path to ~88%
    /// first-word vs 66% with none.
    static var defaultInstructions: String {
        // Phrasing matches the best persona measured on eval-v2 (~88% first-word):
        // "I write in <langs>, in a friendly, professional and concise voice."
        var result = ""
        let name = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name.caseInsensitiveCompare(NSUserName()) != .orderedSame {
            result += "My name is \(name). "
        }
        let langs = writingLanguageNames()
        if langs.isEmpty {
            result += "I write in a friendly, professional and concise voice."
        } else {
            // "English and Russian", "English, Russian, and German".
            let list = langs.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            result += "I write in \(list), in a friendly, professional and concise voice."
        }
        return result
    }

    /// English names of the languages the user writes in — enabled **keyboard
    /// layouts** first (the most direct signal of what you type), then preferred
    /// languages — deduped, up to 3.
    private static func writingLanguageNames() -> [String] {
        let english = Locale(identifier: "en_US")
        var seen = Set<String>()
        var names: [String] = []
        func add(_ code: String) {
            guard names.count < 3,
                  let base = Locale(identifier: code).language.languageCode?.identifier,
                  !seen.contains(base) else { return }
            seen.insert(base)
            if let name = english.localizedString(forLanguageCode: base) { names.append(name) }
        }
        keyboardLanguages().forEach(add)
        Locale.preferredLanguages.forEach(add)
        return names
    }

    /// Language of the layout that is selected RIGHT NOW ("ru" while the
    /// Russian keyboard is active). The closest thing to a free signal of which
    /// language the user is about to *speak*, so dictation follows it by
    /// default instead of asking. nil when the active source declares no
    /// language (some IMEs, the emoji picker).
    static var currentKeyboardLanguage: String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let first = firstLanguage(of: source), !first.isEmpty else { return nil }
        return first
    }

    /// First language of each enabled keyboard layout / input mode (e.g. the
    /// "Russian – PC" keyboard → "ru"). Carbon Text Input Sources; no permission.
    static func keyboardLanguages() -> [String] {
        guard let sources = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else {
            return []
        }
        let keyboardTypes = [kTISTypeKeyboardLayout as String, kTISTypeKeyboardInputMode as String]
        var result: [String] = []
        for source in sources {
            if let typePtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) {
                let type = Unmanaged<CFString>.fromOpaque(typePtr).takeUnretainedValue() as String
                guard keyboardTypes.contains(type) else { continue }
            }
            if let first = firstLanguage(of: source) { result.append(first) }
        }
        return result
    }

    /// The first language an input source declares ("ru"), if any.
    private static func firstLanguage(of source: TISInputSource) -> String? {
        guard let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return nil }
        return (Unmanaged<CFArray>.fromOpaque(ptr).takeUnretainedValue() as? [String])?.first
    }

    /// One-shot rewrites of stored values. Runs first thing in main.
    static func migrate(isFetched: (String) -> Bool = ModelStorage.isFetched) {
        // The ghost slider's floor rose from 0.1 to 0.4; a value stored under
        // the old one kept the ghost near-invisible.
        if ghostOpacity < 0.4 { ghostOpacity = 0.4 }
        // A pick whose build changed (Qwen3.5 → Base 6-bit, MiniCPM5 → 8-bit)
        // follows it; the old build keeps serving until the new one is here
        // (`ModelCatalog.repo(for:)`).
        let newer = { (id: String) in ModelCatalog.previousBuilds.first { $0.value.contains(id) }?.key }
        if let stored = defaults.string(forKey: "mlxModelID"), let new = newer(stored) {
            defaults.set(new, forKey: "mlxModelID")
        }
        if let new = newer(autoModelID) { autoModelID = new }
        // The catalog changes over time; clear stale model picks every launch.
        if let stored = defaults.string(forKey: "mlxModelID"), ModelCatalog.option(for: stored) == nil {
            defaults.removeObject(forKey: "mlxModelID")
        }
        // The memory ladder: seeded with today's default, and dropped by a
        // pick of the user's own. When an update moves the default, a pick
        // still on the old one is stored, so the registered default can't
        // swap it before the new one is here (`pendingDefault`).
        let ladder = ModelCatalog.defaultID
        if let stored = defaults.string(forKey: "mlxModelID"), stored != autoModelID { autoModelID = ladder }
        if ModelCatalog.option(for: autoModelID) == nil { autoModelID = ladder }
        if autoModelID != ladder, (defaults.string(forKey: "mlxModelID") ?? autoModelID) == autoModelID {
            let style = defaults.object(forKey: "completionStyle") == nil
                ? ModelCatalog.recommended(for: autoModelID).style : completionStyle
            if isFetched(ModelStorage.weights(for: autoModelID, style: style)) {
                completionStyle = style
                mlxModelID = autoModelID
            } else {
                // Nothing here to keep serving: the new default downloads
                // like any first pick.
                defaults.removeObject(forKey: "mlxModelID")
                autoModelID = ladder
            }
        }
    }

    @Pref("onboardingCompleted", false) static var onboardingCompleted: Bool

    @Pref("enabled", true) static var enabled: Bool

    /// No completions while the Mac runs on battery: every suggestion is a GPU
    /// burst, and battery drain is the most-cited reason people quit local
    /// autocomplete. Off by default; see `AppPolicy.pausedForBattery`.
    @Pref("pauseOnBattery", false) static var pauseOnBattery: Bool

    @Pref("userBlacklist", []) static var userBlacklist: [String]

    /// Local JSONL journal of suggestion outcomes (accepted / dismissed /
    /// typed-past) — the dataset for the offline replay bench and future
    /// personalization. Never leaves the Mac.
    @Pref("suggestionJournal", true) static var suggestionJournalEnabled: Bool

    /// Whether Pretype may ask GitHub once a day whether a newer release exists
    /// (see `UpdateChecker`). Off means the app makes no outbound request the
    /// user didn't start. The menu's manual check works either way.
    @Pref("automaticUpdateCheck", true) static var automaticUpdateCheck: Bool

    /// ⇧⌘2 copies text from a region of the screen. Off by default: a global
    /// chord swallowed for everyone would break the apps that bind it (Xcode's
    /// Organizer). The menu item works either way.
    @Pref("screenTextChord", false) static var screenTextChord: Bool

    /// Opt-in OCR of the focused window for richer model context.
    @Pref("screenContext", false) static var screenContextEnabled: Bool

    /// Opt-in: feed the current clipboard text to the model as extra context
    /// (the thing being replied to is often just-copied). Same label-free
    /// prompt block as the screen context; concealed/transient pasteboards
    /// (password managers mark both) are never read.
    @Pref("clipboardContext", false) static var clipboardContextEnabled: Bool

    /// Extra persona lines for one specific app (exact lowercased bundle ID →
    /// text), appended to `customInstructions` in the instruct directive —
    /// "formal, no emoji" for Mail, "casual and short" for Slack.
    @Pref("perAppInstructions", [:]) static var perAppInstructions: [String: String]

    /// The per-app addition for the app being typed in, or nil when none is
    /// configured (or it's blank). A website's own lines win over its
    /// browser's: in Chrome, Gmail and Slack want different voices, and the
    /// app entry can't tell them apart. The most specific matching site entry
    /// is the one used.
    static func perAppInstructions(for bundleID: String?, site host: String?) -> String? {
        let site = host.flatMap { host in
            perAppInstructions
                .filter { AppPolicy.site(host, matches: $0.key) }
                .max { $0.key.count < $1.key.count }?.value
        }
        let app = bundleID.flatMap { perAppInstructions[$0.lowercased()] }
        return [site, app].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    @Pref("mlxModelID", ModelCatalog.defaultID) static var mlxModelID: String

    /// The model the memory ladder (`ModelCatalog.defaultID`) last gave this
    /// install. A pick equal to it follows the ladder: when an update moves
    /// the default (a re-tier, or a move to a Mac with more memory), it keeps
    /// serving until the new default's weights are here — never a forced
    /// download. "" until the first launch that has it.
    @Pref("autoModelID", "") static var autoModelID: String

    /// The new default a pick following the ladder waits for; nil when none.
    /// The maintenance pass (`AppDelegate`) fetches its weights quietly, then
    /// switches.
    static var pendingDefault: String? {
        let next = ModelCatalog.defaultID
        return autoModelID != next && mlxModelID == autoModelID ? next : nil
    }

    /// Wait after a keystroke before querying. Replayed typing (lognormal
    /// gaps, median 190 ms): 120 → 60 ms cut pause→ghost p50 by 55–76 ms
    /// across E4B/E2B/Qwen3.5 for +12–18% engine work — most gaps clear
    /// 120 ms anyway, so the old value mostly added latency.
    static let debounceMs = 60

    /// "Auto" mode: Style and Length follow `ModelCatalog.recommended(for:)` for
    /// the selected model (and re-apply on model switch), instead of the user
    /// tuning them by hand. On by default.
    @Pref("useRecommendedSettings", true) static var useRecommendedSettings: Bool

    /// Logprob confidence gate (base only): abstain when the shown suggestion's
    /// mean first-word logprob is below the model's τ
    /// (`ModelCatalog.Recommendation.logprobGateTau`). Trades coverage
    /// for precision at **0×** extra decode — the first-word logprob is already captured live by the
    /// decode loop (validated in Eval/BASELINE.md). Off by default.
    @Pref("logprobGate", false) static var logprobGate: Bool

    /// Free the resident MLX model after this many minutes idle (0 = never). A
    /// background menu-bar app shouldn't hold several GB while unused; the next
    /// focus/keystroke reloads it from the on-disk cache. A reload costs
    /// ~0.6–1.2 s even with the tokenizer kept; on 32 GB+ Macs, where the
    /// memory-pressure unload still frees the model the moment macOS needs the
    /// RAM, the model waits out a longer pause instead. A picked value always wins.
    @Pref("idleUnloadMinutes", ModelCatalog.machineRamGB >= 32 ? 15 : 5) static var idleUnloadMinutes: Int

    /// Serve Gemma's per-layer embedding table from the model file instead of
    /// memory (`HostPLE`): −1.3 GB on E2B, −1.5 GB on E4B, identical outputs,
    /// a few ms more per suggestion (decode −10…16% on M4 Max, 2026-10-16).
    /// On by default where that memory is scarce; a picked value always wins.
    @Pref("pleFromDisk", ModelCatalog.machineRamGB <= 16) static var pleFromDisk: Bool

    /// Which measured axis the Model tab's accuracy surfaces show: "*" =
    /// equal-weight average over all measured languages (the multilingual
    /// default), "core" = the EN+RU *pooled* booking — English and Russian
    /// score differently inside it, so it answers for neither on its own and
    /// both are selectable separately (largest sample — and the only
    /// axis the settings projections are measured on), or a language code
    /// from `ModelMetrics.evalLanguages`. Presentation-only: never feeds the
    /// completion pipeline.
    @Pref("accuracyAxis", "*") static var accuracyAxis: String

    /// Show the model map's settings machinery — the config dots, the reachable
    /// zone and the projected ring. Its own switch rather than an entry in the
    /// language picker: those projections are anchored to the pooled
    /// English+Russian booking and to constants from single experiments (the
    /// logprob-gate figures come from one calibration model), so they are not a language's
    /// numbers and can't be redrawn against one. Turning it on moves the whole
    /// tab onto that sample and says so; the language you picked is remembered
    /// and comes back when you turn it off.
    @Pref("settingsMapMode", false) static var settingsMapMode: Bool

    /// The Model tab's "All models" section as the map (true) or the ranked
    /// list. Settings-map mode applies only while the map shows: the list has
    /// no settings dots to justify the pooled sample.
    @Pref("modelsAsMap", false) static var modelsAsMap: Bool

    /// Base (raw continuation) vs instruct (persona-aware) completion. Ships
    /// pre-matched to the default model's recommendation: nothing applies it
    /// at boot, and the engine reads the stored style directly — so the
    /// base-only Qwen3.5 floor (small-RAM Macs) would otherwise launch in its
    /// broken instruct mode.
    @Pref("completionStyle", ModelCatalog.recommended(for: ModelCatalog.defaultID).style)
    static var completionStyle: CompletionStyle

    /// How long a single completion may be.
    @Pref("completionLength", CompletionLength.short) static var completionLength: CompletionLength

    /// Free-text persona/voice used in instruct mode. Ships with a generic default; the user can edit or clear it.
    @Pref("customInstructions", defaultInstructions) static var customInstructions: String

    /// The personal n-gram fast-path. On by default; everything stays
    /// on-device. Off disables learning too.
    @Pref("personalizationLevel", PersonalizationLevel.on) static var personalizationLevel: PersonalizationLevel

    /// Inline ghost text vs a floating panel beside the caret.
    @Pref("suggestionPresentation", SuggestionPresentation.panel)
    static var suggestionPresentation: SuggestionPresentation

    /// The Settings pane last shown: the window reopens on it.
    @Pref("settingsTab", SettingsTab.general) static var settingsTab: SettingsTab

    /// 0.45 read as near-invisible over real app backgrounds; 0.7 is still
    /// clearly "ghost" next to the host text but survives noise.
    /// Floored at 0.4 by `migrate()`, like the Settings slider.
    @Pref("ghostOpacity", 0.7) static var ghostOpacity: Double

    @Pref("hotkeyStyle", HotkeyStyle.tab) static var hotkeyStyle: HotkeyStyle

    /// Read on every modifier event, so a change applies to the next keypress —
    /// no relaunch, no event-tap rebuild.
    @Pref("replyGesture", ReplyGesture.option) static var replyGesture: ReplyGesture

    /// Offer the reply unasked when the caret lands in an empty message box of
    /// a chat (`AppPolicy.isChat`). Off by default: it reads the window on
    /// every such focus.
    @Pref("autoReply", false) static var autoReply: Bool

    // MARK: Features — each its own switch in Settings → General; `enabled`
    // pauses them all.

    /// Suggestions as you type. Many people come for the fixes alone, and a
    /// ghost at every pause is noise to them.
    @Pref("suggestions", true) static var suggestionsEnabled: Bool
    /// Words by default on an 8 GB Mac: there the model is a fixer first,
    /// loaded for ⌥⇥, a reply or a dictation clean-up and freed after.
    /// A picked mode always wins.
    @Pref("suggestionMode", ModelCatalog.machineRamGB <= 8 ? SuggestionMode.words : .sentences)
    static var suggestionMode: SuggestionMode
    /// The mode suggestions run on now: the picked one, or Words while macOS
    /// reports memory pressure (`MemoryPressure`) or while text runs on a
    /// ChatGPT plan without `planSuggestions`. Settings shows the pick.
    static var activeSuggestionMode: SuggestionMode {
        MemoryPressure.isRaised || (apiText.usesChatGPTPlan && !planSuggestions) ? .words : suggestionMode
    }
    /// Sentence suggestions on a ChatGPT plan. Off by default: each one waits
    /// about a second and spends the plan's allowance, which ChatGPT itself
    /// shares. Fix, reply and rewrite use the plan either way.
    @Pref("planSuggestions", false) static var planSuggestions: Bool
    /// Suggestions in an AI agent's input box in a terminal (`AgentPrompt`).
    @Pref("agentPromptSuggestions", true) static var agentPromptSuggestions: Bool
    /// The fix chord with its selection pill, and the inline fixes below.
    @Pref("fixes", true) static var fixesEnabled: Bool
    /// The system spell-checker's pill over a misspelled word.
    @Pref("fixTypos", true) static var fixTypos: Bool
    /// A sure typo is fixed without a key; ⌘Z brings the word back (`SpellChecker.isSure`).
    @Pref("autoFixTypos", false) static var autoFixTypos: Bool
    /// A word typed on the wrong keyboard layout gets a fix (`LayoutFix`).
    /// On by default where the keyboards type two alphabets (`LayoutFix.hasTwoAlphabets`).
    @Pref("fixLayout", LayoutFix.hasTwoAlphabets) static var fixLayout: Bool
    /// A missed space or hyphen gets a fix (`SpellChecker.spacing`).
    @Pref("fixSpacing", true) static var fixSpacing: Bool
    /// Words whose fix the user left or took back, and how often: from two
    /// on, the word is theirs and gets no fix (`KeptWords`).
    @Pref("keptWords", [:]) static var keptWords: [String: Int]
    /// ":shrug:" → 🤷 (`EmojiShortcodes`).
    @Pref("emojiShortcodes", true) static var emojiShortcodes: Bool
    /// "12*4=" → 48 (`InlineCalculator`).
    @Pref("inlineMath", true) static var inlineMath: Bool
    /// The reply chord, its double-tap and `autoReply`.
    @Pref("replies", true) static var repliesEnabled: Bool

    /// Completions ask the model. Off, the completion model never loads:
    /// fixes and replies load theirs on first use.
    static var completionsUseModel: Bool { suggestionsEnabled && suggestionMode == .sentences }

    /// Completions ask the model right now: not paused, and not Words standing
    /// in for memory. The only consumer of the OCR block, the retrieved
    /// examples and a prefill: a reply takes its own capture.
    static var completionsAskModel: Bool { enabled && completionsUseModel && activeSuggestionMode == .sentences }

    /// Something shows itself while the user types — a suggestion, or a fix's
    /// pill — so every keystroke reads the field. Neither: no read at all.
    static var watchesTyping: Bool { suggestionsEnabled || fixesEnabled }

    /// Hold-to-talk dictation; turning it on is what asks for the microphone.
    /// OFF until asked for: it is the one feature that opens the microphone,
    /// and a third permission prompt at first launch (after Accessibility and
    /// Screen Recording) is not something to spring on someone who came for
    /// autocomplete.
    @Pref("dictation", false) static var dictationEnabled: Bool

    @Pref("dictationGesture", DictationGesture.option) static var dictationGesture: DictationGesture

    /// The chord that starts and ends a hands-free capture. On by default
    /// *within* dictation (which is itself off): someone who has just turned
    /// the microphone on should find both halves of the feature there, and a
    /// chord that starts nothing until dictation is enabled costs an unused
    /// key binding.
    @Pref("dictationLatch", DictationLatch.controlOptionD) static var dictationLatch: DictationLatch

    /// How long a hands-free capture may hear nothing before it ends itself and
    /// types what it has. 0 turns it off — then only a second press of the
    /// chord (or the ceiling) stops it. Long enough to think mid-sentence,
    /// short enough that a capture forgotten about doesn't run to the ceiling.
    @Pref("dictationSilence", 5.0) static var dictationSilence: TimeInterval

    /// Run the transcript through the model's minimal-edit fix before typing
    /// it — free on top of a generation the user is already waiting for, and
    /// it is what makes this Pretype's dictation rather than a second copy of
    /// the system's.
    @Pref("dictationPolish", true) static var dictationPolish: Bool
    @Pref("dictationTranslateToEnglish", false) static var dictationTranslateToEnglish: Bool
    /// Empty follows the text engine; an explicit pick affects only finished dictation.
    @Pref("dictationTranslationModel", "") static var dictationTranslationModel: String
    @Pref("dictationTranslationAPIModel", "") static var dictationTranslationAPIModel: String
    static let translationAPIID = "translation.configured-api"

    /// Voice command mode: dictating while text is selected speaks an
    /// INSTRUCTION for that selection ("make it shorter", "translate to
    /// English"), previewed like a ⌥⇥ fix. Off by default — it changes what
    /// dictating over a selection means (otherwise: replace it).
    @Pref("dictationCommands", false) static var dictationCommands: Bool

    /// Apps and websites where a dictation ends with ⏎ — "send" in a chat or
    /// an agent's prompt. Exact bundle IDs and site entries (see
    /// `AppPolicy.dictationSendHits`), added from the menu bar or Settings;
    /// empty by default.
    @Pref("dictationSendApps", []) static var dictationSendApps: [String]

    /// Names and terms dictation spells as written here ("My words" in
    /// Settings → Dictation): a hint to the transcriber and the spelling
    /// pass's own list, ahead of what it infers from the page.
    @Pref("dictationWords", []) static var dictationWords: [String]

    /// Dictate the languages Apple's newer speech model doesn't cover with
    /// Parakeet instead (see `Parakeet`). Off by default — turning it on is
    /// the consent for a ~610 MB download.
    @Pref("dictationParakeet", false) static var dictationParakeet: Bool

    /// Suggestions, fix and reply on a hosted model instead of the on-device
    /// one (Settings → API). Off by default — on, typed text leaves the Mac.
    static var apiText: APIConfig {
        get { apiConfig("apiText") ?? APIConfig(provider: APIProvider.all[0], kind: .text) }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "apiText") }
    }

    /// Dictation on a hosted speech model. Off by default — on, recorded
    /// audio leaves the Mac.
    static var apiAudio: APIConfig {
        get { apiConfig("apiAudio") ?? APIConfig(provider: APIProvider.all[0], kind: .audio) }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "apiAudio") }
    }

    private static func apiConfig(_ key: String) -> APIConfig? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(APIConfig.self, from: $0) }
    }

    /// Which microphone a capture opens: "auto" (keep a Bluetooth headset out
    /// of call mode — see `AudioDevices`), "system" (always the system default
    /// input), or a device UID.
    @Pref("dictationInput", "auto") static var dictationInput: String

    /// Language to dictate in: "auto" follows the active keyboard layout, any
    /// other value is a language/locale identifier the user pinned.
    @Pref("dictationLanguage", "auto") static var dictationLanguage: String

    /// The locale a dictation session should open with. "auto" reads the
    /// layout that is active at the moment the key goes down — a bilingual
    /// user switches languages by switching keyboard, which they already do to
    /// type, so there is nothing extra to set.
    static var resolvedDictationLocale: Locale {
        let stored = dictationLanguage
        if stored != "auto", !stored.isEmpty { return Locale(identifier: stored) }
        if let current = currentKeyboardLanguage { return Locale(identifier: current) }
        return Locale.current
    }
}

/// Start Pretype with the Mac. Deliberately NOT a `Settings` key: the truth
/// lives in launchd, and the user can flip the same switch in System Settings →
/// General → Login Items. A mirrored bool would drift into a switch that lies,
/// so every read goes back to `SMAppService.mainApp.status`.
enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// Extra line under the toggle when the plain caption isn't the whole story.
    static func note(_ status: SMAppService.Status) -> String? {
        status == .requiresApproval
            ? String(localized: "macOS is holding this one: allow Pretype in System Settings → General → Login Items.")
            : nil
    }

    static func set(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Recoverable, and already visible to the user: the caller re-reads
            // `status`, so a refused registration snaps the switch back.
            DebugLog.shared.log("ERROR", "login item \(on ? "register" : "unregister") failed: "
                + error.localizedDescription)
        }
    }
}
