import Foundation
import SwiftUI
import AVFoundation

public struct ShareItem: Identifiable {
    public let id = UUID()
    public let url: URL
}

public struct SimMessage: Identifiable, Equatable {
    public let id = UUID()
    public let isUser: Bool
    public let title: String
    public let text: String
    public let clipIDs: [String]
    public let livePCM8k: Data?
    public let badge: String?

    public init(isUser: Bool, title: String, text: String, clipIDs: [String] = [], livePCM8k: Data? = nil, badge: String? = nil) {
        self.isUser = isUser
        self.title = title
        self.text = text
        self.clipIDs = clipIDs
        self.livePCM8k = livePCM8k
        self.badge = badge
    }
}

@MainActor
public final class NevaViewModel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published public var store: BookStore?
    @Published public var startupError: String?

    @Published public var book: Book = Book()
    @Published public var steps: [Step] = defaultScenario
    @Published public var lengths: [String: Double] = [:]
    @Published public var branches: [String: [String: String]] = [:]

    @Published public var modelStatus: String = "Не загружено"
    @Published private(set) var advancedStarted = false
    @Published public var brainStatus: Int = 0 // 0=idle, 1=loading, 2=ready, -1=failed
    @Published public var llmStatus: Int = 0   // 494M Vikhr-Qwen-2.5 LLM
    @Published public var gigaAMStatus: Int = 0 // 240M Sber GigaAM-v3 ASR
    @Published public var neuralTTSStatus: Int = 0 // Piper VITS Live Neural Russian TTS
    @Published public var appleSpeechAvailable: Bool = false

    @Published public var selectedTab: Int = 0
    @Published public var selectedStepIndex: Int = 0
    @Published public var selectedBranchSource: String = "hello"

    @Published public var busy: Bool = false
    @Published public var toastMessage: String?
    @Published public var errorMessage: String?
    @Published public var shareItem: ShareItem?

    // Audio playback & waveform
    @Published public var isPlaying: Bool = false
    @Published public var currentWaveform: [CGFloat] = Array(repeating: 0.25, count: 60)
    @Published public var isRecordingStep: Bool = false
    @Published public var isRecordingSim: Bool = false
    @Published public var isRecordingClone: Bool = false
    @Published public var recordElapsed: Int = 0
    @Published public var liveWaveBars: [CGFloat] = Array(repeating: 0.12, count: 40)

    // Simulator
    @Published public var simMessages: [SimMessage] = []
    @Published public var simFlow: Flow = Flow()
    @Published public var simEnded: Bool = false
    @Published public var simResponding: Bool = false

    // SIP credentials (persistently stored in iOS Keychain + UserDefaults — never resets!)
    @Published public var sipLogin: String = ""
    @Published public var sipServer: String = ""
    @Published public var sipPassword: String = ""
    @Published public var sipPort: String = "5060"
    @Published public var sipPrefix: String = "7"
    @Published public var sipTimeout: Int = 30
    @Published public var testPhone: String = ""
    @Published public var sipVerified: Bool = false
    @Published public var sipSaved: Bool = false

    // Live Call / SIP Activity
    @Published public var activity: ActivityState = ActivityState()
    @Published public var showActivitySheet: Bool = false
    @Published public var nextCardSeconds: Int = 0
    @Published public var nextCardTarget: Person?
    @Published public var pendingCallPerson: Person?

    // Personal manager (voice clone + multi-call & voice-note analyzer)
    @Published public var cloneBaseVoice: String = "dmitri"
    @Published public var cloneTau: Double = 0.22
    @Published public var cloneStatus: String = ""
    @Published public var cloning: Bool = false
    @Published public var analysisStatus: String = ""
    @Published public var analyzing: Bool = false

    // Import summary sheet
    @Published public var lastImportResult: ImportResult?

    private var audioPlayer: AVAudioPlayer?
    private let micRecorder = MicRecorder()
    private var recordTimer: Timer?
    private var activityTimer: Timer?
    private var nextCardTimer: Timer?
    private var toastTask: Task<Void, Never>?

    private let warmPool = SIPWarmPool()
    private var activeCancel: CancelToken?

    public override init() {
        super.init()
    }

    public var bundleDir: URL {
        Bundle.main.resourceURL ?? URL(fileURLWithPath: Bundle.main.bundlePath)
    }

    public var interestedPeople: [Person] {
        book.people.filter { $0.status == "Нужен звонок" && book.excluded[$0.phone] != true }
    }

    public var unhandledLeadsCount: Int {
        interestedPeople.filter { !$0.handled }.count
    }

    public var currentSpeaker: String {
        store?.speaker() ?? "dmitri"
    }

    public var hasClonedVoice: Bool {
        store?.cloneFolder() != nil
    }

    public var effectiveSettings: Settings {
        store?.effectiveSettings() ?? .defaults
    }

    public var allStepsHaveAudio: Bool {
        steps.allSatisfy { lengths[$0.id] != nil }
    }

    public var hasEnhancedRussianTTS: Bool {
        neuralTTSStatus == 2 || SystemTTS.hasEnhancedRussianVoice()
    }

    public var asrReadyForUse: Bool {
        gigaAMStatus == 2 || modelStatus == "Готово" || appleSpeechAvailable
    }

    // MARK: - Startup & Refresh

    public func start() {
        guard store == nil else { return }
        do {
            var appSupport = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            var rv = URLResourceValues()
            rv.isExcludedFromBackup = true
            try? appSupport.setResourceValues(rv)

            let dataDir = appSupport.appendingPathComponent("data", isDirectory: true)
            let s = try BookStore(dataDir: dataDir, bundleDir: bundleDir)
            self.store = s
            self.cloneBaseVoice = s.book.cloneBaseVoice
            self.cloneTau = s.book.cloneTau

            // Auto-restore saved SIP account from iOS Keychain + UserDefaults
            let savedSIP = SIPCredentialStore.load(dataDir: dataDir)
            self.sipLogin = savedSIP.login
            self.sipServer = savedSIP.server
            self.sipPassword = savedSIP.password
            self.sipPort = savedSIP.port
            self.sipPrefix = savedSIP.prefix
            self.sipTimeout = savedSIP.timeout
            self.testPhone = savedSIP.testPhone
            self.sipSaved = savedSIP.isConfigured

            refreshSnapshot()
            loadWaveformForSelectedStep()
            if simMessages.isEmpty {
                resetSimulator(playAudio: false)
            }
        } catch {
            self.startupError = error.localizedDescription
        }
    }

    public func startAdvancedModels() {
        guard store != nil, !advancedStarted else { return }
        advancedStarted = true
        modelStartupQueue.async { [weak self] in
            let detail = nevaModuleError().map { String(cString: $0) }
            Task { @MainActor in
                guard let self else { return }
                if let detail {
                    self.advancedStarted = false
                    self.errorMessage = "Не удалось подключить ИИ. Проверьте подпись NevaAI и llama.\n" + detail
                } else {
                    self.loadAdvancedModels()
                }
            }
        }
    }

    private func loadAdvancedModels() {
        guard let s = store else { return }
        if modelStatus == "Не загружено" { startVoskLoad() }
        LocalSalesLLM.shared.start(bundleDir: bundleDir) { [weak self] st in
            Task { @MainActor in self?.llmStatus = st }
        }
        GigaAMRecognizer.shared.start(bundleDir: bundleDir) { [weak self] st in
            Task { @MainActor in self?.gigaAMStatus = st }
        }
        let initVoice = s.speaker() == "clone" ? s.book.cloneBaseVoice : s.speaker()
        NeuralRussianTTS.shared.configure(bundleDir: bundleDir, initialVoice: initVoice) { [weak self] st in
            Task { @MainActor in self?.neuralTTSStatus = st }
        }
        AppleSpeechEngine.shared.requestAuthorizationIfNeeded { [weak self] _ in
            Task { @MainActor in
                self?.appleSpeechAvailable = AppleSpeechEngine.shared.isOnDeviceAvailable
            }
        }
        SemanticBrain.shared.start(bundleDir: bundleDir) { [weak self] st in
            Task { @MainActor in self?.brainStatus = st }
        }
    }

    public func refreshSnapshot() {
        guard let store else { return }
        self.book = store.book
        self.steps = store.script()
        self.lengths = store.lengths()
        self.branches = store.rules().branches()
        if selectedStepIndex >= steps.count { selectedStepIndex = 0 }
    }

    public func startVoskLoad() {
        if modelStatus == "Готово" || modelStatus == "Загрузка" { return }
        modelStatus = "Загрузка"
        let bDir = bundleDir
        modelStartupQueue.async {
            do {
                try VoskEngine.shared.loadModel(bundleDir: bDir)
                Task { @MainActor in self.modelStatus = "Готово" }
            } catch {
                Task { @MainActor in self.modelStatus = error.localizedDescription }
            }
        }
    }

    public func showToast(_ msg: String) {
        toastMessage = msg
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { toastMessage = nil }
        }
    }

    public func showError(_ msg: String) {
        errorMessage = msg
    }

    // MARK: - Audio Playback

    public func stopAudio() {
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
    }

    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.audioPlayer === player {
                self.isPlaying = false
                self.audioPlayer = nil
            }
        }
    }

    public func playRawPCM8k(_ pcm: Data) {
        stopAudio()
        guard !pcm.isEmpty else { return }
        do {
            let wav = AudioHelper.pcm8kToWav(pcm)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let p = try AVAudioPlayer(data: wav)
            p.delegate = self
            p.enableRate = true
            p.rate = Float(effectiveSettings.speed) / 100.0
            p.play()
            audioPlayer = p
            isPlaying = true
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func playClip(ids: [String]) {
        guard let store else { return }
        stopAudio()
        do {
            var clips: [Data] = []
            for id in ids where !id.isEmpty {
                clips.append(try store.clip(id: id))
            }
            let joined = AudioHelper.joinPCMClips(clips)
            playRawPCM8k(joined)
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func playLearnedClip(fileName: String) {
        guard let store, !fileName.isEmpty else { return }
        let url = store.learnedDir.appendingPathComponent(fileName)
        guard let pcm = try? Data(contentsOf: url) else {
            showError("Аудиофрагмент не найден.")
            return
        }
        playRawPCM8k(pcm)
    }

    public func togglePlaySelectedStep() {
        if isPlaying {
            stopAudio()
            return
        }
        guard selectedStepIndex < steps.count else { return }
        playClip(ids: [steps[selectedStepIndex].id])
    }

    public func loadWaveformForSelectedStep() {
        guard let store, selectedStepIndex < steps.count else { return }
        let id = steps[selectedStepIndex].id
        if let raw = try? store.clip(id: id) {
            currentWaveform = AudioHelper.waveformBars(from: raw, count: 60)
        } else {
            currentWaveform = AudioHelper.waveformBars(from: Data(), count: 60)
        }
    }

    public func selectStep(index: Int) {
        guard index >= 0 && index < steps.count else { return }
        stopAudio()
        selectedStepIndex = index
        loadWaveformForSelectedStep()
    }

    public func selectStep(id: String) {
        if let idx = steps.firstIndex(where: { $0.id == id }) {
            selectStep(index: idx)
            selectedTab = 0
        }
    }

    // MARK: - Sales Mode Quick Switcher

    public func setSalesStyle(_ newStyle: Int) {
        var s = effectiveSettings
        guard s.style != newStyle else { return }
        s.style = max(0, min(2, newStyle))
        saveSettings(s)
        resetSimulator(playAudio: false)
    }

    public func setAppleSpeechEnabled(_ enabled: Bool) {
        guard let store else { return }
        do {
            try store.setAppleSpeechEnabled(enabled)
            refreshSnapshot()
            if enabled {
                AppleSpeechEngine.shared.requestAuthorizationIfNeeded { [weak self] _ in
                    Task { @MainActor in
                        self?.appleSpeechAvailable = AppleSpeechEngine.shared.isOnDeviceAvailable
                    }
                }
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    // MARK: - Voice, Text, Own Recording, Rules & Branches

    public func selectVoice(_ id: String) {
        guard let store, !busy, !isRecordingAny else { return }
        stopAudio()
        do {
            let changed = currentSpeaker != id
            if changed {
                try store.setVoice(id)
                refreshSnapshot()
                resetSimulator(playAudio: false)
                loadWaveformForSelectedStep()
            }
            let stepID = steps[selectedStepIndex].id
            if book.own[stepID] == true {
                showToast("Для этой реплики включена своя запись. Остальные озвучит \(speakerNames[id] ?? id).")
            } else if lengths[stepID] != nil {
                playClip(ids: [stepID])
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func saveStepText(id: String, text: String, onDone: @escaping () -> Void) {
        guard let store, !busy else { return }
        stopAudio()
        busy = true
        let hasClone = hasClonedVoice
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try store.changeText(
                    id: id,
                    text: text,
                    renderTTS: { variant, phrase, emotion in
                        try SystemTTS.synthesize(variant: variant, text: phrase, emotion: emotion)
                    },
                    convertForClone: hasClone ? { stepID, raw22k in
                        if let raw22k {
                            return try VoiceCloner.convertSingleClip(raw22k, sampleRate: 22050, store: store)
                        }
                        return try VoiceCloner.convertDefaultStep(id: stepID, store: store)
                    } : nil
                )
                Task { @MainActor in
                    self.busy = false
                    self.refreshSnapshot()
                    self.resetSimulator(playAudio: false)
                    self.loadWaveformForSelectedStep()
                    self.showToast(hasClone ? "Реплика сохранена и озвучена вашим голосом." : "Реплика сохранена и озвучена.")
                    onDone()
                    if self.lengths[id] != nil {
                        self.playClip(ids: [id])
                    }
                }
            } catch {
                Task { @MainActor in
                    self.busy = false
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    public func restoreFactoryForSelectedStep() {
        guard selectedStepIndex < steps.count else { return }
        let s = steps[selectedStepIndex]
        saveStepText(id: s.id, text: s.text) {}
    }

    public func importOwnAudioFile(url: URL) {
        guard let store, !busy, selectedStepIndex < steps.count else { return }
        stopAudio()
        let stepID = steps[selectedStepIndex].id
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let decoded = try UniversalAudioDecoder.decode(url: url, targetRate: 8000, maxSeconds: 35, normalize: true)
                try store.saveOwnClip(id: stepID, pcm8k: decoded.monoPCM)
                Task { @MainActor in
                    self.busy = false
                    self.refreshSnapshot()
                    self.resetSimulator(playAudio: false)
                    self.loadWaveformForSelectedStep()
                    self.showToast("Живая запись сохранена для этой реплики.")
                }
            } catch {
                Task { @MainActor in
                    self.busy = false
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    public var isRecordingAny: Bool {
        isRecordingStep || isRecordingSim || isRecordingClone
    }

    public func toggleStepRecording() {
        if isRecordingStep {
            finishStepRecording()
            return
        }
        guard !busy && !isRecordingAny else { return }
        stopAudio()
        requestMicAndRecord(sampleRate: 8000, maxSec: 34) {
            self.isRecordingStep = true
        } onLimit: {
            self.finishStepRecording()
        }
    }

    private func finishStepRecording() {
        stopRecordTimer()
        isRecordingStep = false
        guard let store, selectedStepIndex < steps.count else {
            micRecorder.cancel()
            return
        }
        let stepID = steps[selectedStepIndex].id
        busy = true
        do {
            let pcm = try micRecorder.stopAndReadPCM(targetRate: 8000, maxSeconds: 35)
            try store.saveOwnClip(id: stepID, pcm8k: pcm)
            refreshSnapshot()
            resetSimulator(playAudio: false)
            loadWaveformForSelectedStep()
            showToast("Запись сохранена на iPhone.")
        } catch {
            showError(error.localizedDescription)
        }
        busy = false
    }

    public func saveExtraWords(id: String, words: String) {
        guard let store else { return }
        do {
            try store.updateExtraWords(id: id, words: words)
            refreshSnapshot()
            showToast("Словарь обновлён.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func updateBranch(src: String, kind: String, to: String) {
        guard let store else { return }
        do {
            try store.route(src: src, kind: kind, to: to)
            refreshSnapshot()
            resetSimulator(playAudio: false)
            showToast("Переход сохранён.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    // MARK: - Simulator (Live 494M LLM + Real-Time RAG + Live Neural TTS)

    public func setLiveLLMEnabled(_ enabled: Bool) {
        guard let store else { return }
        do {
            try store.setLiveLLMEnabled(enabled)
            refreshSnapshot()
            resetSimulator(playAudio: false)
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func playSimMessage(_ msg: SimMessage) {
        if let live = msg.livePCM8k, !live.isEmpty {
            playRawPCM8k(live)
        } else if !msg.clipIDs.isEmpty {
            playClip(ids: msg.clipIDs)
        }
    }

    public func resetSimulator(playAudio: Bool = true) {
        guard !simResponding && !isRecordingSim else { return }
        stopAudio()
        simFlow = Flow()
        simEnded = false
        simMessages = []
        sendSimulatorText("", initial: true, playAudio: playAudio)
    }

    public func sendSimulatorText(_ text: String, initial: Bool = false, playAudio: Bool = true) {
        guard let store, !simEnded, !simResponding else { return }
        simResponding = true
        stopAudio()

        let rules = store.rules()
        let flowSnapshot = simFlow
        let currentSteps = steps
        let currentLengths = lengths
        let speakerID = currentSpeaker
        let customIntro = currentSteps.first { $0.id == "hello" }?.text ?? defaultScenario[0].text
        let learnedPairs = book.learnedPairs
        let learnedNotes = book.learnedNotes
        let useLLM = book.liveLLMEnabled && LocalSalesLLM.shared.isReady
        let speedPct = effectiveSettings.speed
        let existingHistory: [ChatTurn] = simMessages.map {
            ChatTurn(role: $0.isUser ? "user" : "assistant", text: $0.text)
        }

        if !initial {
            simMessages.append(SimMessage(
                isUser: true,
                title: "Клиент",
                text: text.isEmpty ? "Не удалось распознать речь" : text
            ))
        }

        DispatchQueue.global(qos: .userInitiated).async {
            if initial {
                let (nextFlow, rawStep) = rules.next(flow: flowSnapshot, input: "")
                let resolvedStep = currentSteps.first { $0.id == rawStep.id } ?? rawStep
                let hasAudio = currentLengths[resolvedStep.id] != nil
                Task { @MainActor in
                    self.simFlow = nextFlow
                    self.simMessages.append(SimMessage(
                        isUser: false,
                        title: "НЕВА · \(resolvedStep.title)",
                        text: resolvedStep.text,
                        clipIDs: hasAudio ? [resolvedStep.id] : []
                    ))
                    self.simEnded = false
                    self.simResponding = false
                    if playAudio && hasAudio && self.selectedTab == 2 {
                        self.playClip(ids: [resolvedStep.id])
                    }
                }
                return
            }

            let decision = SalesBrainCore.decideNextTurn(
                rules: rules,
                flow: flowSnapshot,
                clientInput: text,
                history: existingHistory,
                speakerID: speakerID,
                customIntro: customIntro,
                learnedPairs: learnedPairs,
                learnedNotes: learnedNotes,
                useLLM: useLLM,
                llmGenerator: useLLM ? { prompt, maxTok, temp in
                    LocalSalesLLM.shared.generate(prompt: prompt, maxTokens: maxTok, temperature: temp)
                } : nil
            )

            // If 494M LLM generated a live custom reply, synthesize it in a warm human neural voice!
            var livePCM: Data? = nil
            var clipIDs: [String] = []
            if decision.usedLLM {
                livePCM = NeuralRussianTTS.shared.synthesizeLiveReply8k(
                    text: decision.reply,
                    emotion: decision.emotion,
                    store: store,
                    speedPercent: speedPct
                )
            } else {
                let f = decision.updatedFlow
                if !f.part.isEmpty { clipIDs.append(f.part) }
                if !f.last.isEmpty && currentLengths[f.last] != nil {
                    clipIDs.append(f.last)
                }
            }

            let ragSuffix = decision.ragExamplesUsed > 0 ? " · память +\(decision.ragExamplesUsed)" : ""
            let badgeText: String? = decision.endStatus.isEmpty
                ? (decision.usedLLM ? "494M ИИ\(ragSuffix)" : nil)
                : "Итог · \(decision.endStatus)\(decision.updatedFlow.object.isEmpty ? "" : " · \(decision.updatedFlow.object)")"

            Task { @MainActor in
                self.simFlow = decision.updatedFlow
                let msg = SimMessage(
                    isUser: false,
                    title: "НЕВА · \(decision.stepTitle)",
                    text: decision.reply,
                    clipIDs: clipIDs,
                    livePCM8k: livePCM,
                    badge: badgeText
                )
                self.simMessages.append(msg)
                self.simEnded = !decision.endStatus.isEmpty
                self.simResponding = false
                if playAudio && self.selectedTab == 2 {
                    self.playSimMessage(msg)
                }
            }
        }
    }

    public func toggleSimRecording() {
        if isRecordingSim {
            finishSimRecording()
            return
        }
        guard !busy && !simResponding && !simEnded && !isRecordingAny else { return }
        guard asrReadyForUse else {
            showError("Дождитесь загрузки распознавания речи (GigaAM / Vosk).")
            return
        }
        stopAudio()
        requestMicAndRecord(sampleRate: 8000, maxSec: 12) {
            self.isRecordingSim = true
        } onLimit: {
            self.finishSimRecording()
        }
    }

    private func finishSimRecording() {
        stopRecordTimer()
        isRecordingSim = false
        guard let store else {
            micRecorder.cancel()
            return
        }
        let bDir = bundleDir
        let useApple = book.appleSpeechEnabled
        simResponding = true
        do {
            let pcm = try micRecorder.stopAndReadPCM(targetRate: 8000, maxSeconds: 30)
            try store.validateAudible(pcm)
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let recognized = try AppleSpeechEngine.shared.recognizeHybridOffline(
                        pcm8k: pcm,
                        bundleDir: bDir,
                        useAppleSpeech: useApple
                    )
                    Task { @MainActor in
                        self.simResponding = false
                        self.sendSimulatorText(recognized, initial: false, playAudio: true)
                    }
                } catch {
                    Task { @MainActor in
                        self.simResponding = false
                        self.showError(error.localizedDescription)
                    }
                }
            }
        } catch {
            simResponding = false
            showError(error.localizedDescription)
        }
    }

    private func requestMicAndRecord(sampleRate: Double, maxSec: Int, onStart: @escaping () -> Void, onLimit: @escaping () -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.showError("Нет доступа к микрофону. Разрешите микрофон в настройках iPhone.")
                    return
                }
                do {
                    try self.micRecorder.start(sampleRate: sampleRate)
                    self.recordElapsed = 0
                    self.liveWaveBars = Array(repeating: 0.12, count: 40)
                    onStart()
                    let startedAt = Date()
                    self.recordTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                        Task { @MainActor in
                            guard let self else { return }
                            let elapsed = Date().timeIntervalSince(startedAt)
                            self.recordElapsed = Int(elapsed)
                            let lvl = self.micRecorder.currentPower()
                            self.liveWaveBars.removeFirst()
                            self.liveWaveBars.append(lvl)
                            if elapsed >= Double(maxSec) {
                                onLimit()
                            }
                        }
                    }
                } catch {
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    private func stopRecordTimer() {
        recordTimer?.invalidate()
        recordTimer = nil
    }

    // MARK: - Contacts, Leads, Excel Import/Export

    public func importExcel(url: URL) {
        guard let store, !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let res = try store.importExcel(data: data)
                Task { @MainActor in
                    self.busy = false
                    self.refreshSnapshot()
                    self.lastImportResult = res
                }
            } catch {
                Task { @MainActor in
                    self.busy = false
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    public func exportExcel(kind: String) {
        guard let store else { return }
        let fileName: String
        let data: Data
        switch kind {
        case "template":
            fileName = "НЕВА — шаблон.xlsx"
            data = store.workbook(template: true)
        case "leads":
            fileName = "НЕВА — заинтересованные.xlsx"
            data = store.leadFile()
        default:
            fileName = "НЕВА — отчёт.xlsx"
            data = store.workbook(template: false)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            shareItem = ShareItem(url: url)
        } catch {
            showError("Не удалось создать файл Excel.")
        }
    }

    public func manageLead(phone: String, memo: String, handled: Bool) {
        guard let store else { return }
        do {
            try store.manageLead(phone: phone, memo: memo, handled: handled)
            refreshSnapshot()
            showToast("Заявка обновлена.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func blockPerson(phone: String) {
        guard let store else { return }
        do {
            try store.blockPerson(phone: phone)
            refreshSnapshot()
            showToast("Номер добавлен в стоп-лист.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func clearAllContacts() {
        guard let store else { return }
        do {
            try store.clearPeopleAndJournal()
            refreshSnapshot()
            showToast("Заявки и журнал очищены.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func saveSettings(_ settings: Settings) {
        guard let store else { return }
        do {
            try store.updateSettings(settings)
            refreshSnapshot()
            showToast("Настройки сохранены.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    // MARK: - Personal Manager (Wideband OpenVoice V2 Cloning + Multi-Call Learning)

    public func cloneVoice(fromFiles urls: [URL]) {
        guard !urls.isEmpty, !cloning, !busy else { return }
        cloning = true
        cloneStatus = "Читаю аудиофайлы (\(urls.count)) и очищаю тишину…"
        let base = cloneBaseVoice
        let tau = cloneTau
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                var combined22k = Data()
                for (i, u) in urls.enumerated() {
                    Task { @MainActor in
                        self.cloneStatus = "Декодирую файл \(i + 1) из \(urls.count): \(u.lastPathComponent)…"
                    }
                    let dec = try UniversalAudioDecoder.decode(url: u, targetRate: 22050, maxSeconds: 300, normalize: true)
                    let clean = UniversalAudioDecoder.extractCleanSpeechSegment(from: dec.monoPCM, maxOutputSeconds: 20.0)
                    combined22k.append(clean)
                    if combined22k.count >= 22050 * 2 * 30 { break }
                }
                Task { @MainActor in
                    self.runVoiceClone(pcm22k: combined22k, baseVoice: base, tau: tau)
                }
            } catch {
                Task { @MainActor in
                    self.cloning = false
                    self.cloneStatus = error.localizedDescription
                }
            }
        }
    }

    public func cloneVoiceFromLearnedCall(_ call: LearnedCall) {
        guard let store, !cloning, !busy else { return }
        guard !call.managerAudioFile.isEmpty else {
            showError("В этом звонке не удалось выделить чистую дорожку менеджера.")
            return
        }
        let url = store.learnedDir.appendingPathComponent(call.managerAudioFile)
        guard let pcm22k = try? Data(contentsOf: url), pcm22k.count >= 22050 * 2 * 4 else {
            showError("Запись голоса менеджера слишком короткая для клонирования (нужно от 4 секунд речи).")
            return
        }
        cloning = true
        runVoiceClone(pcm22k: pcm22k, baseVoice: cloneBaseVoice, tau: cloneTau)
    }

    public func toggleCloneRecording() {
        if isRecordingClone {
            stopRecordTimer()
            isRecordingClone = false
            do {
                let pcm22k = try micRecorder.stopAndReadPCM(targetRate: 22050, maxSeconds: 35)
                cloning = true
                runVoiceClone(pcm22k: pcm22k, baseVoice: cloneBaseVoice, tau: cloneTau)
            } catch {
                cloneStatus = error.localizedDescription
            }
            return
        }
        guard !cloning && !busy && !isRecordingAny else { return }
        stopAudio()
        requestMicAndRecord(sampleRate: 22050, maxSec: 30) {
            self.isRecordingClone = true
            self.cloneStatus = "Говорите живым голосом 10–25 секунд без фоновой музыки…"
        } onLimit: {
            self.toggleCloneRecording()
        }
    }

    private func runVoiceClone(pcm22k: Data, baseVoice: String, tau: Double) {
        guard let store else {
            cloning = false
            return
        }
        let started = Date()
        cloneStatus = "Извлекаю вектор голоса и переношу тембр (HD 22 кГц)… Оставьте окно открытым."
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let folder = try VoiceCloner.cloneVoice(
                    referencePCM22k: pcm22k,
                    baseVoice: baseVoice,
                    tau: tau,
                    store: store
                ) { cur, total in
                    let sec = Int(Date().timeIntervalSince(started))
                    Task { @MainActor in
                        self.cloneStatus = "Озвучиваю реплику \(cur) из \(total) · \(formatClock(sec)). Не сворачивайте приложение."
                    }
                }
                Task { @MainActor in
                    do {
                        try store.installClonedVoice(folderName: folder, baseVoice: baseVoice, tau: tau)
                        self.cloning = false
                        self.refreshSnapshot()
                        self.resetSimulator(playAudio: false)
                        self.loadWaveformForSelectedStep()
                        self.cloneStatus = "Голос готов! Прослушайте приветствие в разделе «Сценарий». Все правки текста теперь тоже озвучиваются вашим голосом."
                        self.showToast("Ваш голос создан и активирован!")
                    } catch {
                        self.cloning = false
                        self.cloneStatus = error.localizedDescription
                    }
                }
            } catch {
                Task { @MainActor in
                    self.cloning = false
                    self.cloneStatus = error.localizedDescription
                }
            }
        }
    }

    public func deleteClonedVoice() {
        guard let store else { return }
        do {
            try store.deleteClone()
            refreshSnapshot()
            loadWaveformForSelectedStep()
            cloneStatus = "Клонированный голос удалён."
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func analyzeCalls(urls: [URL]) {
        guard let store, !urls.isEmpty, !analyzing, !busy else { return }
        guard asrReadyForUse else {
            showError("Дождитесь загрузки распознавания речи (GigaAM / Vosk).")
            return
        }
        analyzing = true
        let useApple = book.appleSpeechEnabled
        analysisStatus = "Начинаю разбор \(urls.count) файлов (звонки и голосовые)…"

        DispatchQueue.global(qos: .userInitiated).async {
            var totalPairs = 0
            var totalNotes = 0
            var processed = 0
            var lastSummary = ""
            var lastErr: String?

            for (idx, u) in urls.enumerated() {
                do {
                    let output = try CallLearningAnalyzer.analyzeCall(
                        url: u,
                        store: store,
                        useAppleSpeech: useApple
                    ) { status in
                        Task { @MainActor in
                            self.analysisStatus = "[\(idx + 1)/\(urls.count)] \(status)"
                        }
                    }
                    try store.addLearnedCall(output.call, newPairs: output.pairs)
                    if let note = output.note {
                        try store.addLearnedNote(note)
                        totalNotes += 1
                    }
                    totalPairs += output.pairs.count
                    processed += 1
                    lastSummary = output.summary
                } catch {
                    lastErr = "\(u.lastPathComponent): \(error.localizedDescription)"
                }
            }

            Task { @MainActor in
                self.analyzing = false
                self.refreshSnapshot()
                if processed > 0 {
                    self.analysisStatus = urls.count == 1
                        ? lastSummary
                        : "Изучено в моменте: \(processed) из \(urls.count) файлов. Связок: \(totalPairs), голосовых заметок для 494M ИИ: \(totalNotes)."
                    self.showToast("ИИ обучился в моменте! Новых знаний: \(totalPairs + totalNotes).")
                } else if let e = lastErr {
                    self.analysisStatus = e
                    self.showError(e)
                }
            }
        }
    }

    public func deleteLearnedNote(_ note: LearnedNote) {
        guard let store else { return }
        try? store.deleteLearnedNote(id: note.id)
        refreshSnapshot()
    }

    public func cloneVoiceFromLearnedNote(_ note: LearnedNote) {
        guard let store, !cloning, !busy else { return }
        guard !note.audioFile.isEmpty else {
            showError("В этом голосовом файле нет чистой речи для клонирования.")
            return
        }
        let url = store.learnedDir.appendingPathComponent(note.audioFile)
        guard let pcm22k = try? Data(contentsOf: url), pcm22k.count >= 22050 * 2 * 4 else {
            showError("Нужно минимум 4 секунды чистой речи для клонирования.")
            return
        }
        cloning = true
        runVoiceClone(pcm22k: pcm22k, baseVoice: cloneBaseVoice, tau: cloneTau)
    }

    public func applyCallStyleAndTempo(_ call: LearnedCall) {
        var s = effectiveSettings
        s.speed = call.recommendedSpeed
        s.style = call.detectedStyle
        saveSettings(s)
        resetSimulator(playAudio: false)
        showToast("Применены темп \(call.recommendedSpeed)% и стиль речи из звонка.")
    }

    public func applyLearnedPairRealAudio(_ pair: LearnedPair) {
        guard let store else { return }
        guard !pair.audioClipName.isEmpty,
              let pcm = try? Data(contentsOf: store.learnedDir.appendingPathComponent(pair.audioClipName)) else {
            showError("Живой аудиофрагмент недоступен для этой пары — примените текст.")
            return
        }
        do {
            try store.saveOwnClip(id: pair.stepID, pcm8k: pcm)
            try store.markPairApplied(id: pair.id)
            refreshSnapshot()
            resetSimulator(playAudio: false)
            showToast("Ваш живой голос из звонка поставлен на «\(findStep(pair.stepID)?.title ?? pair.stepID)»!")
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func applyLearnedPairText(_ pair: LearnedPair) {
        saveStepText(id: pair.stepID, text: pair.managerReply) { [weak self] in
            guard let self, let store = self.store else { return }
            try? store.markPairApplied(id: pair.id)
            self.refreshSnapshot()
        }
    }

    public func deleteLearnedCall(_ call: LearnedCall) {
        guard let store else { return }
        try? store.deleteLearnedCall(id: call.id)
        refreshSnapshot()
    }

    public func deleteLearnedPair(_ pair: LearnedPair) {
        guard let store else { return }
        try? store.deleteLearnedPair(id: pair.id)
        refreshSnapshot()
    }

    // MARK: - SIP Operations, Persistent Keychain Storage & Calling

    public func persistSIPCredentials(showNotification: Bool = false) {
        let acct = SavedSIPAccount(
            login: sipLogin.trimmingCharacters(in: .whitespacesAndNewlines),
            server: sipServer.trimmingCharacters(in: .whitespacesAndNewlines),
            password: sipPassword,
            port: sipPort.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "5060" : sipPort.trimmingCharacters(in: .whitespacesAndNewlines),
            prefix: sipPrefix,
            timeout: sipTimeout,
            testPhone: testPhone
        )
        SIPCredentialStore.save(acct, dataDir: store?.dataDir)
        sipSaved = acct.isConfigured
        if showNotification {
            showToast("Учётная запись SIP сохранена в Keychain iPhone.")
        }
    }

    public func clearSIPCredentials() {
        SIPCredentialStore.clear(dataDir: store?.dataDir)
        sipLogin = ""
        sipServer = ""
        sipPassword = ""
        sipPort = "5060"
        sipPrefix = "7"
        sipTimeout = 30
        testPhone = ""
        sipVerified = false
        sipSaved = false
        warmPool.closeAll()
        showToast("Учётная запись SIP очищена.")
    }

    private func buildSIPConfig() -> SIPConfig {
        SIPConfig(
            server: sipServer,
            login: sipLogin,
            password: sipPassword,
            prefix: sipPrefix,
            port: Int(sipPort) ?? 5060,
            timeout: sipTimeout
        )
    }

    public func checkSIP() {
        persistSIPCredentials()
        startSIPOperation(kind: "check", phone: "", script: "hello", city: "", basis: "", introOnly: false)
    }

    public func startTestCall(phone: String, script: String, city: String, introOnly: Bool) {
        persistSIPCredentials()
        startSIPOperation(kind: "test", phone: phone, script: script, city: city, basis: "", introOnly: introOnly)
    }

    public func startClientCall(person: Person, script: String, city: String, basis: String) {
        persistSIPCredentials()
        startSIPOperation(kind: "call", phone: person.phone, script: script, city: city, basis: basis, introOnly: false)
    }

    private func startSIPOperation(kind: String, phone rawPhone: String, script: String, city: String, basis: String, introOnly: Bool) {
        guard let store else { return }
        guard !activity.active else {
            showError("Сначала завершите текущую операцию.")
            return
        }
        stopAudio()
        cancelNextCard()

        var cfg = buildSIPConfig()
        do {
            try cfg.validate()
        } catch {
            showError(error.localizedDescription)
            return
        }

        let normalizedPhone = normalizePhone(rawPhone)
        var clips: [String: Data] = [:]

        if kind != "check" {
            if normalizedPhone.isEmpty || book.excluded[normalizedPhone] == true {
                showError("Недопустимый номер или номер в стоп-листе.")
                return
            }
            if kind != "test" || !introOnly {
                if modelStatus != "Готово" {
                    showError(modelStatus == "Загрузка" ? "Дождитесь загрузки распознавания речи." : "Распознавание речи недоступно.")
                    return
                }
            }
            if kind == "call" {
                guard let idx = store.findPersonIndex(phone: normalizedPhone) else {
                    showError("Заявка не найдена.")
                    return
                }
                let p = store.book.people[idx]
                if p.status == "Отказ" || p.status == "Нужен звонок" || p.status == "Не звонить" || basis.trimmingCharacters(in: .whitespaces).count < 4 {
                    showError("Выберите доступную заявку и укажите источник согласия.")
                    return
                }
            } else if store.findPersonIndex(phone: normalizedPhone) != nil {
                showError("Для теста используйте свой номер вне базы заявок.")
                return
            }

            if kind == "test" && introOnly {
                guard let lineClip = try? store.clip(id: "line") else {
                    showError("Нет звука для проверки линии.")
                    return
                }
                clips["hello"] = lineClip
            } else {
                let speed = effectiveSettings.speed
                for s in defaultScenario where s.id != "line" {
                    guard let b = try? store.clip(id: s.id), b.count >= 3200, b.count <= 560000, b.count % 2 == 0 else {
                        showError("Откройте «\(s.title)» и восстановите озвучку.")
                        return
                    }
                    clips[s.id] = tempoPCM(b, percent: speed)
                }
                if clips.count > 1, let startClip = clips[scriptID(script)] {
                    clips["hello"] = startClip
                }
            }

            if kind == "call", let idx = store.findPersonIndex(phone: normalizedPhone) {
                store.book.people[idx].script = scriptID(script)
                store.book.people[idx].city = short(city, 80)
                store.book.people[idx].basis = short(basis, 250)
                store.book.people[idx].status = "Вызов"
                store.book.people[idx].date = timestampNow()
                store.book.people[idx].detail = ""
                store.book.people[idx].object = ""
                do { try store.save() } catch {
                    showError(error.localizedDescription)
                    return
                }
                refreshSnapshot()
            }
        }

        let cancel = CancelToken()
        activeCancel = cancel
        let started = Date()
        activity = ActivityState(
            active: true,
            kind: kind,
            number: normalizedPhone,
            phase: "Регистрация SIP",
            result: "",
            trace: [],
            seconds: 0,
            started: started
        )
        showActivitySheet = true

        activityTimer?.invalidate()
        activityTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.activity.active else { return }
                self.activity.seconds = Int(Date().timeIntervalSince(started))
            }
        }

        var rules = store.rules()
        rules.city = city
        rules.script = scriptID(script)
        let bDir = bundleDir
        let useApple = book.appleSpeechEnabled
        let useLiveLLM = book.liveLLMEnabled && LocalSalesLLM.shared.isReady && !(kind == "test" && introOnly)
        let speakerID = currentSpeaker
        let openingStepID = scriptID(script)
        let openingText = steps.first { $0.id == openingStepID }?.text ?? steps.first?.text ?? defaultScenario[0].text
        let learnedPairs = book.learnedPairs
        let learnedNotes = book.learnedNotes
        let speedPct = effectiveSettings.speed
        let capturedCfg = cfg
        let capturedClips = clips
        let pool = warmPool

        let liveCallResponder: ((Flow, String, [ChatTurn]) -> (SalesLLMDecision, Data)?)? = useLiveLLM ? { curFlow, heard, hist in
            let decision = SalesBrainCore.decideNextTurn(
                rules: rules,
                flow: curFlow,
                clientInput: heard,
                history: hist,
                speakerID: speakerID,
                customIntro: openingText,
                learnedPairs: learnedPairs,
                learnedNotes: learnedNotes,
                useLLM: true,
                llmGenerator: { prompt, maxTok, temp in
                    LocalSalesLLM.shared.generate(prompt: prompt, maxTokens: maxTok, temperature: temp)
                }
            )
            // If LLM produced a live reply, synthesize via on-device Piper VITS Neural TTS (or cloned voice)
            if decision.usedLLM,
               let pcm = NeuralRussianTTS.shared.synthesizeLiveReply8k(
                text: decision.reply,
                emotion: decision.emotion,
                store: store,
                speedPercent: speedPct
               ) {
                return (decision, pcm)
            }
            // Otherwise let RTPSession play the crisp pre-synthesized clip
            return nil
        } : nil

        DispatchQueue.global(qos: .userInitiated).async {
            var path: [String] = []
            let blockTitle = findStep("block")?.title ?? "Больше не звонить"

            func logEvent(_ phase: String, _ line: String) {
                if phase == "Говорит бот" && !line.isEmpty {
                    path.append(line)
                }
                let sec = Int(Date().timeIntervalSince(started))
                let formatted = line.isEmpty ? nil : String(format: "%02d:%02d  %@ · %@", sec / 60, sec % 60, phase, line)
                Task { @MainActor in
                    self.activity.phase = phase
                    if let formatted { self.activity.trace.append(formatted) }
                    if kind == "call" && phase == "Говорит бот" && line == blockTitle {
                        try? store.blockPerson(phone: normalizedPhone)
                        self.refreshSnapshot()
                    }
                }
            }

            var conn = pool.take(matching: capturedCfg)
            let reused = conn != nil
            var outcome = CallOutcome()

            if conn == nil {
                do {
                    conn = try SIPConnection(config: capturedCfg, cancel: cancel)
                } catch {
                    outcome = CallOutcome(status: "Ошибка", detail: error.localizedDescription)
                }
            } else {
                logEvent("Быстрый старт", "Используется действующая регистрация SIP")
            }

            if let activeConn = conn {
                if !reused {
                    logEvent("Регистрация", "REGISTER · SIP 200 · линия принята")
                }
                if kind == "check" {
                    logEvent("Проверка", "Номер не набирался. Для пробного звонка укажите свой телефон в разделе «Связь».")
                    outcome.status = "Регистрация успешна"
                } else if !cancel.isCancelled {
                    outcome = activeConn.call(
                        number: normalizedPhone,
                        clips: capturedClips,
                        rules: rules,
                        cancel: cancel,
                        decoderFactory: CallRunner.makeVoskDecoderFactory(bundleDir: bDir, useAppleSpeech: useApple),
                        semanticMatch: { t, ex in SemanticBrain.shared.matchQuestion(t, extra: ex) },
                        liveResponder: liveCallResponder,
                        openingText: openingText,
                        event: logEvent
                    )
                }
                logEvent("Завершение", "")

                let keepWarm = !cancel.isCancelled && !reused
                    && Date().timeIntervalSince(started) < 45
                    && (kind == "check"
                        || outcome.status == "Приветствие передано"
                        || outcome.status == "Нужен звонок"
                        || outcome.status == "Отказ"
                        || outcome.status == "Завершён клиентом")
                if keepWarm {
                    pool.store(activeConn, config: capturedCfg)
                } else {
                    activeConn.close()
                }
            }

            if cancel.isCancelled && outcome.status != "Не звонить" && outcome.status != "Нужен звонок" && outcome.status != "Отказ" {
                outcome = CallOutcome(status: "Остановлен")
            }

            let elapsed = Int(Date().timeIntervalSince(started))
            let finalOutcome = outcome
            let finalPath = path

            Task { @MainActor in
                self.activityTimer?.invalidate()
                self.activityTimer = nil
                self.activeCancel = nil

                var s = self.activity
                s.active = false
                s.seconds = elapsed
                s.phase = "Завершено"
                s.result = finalOutcome.detail.isEmpty
                    ? finalOutcome.status
                    : "\(finalOutcome.status) · \(finalOutcome.detail)"
                self.activity = s

                if kind == "check" {
                    self.sipVerified = (finalOutcome.status == "Регистрация успешна")
                }

                if kind == "call", let idx = store.findPersonIndex(phone: normalizedPhone) {
                    store.book.people[idx].status = store.book.excluded[normalizedPhone] == true ? "Не звонить" : finalOutcome.status
                    store.book.people[idx].object = finalOutcome.object
                    store.book.people[idx].detail = finalOutcome.detail

                    var voiceLabel = speakerNames[store.speaker()] ?? store.speaker()
                    if defaultScenario.contains(where: { store.book.own[$0.id] == true }) {
                        voiceLabel += " + запись"
                    }
                    let entry = Entry(
                        person: store.book.people[idx],
                        duration: elapsed,
                        voice: voiceLabel,
                        path: finalPath
                    )
                    store.book.journal.append(entry)
                    try? store.save()
                    self.refreshSnapshot()

                    let nextDelay = self.effectiveSettings.next
                    if nextDelay > 0
                        && !s.result.contains("Ошибка")
                        && !s.result.contains("Запрещено")
                        && !s.result.contains("Остановлен") {
                        self.scheduleNextCard(afterPhone: normalizedPhone, delay: nextDelay)
                    }
                }
            }
        }
    }

    public func stopActivity() {
        guard let activeCancel, activity.active else { return }
        activity.phase = "Завершение"
        activeCancel.cancel()
    }

    private func scheduleNextCard(afterPhone: String, delay: Int) {
        guard let idx = book.people.firstIndex(where: { $0.phone == afterPhone }) else { return }
        let ordered = Array(book.people.dropFirst(idx + 1)) + Array(book.people.prefix(idx))
        guard let candidate = ordered.first(where: { $0.status == "Новая" }) else { return }
        nextCardTarget = candidate
        nextCardSeconds = delay
        nextCardTimer?.invalidate()
        nextCardTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if !self.showActivitySheet {
                    self.cancelNextCard()
                    return
                }
                self.nextCardSeconds -= 1
                if self.nextCardSeconds <= 0 {
                    let target = self.nextCardTarget
                    self.cancelNextCard()
                    self.showActivitySheet = false
                    self.pendingCallPerson = target
                }
            }
        }
    }

    public func cancelNextCard() {
        nextCardTimer?.invalidate()
        nextCardTimer = nil
        nextCardSeconds = 0
        nextCardTarget = nil
    }

    public func shutdownWarmPool() {
        warmPool.closeAll()
    }
}
