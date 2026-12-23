import SwiftUI
import UniformTypeIdentifiers

struct ScenarioView: View {
    @ObservedObject var vm: NevaViewModel
    @State private var showStepsDrawer = false
    @State private var showEditText = false
    @State private var showEditIntroSheet = false
    @State private var showOwnTools = false
    @State private var showAudioImporter = false
    @State private var extraWordsText = ""

    private var currentStep: Step {
        vm.steps.indices.contains(vm.selectedStepIndex) ? vm.steps[vm.selectedStepIndex] : defaultScenario[0]
    }

    private var introStep: Step {
        vm.steps.first { $0.id == "hello" } ?? defaultScenario[0]
    }

    private var isOwn: Bool {
        vm.book.own[currentStep.id] == true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusBar
                    salesModeCard
                    customIntroCard
                    dashboardGrid
                    stepSelectorCard
                    detailCard
                    logicHintCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(NevaTheme.surface)
            .navigationTitle("Сценарий")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack(spacing: 6) {
                        let allReady = (vm.llmStatus == 2 && vm.gigaAMStatus == 2)
                        let loading = (vm.llmStatus == 1 || vm.gigaAMStatus == 1 || vm.modelStatus == "Загрузка")
                        Circle()
                            .fill(allReady ? NevaTheme.accent : (loading ? NevaTheme.gold : (vm.asrReadyForUse ? NevaTheme.accent : NevaTheme.danger)))
                            .frame(width: 8, height: 8)
                        Text(allReady ? "494M + GigaAM" : (loading ? "Загрузка ИИ…" : (vm.asrReadyForUse ? "Готов" : "Нет модели")))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        vm.selectedTab = 3
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                            Text(vm.sipVerified ? "SIP ✓" : (vm.sipSaved ? "SIP ●" : "SIP"))
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundColor(vm.sipVerified || vm.sipSaved ? NevaTheme.accent : NevaTheme.primary)
                    }
                }
            }
            .onAppear { syncStepState() }
            .onChange(of: vm.selectedStepIndex) { _ in syncStepState() }
            .sheet(isPresented: $showStepsDrawer) {
                StepListSheet(vm: vm, isPresented: $showStepsDrawer)
            }
            .sheet(isPresented: $showEditText) {
                EditStepTextSheet(vm: vm, step: currentStep, stepIndex: vm.selectedStepIndex, isPresented: $showEditText)
            }
            .sheet(isPresented: $showEditIntroSheet) {
                EditStepTextSheet(vm: vm, step: introStep, stepIndex: 0, isPresented: $showEditIntroSheet)
            }
            .fileImporter(
                isPresented: $showAudioImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let u = urls.first {
                    vm.importOwnAudioFile(url: u)
                }
            }
        }
    }

    private func syncStepState() {
        extraWordsText = vm.book.extra[currentStep.id] ?? ""
        showOwnTools = isOwn
    }

    @ViewBuilder
    private var statusBar: some View {
        if !vm.advancedStarted {
            VStack(spacing: 10) {
                if vm.modelStatus == "Не загружено" {
                    Button("Включить базовое распознавание") { vm.startVoskLoad() }
                }
                Button("Включить полный ИИ") { vm.startAdvancedModels() }
                    .buttonStyle(.borderedProminent)
                Text("Для экономии памяти модели запускаются вручную.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            .disabled(vm.store == nil)
        }
        if vm.modelStatus != "Не загружено" && vm.modelStatus != "Готово" && vm.modelStatus != "Загрузка" && vm.gigaAMStatus != 2 {
            HStack {
                Text(vm.modelStatus)
                    .font(.footnote)
                    .foregroundColor(NevaTheme.danger)
                Spacer()
                Button("Повторить") { vm.startVoskLoad() }
                    .font(.footnote.bold())
            }
            .padding(12)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(NevaTheme.danger.opacity(0.3)))
        }
    }

    private var salesModeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Режим продаж и удержания")
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                Spacer()
                Text(vm.effectiveSettings.style == 0 ? "1 удержание" : (vm.effectiveSettings.style == 1 ? "2 удержания + КП" : "4 удержания (дожим)"))
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(NevaTheme.accent)
            }
            Picker("Стиль", selection: Binding(
                get: { vm.effectiveSettings.style },
                set: { vm.setSalesStyle($0) }
            )) {
                Text("Мягкий").tag(0)
                Text("50/50").tag(1)
                Text("Агрессивный").tag(2)
            }
            .pickerStyle(.segmented)

            Toggle(isOn: Binding(
                get: { vm.book.liveLLMEnabled },
                set: { vm.setLiveLLMEnabled($0) }
            )) {
                Text("Живой ИИ 494M (сам понимает любые вопросы)")
                    .font(.caption.weight(.medium))
            }
            .tint(NevaTheme.accent)
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var customIntroCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Стартовая речь", systemImage: "text.quote")
                    .font(.subheadline.bold())
                    .foregroundColor(NevaTheme.primary)
                Spacer()
                Button {
                    showEditIntroSheet = true
                } label: {
                    Text("Написать свою")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(NevaTheme.primary)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
                .disabled(vm.busy)
            }
            Text(introStep.text)
                .font(.footnote)
                .foregroundColor(.secondary)
                .lineLimit(3)
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var dashboardGrid: some View {
        let learnedTotal = vm.book.learnedPairs.count + vm.book.learnedNotes.count
        let items: [(String, String, Int)] = [
            ("Заявки", "\(vm.book.people.count)", 1),
            ("Звонки", "\(vm.book.journal.count)", 4),
            ("Память ИИ", "\(learnedTotal)", 4),
            ("Голос", speakerNames[vm.currentSpeaker] ?? vm.currentSpeaker, 4),
        ]
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(items, id: \.0) { item in
                Button {
                    vm.selectedTab = item.2
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.0)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Text(item.1)
                            .font(.headline.bold())
                            .foregroundColor(NevaTheme.primary)
                            .lineLimit(1)
                    }
                    .padding(12)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var stepSelectorCard: some View {
        let readyCount = vm.lengths.count
        let total = max(1, vm.steps.count)
        return Button {
            showStepsDrawer = true
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Реплика \(vm.selectedStepIndex + 1) из \(vm.steps.count)")
                        .font(.subheadline.bold())
                        .foregroundColor(NevaTheme.primary)
                    Spacer()
                    Text("\(readyCount) из \(vm.steps.count) готовы")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Image(systemName: "list.bullet")
                        .foregroundColor(NevaTheme.accent)
                }
                ProgressView(value: Double(readyCount), total: Double(total))
                    .tint(NevaTheme.accent)
            }
            .padding(14)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private var detailCard: some View {
        let s = currentStep
        let durationSec = Int(ceil(vm.lengths[s.id] ?? 0))
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                StatusBadge(s.group, color: s.group == "Удержание" ? NevaTheme.gold : NevaTheme.accent)
                Spacer()
                Button {
                    showEditText = true
                } label: {
                    Label("Изменить текст", systemImage: "pencil")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(NevaTheme.accent)
                }
                .disabled(vm.busy)
            }

            Text(s.title)
                .font(.title3.bold())
                .foregroundColor(NevaTheme.primary)

            Text(s.text)
                .font(.body)
                .foregroundColor(.primary)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NevaTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            // Audio Studio Box
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Голос")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.75))
                    Spacer()
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        let voiceIDs = factorySpeakerOrder + (vm.hasClonedVoice ? ["clone"] : [])
                        ForEach(voiceIDs, id: \.self) { v in
                            let selected = vm.currentSpeaker == v
                            Button(speakerNames[v] ?? v) {
                                vm.selectVoice(v)
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selected ? NevaTheme.mint : Color.white.opacity(0.14))
                            .foregroundColor(selected ? NevaTheme.primary : .white)
                            .clipShape(Capsule())
                        }
                    }
                }

                HStack {
                    Text(vm.isRecordingStep ? "Идёт запись" : (isOwn ? "Своя живая запись" : "\(speakerNames[vm.currentSpeaker] ?? "") · \(s.title)"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text(formatClock(vm.isRecordingStep ? vm.recordElapsed : durationSec))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.white.opacity(0.8))
                }

                HStack(spacing: 12) {
                    Button {
                        vm.togglePlaySelectedStep()
                    } label: {
                        Image(systemName: vm.isPlaying ? "stop.fill" : "play.fill")
                            .font(.headline)
                            .foregroundColor(NevaTheme.primary)
                            .frame(width: 42, height: 42)
                            .background(NevaTheme.mint)
                            .clipShape(Circle())
                    }
                    .disabled(vm.lengths[s.id] == nil || vm.isRecordingStep)

                    WaveformView(
                        bars: vm.isRecordingStep ? vm.liveWaveBars : vm.currentWaveform,
                        color: vm.isRecordingStep ? Color(red: 1.0, green: 0.61, blue: 0.51) : NevaTheme.mint
                    )
                    .frame(height: 44)
                }
            }
            .padding(14)
            .background(NevaTheme.primary)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            // Own Recording Controls
            HStack {
                Text(isOwn ? "Сейчас звучит ваш живой голос." : (vm.lengths[s.id] != nil ? "Нажмите на имя, чтобы послушать голос." : "Звук недоступен. Нажмите «Изменить текст» → Сохранить."))
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button(showOwnTools ? "Скрыть" : "Своя запись") {
                    withAnimation { showOwnTools.toggle() }
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(NevaTheme.accent)
            }

            if showOwnTools || vm.isRecordingStep {
                HStack(spacing: 10) {
                    Button {
                        vm.toggleStepRecording()
                    } label: {
                        Label(vm.isRecordingStep ? "Остановить" : (isOwn ? "Перезаписать" : "Записать"),
                              systemImage: vm.isRecordingStep ? "stop.fill" : "mic.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(vm.isRecordingStep ? NevaTheme.danger : NevaTheme.primary)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(vm.busy)

                    Button {
                        showAudioImporter = true
                    } label: {
                        Label("Любой файл", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(NevaTheme.surface)
                            .foregroundColor(NevaTheme.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(vm.busy || vm.isRecordingStep)
                }

                if isOwn {
                    Button("Вернуть голос из комплекта") {
                        vm.restoreFactoryForSelectedStep()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(NevaTheme.accent)
                    .disabled(vm.busy || vm.isRecordingStep)
                }
            }

            // Quick Branch Link
            if let branchRow = vm.branches[s.id], let yesID = branchRow["yes"] {
                let targetTitle = vm.steps.first(where: { $0.id == yesID })?.title ?? yesID
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Если клиент скажет «да»")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Label(targetTitle, systemImage: "arrow.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(NevaTheme.primary)
                    }
                    Spacer()
                    Button("Все ветки") {
                        vm.selectedBranchSource = s.id
                        vm.selectedTab = 4
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(NevaTheme.accent)
                }
                .padding(12)
                .background(NevaTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            // Extra trigger phrases
            VStack(alignment: .leading, spacing: 8) {
                Text("Слова клиента для этой реплики")
                    .font(.subheadline.bold())
                if !s.hints.isEmpty {
                    Text("Например: \(s.hints).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                HStack(spacing: 8) {
                    TextField("Свои фразы через запятую", text: $extraWordsText)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)
                    Button("Сохранить") {
                        vm.saveExtraWords(id: s.id, words: extraWordsText)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(NevaTheme.surface)
                    .foregroundColor(NevaTheme.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

            // Prev / Next footer
            HStack {
                Button {
                    vm.selectStep(index: vm.selectedStepIndex - 1)
                } label: {
                    Label("Назад", systemImage: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                }
                .disabled(vm.selectedStepIndex == 0 || vm.busy || vm.isRecordingStep)

                Spacer()

                Button {
                    if vm.selectedStepIndex == vm.steps.count - 1 {
                        vm.selectedTab = 2
                    } else {
                        vm.selectStep(index: vm.selectedStepIndex + 1)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(vm.selectedStepIndex == vm.steps.count - 1 ? "В тренажёр" : "Далее")
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(NevaTheme.primary)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .disabled(vm.busy || vm.isRecordingStep)
            }
            .padding(.top, 4)
        }
        .padding(16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var logicHintCard: some View {
        let s = currentStep
        let msg: String
        if s.group == "Удержание" {
            msg = "Срабатывает автоматически, когда клиент говорит «нет / не надо / не интересно». Число ступеней зависит от режима (Мягкий / 50/50 / Агрессивный)."
        } else if s.group == "Ответ" {
            msg = "Этот ответ прозвучит перед уточняющим вопросом."
        } else if !s.end.isEmpty {
            msg = "Разговор завершится с результатом «\(s.end)»."
        } else if s.id == "retry" {
            msg = "При повторном неясном ответе бот вежливо завершит вызов."
        } else {
            msg = "Бот ждёт ответ клиента и отрабатывает возражения. Фраза «больше не звоните» сразу добавляет номер в стоп-лист."
        }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundColor(NevaTheme.accent)
            Text(msg)
                .font(.footnote)
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct WaveformView: View {
    let bars: [CGFloat]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let count = max(1, bars.count)
            let spacing: CGFloat = 2
            let width = max(2, (geo.size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<bars.count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: width / 2)
                        .fill(color)
                        .frame(width: width, height: max(4, bars[i] * geo.size.height))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct StepListSheet: View {
    @ObservedObject var vm: NevaViewModel
    @Binding var isPresented: Bool

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(vm.steps.enumerated()), id: \.element.id) { item in
                    let idx = item.offset
                    let step = item.element
                    Button {
                        vm.selectStep(index: idx)
                        isPresented = false
                    } label: {
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", idx + 1))
                                .font(.caption.monospacedDigit().bold())
                                .foregroundColor(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.title)
                                    .font(.subheadline.weight(idx == vm.selectedStepIndex ? .bold : .regular))
                                    .foregroundColor(.primary)
                                Text(step.group)
                                    .font(.caption2)
                                    .foregroundColor(step.group == "Удержание" ? NevaTheme.gold : .secondary)
                            }
                            Spacer()
                            Image(systemName: vm.lengths[step.id] != nil ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(vm.lengths[step.id] != nil ? NevaTheme.accent : .secondary)
                        }
                    }
                }
            }
            .navigationTitle("Все реплики (\(vm.steps.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { isPresented = false }
                }
            }
        }
    }
}

struct EditStepTextSheet: View {
    @ObservedObject var vm: NevaViewModel
    let step: Step
    let stepIndex: Int
    @Binding var isPresented: Bool
    @State private var text: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(vm.hasClonedVoice
                         ? "Напишите любой свой текст — он озвучится эмоциональным голосом iPhone и автоматически перенесётся на ваш клонированный голос."
                         : "Напишите любой свой текст. Для максимальной живости установите улучшенный русский голос в настройках iPhone (Универсальный доступ → Устный контент → Голоса → Русский).")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                    HStack {
                        Button("Исходный текст") {
                            if let def = findStep(step.id) {
                                text = def.text
                            }
                        }
                        .font(.footnote)
                        Spacer()
                        Text("\(text.count) / 360")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(text.count > 360 ? NevaTheme.danger : .secondary)
                    }
                } header: {
                    Text("Что скажет менеджер")
                } footer: {
                    Text("Ограничений на формулировки нет — вы сами задаёте приветствие и любые ответы." + (vm.book.own[step.id] == true ? " Живая аудиозапись для этой реплики будет заменена озвученным текстом." : ""))
                }
            }
            .navigationTitle(step.title)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { text = step.text }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { isPresented = false }
                        .disabled(vm.busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if vm.busy {
                        ProgressView()
                    } else {
                        Button("Озвучить и сохранить") {
                            vm.saveStepText(id: step.id, text: text) {
                                isPresented = false
                            }
                        }
                        .disabled(text.count > 360 || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }
}
