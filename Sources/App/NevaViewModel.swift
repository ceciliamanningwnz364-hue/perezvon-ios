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
    public let badge: String?
}

@MainActor
public final class NevaViewModel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published public var store: BookStore?
    @Published public var startupError: String?

    @Published public var book: Book = Book()
    @Published public var steps: [Step] = defaultScenario
    @Published public var lengths: [String: Double] = [:]
    @Published public var branches: [String: [String: String]] = [:]

    @Published public var modelStatus: String = "Загрузка"
    @Published public var brainStatus: Int = 0 // 0=idle, 1=loading, 2=ready, -1=failed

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

    // SIP credentials (memory only — never saved to disk)
    @Published public var sipLogin: String = ""
    @Published public var sipServer: String = ""
    @Published public var sipPassword: String = ""
    @Published public var sipPort: String = "5060"
    @Published public var sipPrefix: String = "7"
    @Published public var sipTimeout: Int = 30
    @Published public var testPhone: String = ""
    @Published public var sipVerified: Bool = false

    // Live Call / SIP Activity
    @Published public var activity: ActivityState = ActivityState()
    @Published public var showActivitySheet: Bool = false
    @Published public var nextCardSeconds: Int = 0
    @Published public var nextCardTarget: Person?
    @Published public var pendingCallPerson: Person?

    // Personal manager (voice clone + call analyzer)
    @Published public var cloneStatus: String = ""
    @Published public var cloning: Bool = false
    @Published public var analysisStatus: String = ""
    @Published public var analysisTranscript: String = ""
    @Published public var analysisReady: Bool = false
    @Published public var recommendedRate: Int = 100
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
            refreshSnapshot()
            loadWaveformForSelectedStep()
            startVoskLoad()
            SemanticBrain.shared.start(bundleDir: bundleDir) { [weak self] st in
                Task { @MainActor in self?.brainStatus = st }
            }
            if simMessages.isEmpty {
                resetSimulator(playAudio: false)
            }
        } catch {
            self.startupError = error.localizedDescription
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
        if modelStatus == "Готово" { return }
        modelStatus = "Загрузка"
        let bDir = bundleDir
        DispatchQueue.global(qos: .userInitiated).async {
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

    public func playClip(ids: [String]) {
        guard let store else { return }
        stopAudio()
        do {
            var clips: [Data] = []
            for id in ids where !id.isEmpty {
                clips.append(try store.clip(id: id))
            }
            let joined = AudioHelper.joinPCMClips(clips)
            guard !joined.isEmpty else { return }
            let wav = AudioHelper.pcm8kToWav(joined)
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
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try store.changeText(id: id, text: text) { variant, phrase in
                    try SystemTTS.synthesize(variant: variant, text: phrase)
                }
                Task { @MainActor in
                    self.busy = false
                    self.refreshSnapshot()
                    self.resetSimulator(playAudio: false)
                    self.loadWaveformForSelectedStep()
                    self.showToast("Реплика сохранена для всех трёх голосов.")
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
                let pcm = try AudioHelper.readAudioFile(url: url, targetRate: 8000, maxSeconds: 30, normalize: true)
                try store.saveOwnClip(id: stepID, pcm8k: pcm)
                Task { @MainActor in
                    self.busy = false
                    self.refreshSnapshot()
                    self.resetSimulator(playAudio: false)
                    self.loadWaveformForSelectedStep()
                    self.showToast("Запись сохранена на iPhone.")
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
        requestMicAndRecord(sampleRate: 8000, maxSec: 29) {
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
            let pcm = try micRecorder.stopAndReadPCM(targetRate: 8000, maxSeconds: 30)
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

    // MARK: - Simulator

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

        DispatchQueue.global(qos: .userInitiated).async {
            let (nextFlow, rawStep) = rules.next(flow: flowSnapshot, input: text) { t, ex in
                SemanticBrain.shared.matchQuestion(t, extra: ex)
            }
            var resolvedStep = currentSteps.first { $0.id == rawStep.id } ?? rawStep
            var clipIDs: [String] = []
            if !nextFlow.part.isEmpty {
                if let partStep = currentSteps.first(where: { $0.id == nextFlow.part }) {
                    resolvedStep.text = partStep.text + " " + resolvedStep.text
                }
                clipIDs.append(nextFlow.part)
            }
            clipIDs.append(resolvedStep.id)
            let hasAudio = currentLengths[resolvedStep.id] != nil

            Task { @MainActor in
                self.simFlow = nextFlow
                if !initial {
                    self.simMessages.append(SimMessage(
                        isUser: true,
                        title: "Клиент",
                        text: text.isEmpty ? "Не удалось распознать речь" : text,
                        clipIDs: [],
                        badge: nil
                    ))
                }
                let endBadge: String? = resolvedStep.end.isEmpty
                    ? nil
                    : "Итог · \(resolvedStep.end)\(nextFlow.object.isEmpty ? "" : " · \(nextFlow.object)")"
                self.simMessages.append(SimMessage(
                    isUser: false,
                    title: "НЕВА · \(resolvedStep.title)",
                    text: resolvedStep.text,
                    clipIDs: hasAudio ? clipIDs : [],
                    badge: endBadge
                ))
                self.simEnded = !resolvedStep.end.isEmpty
                self.simResponding = false
                if playAudio && hasAudio && self.selectedTab == 2 {
                    self.playClip(ids: clipIDs)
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
        guard modelStatus == "Готово" else {
            showError(modelStatus == "Загрузка" ? "Дождитесь загрузки распознавания речи." : "Распознавание речи недоступно.")
            return
        }
        stopAudio()
        requestMicAndRecord(sampleRate: 8000, maxSec: 9) {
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
        simResponding = true
        do {
            let pcm = try micRecorder.stopAndReadPCM(targetRate: 8000, maxSeconds: 30)
            try store.validateAudible(pcm)
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let recognized = try VoskEngine.shared.recognizePCM8k(pcm, bundleDir: bDir)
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

    // MARK: - Personal Manager (OpenVoice V2 Cloning & Call Recording Analyzer)

    public func cloneVoice(fromFile url: URL) {
        guard !cloning && !busy else { return }
        cloning = true
        cloneStatus = "Читаю запись голоса…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let pcm22k = try AudioHelper.readAudioFile(url: url, targetRate: 22050, maxSeconds: 30, normalize: true)
                Task { @MainActor in
                    self.runVoiceClone(pcm22k: pcm22k)
                }
            } catch {
                Task { @MainActor in
                    self.cloning = false
                    self.cloneStatus = error.localizedDescription
                }
            }
        }
    }

    public func toggleCloneRecording() {
        if isRecordingClone {
            stopRecordTimer()
            isRecordingClone = false
            do {
                let pcm22k = try micRecorder.stopAndReadPCM(targetRate: 22050, maxSeconds: 30)
                cloning = true
                runVoiceClone(pcm22k: pcm22k)
            } catch {
                cloneStatus = error.localizedDescription
            }
            return
        }
        guard !cloning && !busy && !isRecordingAny else { return }
        stopAudio()
        requestMicAndRecord(sampleRate: 22050, maxSec: 29) {
            self.isRecordingClone = true
            self.cloneStatus = "Говорите ровно 5–30 секунд без фоновой музыки…"
        } onLimit: {
            self.toggleCloneRecording()
        }
    }

    private func runVoiceClone(pcm22k: Data) {
        guard let store else {
            cloning = false
            return
        }
        let started = Date()
        cloneStatus = "Готовлю реплики на iPhone… Оставьте окно открытым."
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let folder = try VoiceCloner.cloneVoice(referencePCM22k: pcm22k, store: store) { cur, total in
                    let sec = Int(Date().timeIntervalSince(started))
                    Task { @MainActor in
                        self.cloneStatus = "Готовлю реплику \(cur) из \(total) · \(formatClock(sec)). Оставьте окно открытым."
                    }
                }
                Task { @MainActor in
                    do {
                        try store.installClonedVoice(folderName: folder)
                        self.cloning = false
                        self.refreshSnapshot()
                        self.resetSimulator(playAudio: false)
                        self.loadWaveformForSelectedStep()
                        self.cloneStatus = "Голос готов. Прослушайте приветствие в разделе «Сценарий». Собственные записи имеют приоритет."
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
            cloneStatus = "Копии удалены."
        } catch {
            showError(error.localizedDescription)
        }
    }

    public func analyzeRecording(url: URL) {
        guard let store, !analyzing, !busy else { return }
        guard modelStatus == "Готово" else {
            showError("Дождитесь загрузки распознавания речи.")
            return
        }
        analyzing = true
        analysisReady = false
        analysisStatus = "Декодирую запись…"
        let rules = store.rules()
        let bDir = bundleDir

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let bytes = try AudioHelper.readAudioFile(url: url, targetRate: 8000, maxSeconds: 600, normalize: true)
                var chunks: [String] = []
                var topics = Set<String>()
                let chunkSize = 400_000
                var offset = 0
                while offset < bytes.count {
                    let pct = Int(Double(offset) / Double(max(1, bytes.count)) * 100.0)
                    Task { @MainActor in self.analysisStatus = "Разбираю речь · \(pct) %" }
                    let end = min(bytes.count, offset + chunkSize)
                    if end - offset < 4000 { break }
                    let slice = bytes.subdata(in: offset..<end)
                    let text = try VoskEngine.shared.recognizePCM8k(slice, bundleDir: bDir)
                    if !text.isEmpty {
                        chunks.append(text)
                        let (_, st) = rules.next(flow: Flow(last: "hello"), input: text) { t, ex in
                            SemanticBrain.shared.matchQuestion(t, extra: ex)
                        }
                        if !st.title.isEmpty { topics.insert(st.title) }
                    }
                    offset = end
                }
                guard !chunks.isEmpty else {
                    throw NevaError("Не удалось распознать речь.")
                }
                let fullText = chunks.joined(separator: " ")
                let wordCount = fullText.split(whereSeparator: \.isWhitespace).count
                let rate = Int((Double(wordCount) * 60.0 * 16000.0 / Double(max(1, bytes.count))).rounded())
                let keywordPicks: [(String, String)] = [
                    ("price", "дорог"), ("other", "уже есть"), ("later", "занят"),
                    ("block", "не звон"), ("priceinfo", "сколько"), ("camera", "камер"),
                    ("button", "кнопк"), ("panel", "сигнализац"),
                ]
                for (id, kw) in keywordPicks where fullText.contains(kw) {
                    if let t = findStep(id)?.title { topics.insert(t) }
                }
                let recRate = max(90, min(110, Int((100.0 * Double(rate) / 140.0).rounded())))
                let summary = "Около \(rate) слов/мин с паузами. Темп для пробы \(recRate) %. Темы и реакции — \(topics.sorted().joined(separator: ", "))."
                Task { @MainActor in
                    self.analyzing = false
                    self.recommendedRate = recRate
                    self.analysisTranscript = fullText
                    self.analysisStatus = summary
                    self.analysisReady = true
                }
            } catch {
                Task { @MainActor in
                    self.analyzing = false
                    self.analysisStatus = error.localizedDescription
                }
            }
        }
    }

    public func learnExample(topicID: String, phrase: String) {
        guard store != nil else { return }
        let cleaned = phrase.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: " ")
        guard cleaned.count >= 4 else {
            showError("Выделите фразу в расшифровке или введите вопрос (от 4 символов).")
            return
        }
        let existing = book.extra[topicID] ?? ""
        let combined = [existing, cleaned].filter { !$0.isEmpty }.joined(separator: ", ")
        saveExtraWords(id: topicID, words: combined)
    }

    public func applyRecommendedTempo() {
        var s = effectiveSettings
        s.speed = recommendedRate
        saveSettings(s)
    }

    // MARK: - SIP Operations & Calling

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
        startSIPOperation(kind: "check", phone: "", script: "hello", city: "", basis: "", introOnly: false)
    }

    public func startTestCall(phone: String, script: String, city: String, introOnly: Bool) {
        startSIPOperation(kind: "test", phone: phone, script: script, city: city, basis: "", introOnly: introOnly)
    }

    public func startClientCall(person: Person, script: String, city: String, basis: String) {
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
                    guard let b = try? store.clip(id: s.id), b.count >= 4000, b.count <= 480000, b.count % 2 == 0 else {
                        showError("Откройте «\(s.title)» и восстановите исходную озвучку.")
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
        let capturedCfg = cfg
        let capturedClips = clips
        let pool = warmPool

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
                        decoderFactory: CallRunner.makeVoskDecoderFactory(bundleDir: bDir),
                        semanticMatch: { t, ex in SemanticBrain.shared.matchQuestion(t, extra: ex) },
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
