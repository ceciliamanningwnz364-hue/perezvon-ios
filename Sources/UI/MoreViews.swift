import SwiftUI
import UniformTypeIdentifiers

// MARK: - More Menu Tab

struct MoreMenuView: View {
    @ObservedObject var vm: NevaViewModel

    var body: some View {
        NavigationStack {
            List {
                Section("Рабочее место") {
                    NavigationLink {
                        PersonalManagerView(vm: vm)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Мой менеджер и обучение")
                                Text("Клонирование голоса (HD) и разбор ваших звонков")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "mic.circle")
                                .foregroundColor(NevaTheme.accent)
                        }
                    }

                    NavigationLink {
                        BranchesView(vm: vm)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ветки разговора")
                                Text("Настройка переходов между репликами")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "arrow.triangle.branch")
                                .foregroundColor(NevaTheme.accent)
                        }
                    }

                    NavigationLink {
                        LeadsView(vm: vm)
                    } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Заинтересованы")
                                    Text("Клиенты, запросившие расчёт или обратный звонок")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            } icon: {
                                Image(systemName: "person.crop.circle.badge.checkmark")
                                    .foregroundColor(NevaTheme.accent)
                            }
                            Spacer()
                            if vm.unhandledLeadsCount > 0 {
                                StatusBadge("\(vm.unhandledLeadsCount)", color: NevaTheme.accent)
                            }
                        }
                    }

                    NavigationLink {
                        ReportsView(vm: vm)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Отчёты и журнал")
                                Text("Сводка вызовов и выгрузка в Excel")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "chart.bar.doc.horizontal")
                                .foregroundColor(NevaTheme.accent)
                        }
                    }
                }

                Section("Офлайн-нейросети на iPhone (~795M)") {
                    HStack {
                        Text("Vikhr-Qwen-2.5 LLM (494M)")
                        Spacer()
                        StatusBadge(
                            vm.llmStatus == 2 ? "Готов" : (vm.llmStatus == 1 ? "Загрузка…" : "Ожидание"),
                            color: vm.llmStatus == 2 ? NevaTheme.accent : (vm.llmStatus == 1 ? NevaTheme.gold : .secondary)
                        )
                    }
                    HStack {
                        Text("Sber GigaAM-v3 ASR (240M)")
                        Spacer()
                        StatusBadge(
                            vm.gigaAMStatus == 2 ? "Готов" : (vm.gigaAMStatus == 1 ? "Загрузка…" : "Vosk"),
                            color: vm.gigaAMStatus == 2 ? NevaTheme.accent : (vm.gigaAMStatus == 1 ? NevaTheme.gold : .secondary)
                        )
                    }
                    HStack {
                        Text("Piper VITS живой TTS (30M)")
                        Spacer()
                        StatusBadge(
                            vm.neuralTTSStatus == 2 ? "Готов" : (vm.neuralTTSStatus == 1 ? "Загрузка…" : "Системный"),
                            color: vm.neuralTTSStatus == 2 ? NevaTheme.accent : (vm.neuralTTSStatus == 1 ? NevaTheme.gold : .secondary)
                        )
                    }
                    HStack {
                        Text("OpenVoice V2 HD (30M клон)")
                        Spacer()
                        StatusBadge(vm.hasClonedVoice ? "Ваш голос активен" : "Готов", color: NevaTheme.accent)
                    }
                }
            }
            .navigationTitle("Ещё")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Personal Manager (HD Voice Cloning + Real-Time Call & Voice Note Learning Engine)

private enum PersonalPickerPurpose {
    case cloneVoiceFiles
    case analyzeCallFiles
}

struct PersonalManagerView: View {
    @ObservedObject var vm: NevaViewModel
    @State private var consentOwnVoice = true
    @State private var pickerPresented = false
    @State private var pickerPurpose: PersonalPickerPurpose = .cloneVoiceFiles
    @State private var showDeleteCloneAlert = false
    @State private var expandedCallID: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                voiceCloningCard
                callLearningCard
                learnedNotesCard
                learnedPairsCard
                tariffsCard
            }
            .padding(16)
        }
        .background(NevaTheme.surface)
        .navigationTitle("Мой менеджер")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $pickerPresented,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                switch pickerPurpose {
                case .cloneVoiceFiles:
                    vm.cloneVoice(fromFiles: urls)
                case .analyzeCallFiles:
                    vm.analyzeCalls(urls: urls)
                }
            case .failure(let error):
                vm.showError("Не удалось открыть выбор файлов: \(error.localizedDescription)")
            }
        }
        .alert("Удалить созданный голос?", isPresented: $showDeleteCloneAlert) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) { vm.deleteClonedVoice() }
        } message: {
            Text("Удалить все клонированные реплики вашего голоса?")
        }
    }

    // MARK: Voice Cloning Card

    private var voiceCloningCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Клонирование голоса (HD)")
                    .font(.headline)
                Spacer()
                StatusBadge(vm.hasClonedVoice ? "Активен" : "OpenVoice V2", color: NevaTheme.accent)
            }
            Text("Загрузите один или несколько файлов (MP3, M4A, Диктофон, WAV, OGG/OPUS из Telegram/WhatsApp, MP4) любой длины — приложение само вырежет тишину и перенесёт ваш тембр на 22 кГц основу.")
                .font(.footnote)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("Базовая манера речи (подберите ближе к своему полу и подаче)")
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                Picker("База", selection: $vm.cloneBaseVoice) {
                    Text("Дмитрий").tag("dmitri")
                    Text("Денис").tag("denis")
                    Text("Наташа").tag("natasha")
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Чистота / мягкость тембра (tau)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%.2f", vm.cloneTau))
                        .font(.caption.monospacedDigit().bold())
                }
                Slider(value: $vm.cloneTau, in: 0.12...0.40, step: 0.02)
            }

            Toggle(isOn: $consentOwnVoice) {
                Text("Это мой голос (или разрешённый образец).")
                    .font(.footnote)
            }

            HStack(spacing: 10) {
                Button {
                    guard consentOwnVoice else {
                        vm.showToast("Подтвердите права на голос.")
                        return
                    }
                    pickerPurpose = .cloneVoiceFiles
                    pickerPresented = true
                } label: {
                    Label("Загрузить файл(ы)", systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(NevaTheme.primary)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .disabled(vm.cloning || vm.isRecordingAny)

                Button {
                    guard consentOwnVoice || vm.isRecordingClone else {
                        vm.showToast("Подтвердите права на голос.")
                        return
                    }
                    vm.toggleCloneRecording()
                } label: {
                    Label(vm.isRecordingClone ? "Стоп (\(formatClock(vm.recordElapsed)))" : "Записать", systemImage: vm.isRecordingClone ? "stop.fill" : "mic.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(vm.isRecordingClone ? NevaTheme.danger : NevaTheme.accent)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .disabled(vm.cloning)
            }

            if vm.hasClonedVoice {
                Button("Удалить клонированный голос", role: .destructive) {
                    showDeleteCloneAlert = true
                }
                .font(.footnote.weight(.semibold))
                .disabled(vm.cloning)
            }

            if vm.cloning { ProgressView() }
            if !vm.cloneStatus.isEmpty {
                Text(vm.cloneStatus)
                    .font(.caption)
                    .foregroundColor(.primary)
            }
        }
        .padding(16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Multi-Call & Voice Note Real-Time Learning Card

    private var callLearningCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Обучение в моменте (голосовые и звонки)")
                    .font(.headline)
                Spacer()
                StatusBadge("\(vm.book.learnedCalls.count + vm.book.learnedNotes.count)", color: NevaTheme.accent)
            }
            Text("Загрузите голосовые сообщения из Telegram/WhatsApp или записи звонков с клиентами (MP3, M4A, WAV, OGG/OPUS, MP4). GigaAM 240M расшифрует речь, а 494M ИИ мгновенно запомнит вашу манеру, приёмы и ответы прямо в моменте.")
                .font(.footnote)
                .foregroundColor(.secondary)

            Button {
                pickerPurpose = .analyzeCallFiles
                pickerPresented = true
            } label: {
                HStack {
                    if vm.analyzing { ProgressView().tint(.white) }
                    Label("Загрузить голосовые или звонки", systemImage: "waveform.circle")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(NevaTheme.primary)
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .disabled(vm.analyzing || vm.busy || vm.cloning)

            if !vm.analysisStatus.isEmpty {
                Text(vm.analysisStatus)
                    .font(.caption)
                    .foregroundColor(.primary)
            }

            if !vm.book.learnedCalls.isEmpty {
                Divider()
                ForEach(vm.book.learnedCalls) { call in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(call.fileName)
                                    .font(.subheadline.bold())
                                    .lineLimit(1)
                                Text("\(formatClock(call.durationSec)) · \(call.wordsPerMin) слов/мин · пар: \(call.extractedPairsCount)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button(expandedCallID == call.id ? "Скрыть" : "Диалог") {
                                withAnimation {
                                    expandedCallID = (expandedCallID == call.id) ? nil : call.id
                                }
                            }
                            .font(.caption.bold())
                        }

                        HStack(spacing: 8) {
                            Button("Применить стиль и темп") {
                                vm.applyCallStyleAndTempo(call)
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)

                            if !call.managerAudioFile.isEmpty {
                                Button("Клонировать мой голос") {
                                    vm.cloneVoiceFromLearnedCall(call)
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.borderedProminent)
                                .tint(NevaTheme.accent)
                                .disabled(vm.cloning)
                            }

                            Spacer()
                            Button(role: .destructive) {
                                vm.deleteLearnedCall(call)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                        }

                        if expandedCallID == call.id {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(call.turns) { turn in
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text(turn.role)
                                                .font(.caption2.bold())
                                                .foregroundColor(turn.role == "Менеджер" ? NevaTheme.accent : NevaTheme.gold)
                                            if !turn.detectedTopic.isEmpty {
                                                Text("· \(turn.detectedTopic)")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                            }
                                            Spacer()
                                            Text(formatClock(Int(turn.startSec)))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundColor(.secondary)
                                        }
                                        Text(turn.text)
                                            .font(.caption)
                                            .foregroundColor(.primary)
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(NevaTheme.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    Divider()
                }
            }
        }
        .padding(16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Learned Voice Notes (Immediate 494M LLM Memory)

    @ViewBuilder
    private var learnedNotesCard: some View {
        if !vm.book.learnedNotes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Голосовые заметки в памяти 494M ИИ")
                        .font(.headline)
                    Spacer()
                    StatusBadge("\(vm.book.learnedNotes.count)", color: NevaTheme.accent)
                }
                Text("Эти голосовые сообщения и скрипты сразу подаются в 494M ИИ в моменте — он перенимает ваши формулировки и стиль.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                ForEach(vm.book.learnedNotes.prefix(15)) { note in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(note.fileName)
                                .font(.caption.bold())
                                .lineLimit(1)
                            Spacer()
                            if note.durationSec > 0 {
                                Text(formatClock(note.durationSec))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundColor(.secondary)
                            }
                            Button(role: .destructive) {
                                vm.deleteLearnedNote(note)
                            } label: {
                                Image(systemName: "xmark.circle")
                                    .foregroundColor(.secondary)
                            }
                        }
                        Text(note.text)
                            .font(.caption)
                            .foregroundColor(.primary)
                        if !note.audioFile.isEmpty {
                            Button("Клонировать мой голос из голосового") {
                                vm.cloneVoiceFromLearnedNote(note)
                            }
                            .font(.caption2.bold())
                            .buttonStyle(.borderedProminent)
                            .tint(NevaTheme.accent)
                            .disabled(vm.cloning)
                        }
                    }
                    .padding(10)
                    .background(NevaTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(16)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    // MARK: Learned Objection -> Reply Pairs Card

    @ViewBuilder
    private var learnedPairsCard: some View {
        if !vm.book.learnedPairs.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Изученные отработки из звонков")
                        .font(.headline)
                    Spacer()
                    StatusBadge("\(vm.book.learnedPairs.count)", color: NevaTheme.accent)
                }
                Text("Эти фразы клиентов и ваши ответы сразу используются 494M ИИ в моменте, а также добавлены в словарь. Можно поставить свой живой аудиофрагмент прямо на реплику.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                ForEach(vm.book.learnedPairs.prefix(20)) { pair in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            StatusBadge(findStep(pair.stepID)?.title ?? pair.stepID, color: pair.applied ? NevaTheme.accent : NevaTheme.gold)
                            Spacer()
                            if !pair.audioClipName.isEmpty {
                                Button {
                                    vm.playLearnedClip(fileName: pair.audioClipName)
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title3)
                                        .foregroundColor(NevaTheme.primary)
                                }
                            }
                            Button(role: .destructive) {
                                vm.deleteLearnedPair(pair)
                            } label: {
                                Image(systemName: "xmark.circle")
                                    .foregroundColor(.secondary)
                            }
                        }
                        Text("Клиент: «\(pair.clientPhrase)»")
                            .font(.caption.bold())
                        Text("Вы: «\(pair.managerReply)»")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        HStack(spacing: 8) {
                            if !pair.audioClipName.isEmpty {
                                Button("Взять мой живой голос") {
                                    vm.applyLearnedPairRealAudio(pair)
                                }
                                .font(.caption2.bold())
                                .buttonStyle(.borderedProminent)
                                .tint(NevaTheme.primary)
                            }
                            Button("Взять как текст") {
                                vm.applyLearnedPairText(pair)
                            }
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.bordered)
                            .disabled(vm.busy)
                        }
                    }
                    .padding(10)
                    .background(NevaTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(16)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private var tariffsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Тарифы для бизнеса")
                .font(.headline)
            Text("Пультовая охрана в месяц")
                .font(.caption)
                .foregroundColor(.secondary)
            tariffRow("Москва и область", "от 4 500 ₽")
            tariffRow("Санкт-Петербург", "от 3 000 ₽")
            tariffRow("ЮФО", "от 3 500 ₽")
            Text("Стартовые цены из комплекта. Озвученные условия можно свободно менять в разделе «Сценарий».")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func tariffRow(_ title: String, _ price: String) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Text(price).font(.subheadline.bold()).foregroundColor(NevaTheme.primary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Branches Editor

struct BranchesView: View {
    @ObservedObject var vm: NevaViewModel

    private var editableSteps: [Step] {
        vm.steps.filter { vm.branches[$0.id] != nil }
    }

    private var currentStep: Step {
        editableSteps.first { $0.id == vm.selectedBranchSource } ?? editableSteps.first ?? defaultScenario[0]
    }

    private func targetOptions(src: String, kind: String) -> [Step] {
        vm.steps.filter { isValidTarget(src: src, kind: kind, to: $0.id) }
    }

    var body: some View {
        Form {
            Section("Вопрос бота") {
                Picker("Реплика", selection: $vm.selectedBranchSource) {
                    ForEach(editableSteps) { s in
                        Text(s.title).tag(s.id)
                    }
                }
                Text(currentStep.text)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Button("Открыть эту реплику в сценарии") {
                    vm.selectStep(id: currentStep.id)
                }
                .font(.footnote.weight(.semibold))
            }

            Section("Переходы по ответу клиента") {
                ForEach(intentTitles, id: \.key) { item in
                    let currentTarget = vm.branches[currentStep.id]?[item.key] ?? ""
                    let options = targetOptions(src: currentStep.id, kind: item.key)
                    HStack {
                        Picker(item.title, selection: Binding(
                            get: { currentTarget },
                            set: { newTarget in
                                vm.updateBranch(src: currentStep.id, kind: item.key, to: newTarget)
                            }
                        )) {
                            ForEach(options) { opt in
                                Text(opt.title).tag(opt.id)
                            }
                        }
                    }
                }
            }

            Section("Постоянные правила") {
                Text("«Нет / не надо» → автоматическое удержание (1–4 ступени по выбранному режиму). «Не звоните больше» → стоп-лист. Запрос КТС / ОС / ОПС / КП → сразу профильная отработка.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Ветки разговора")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if vm.branches[vm.selectedBranchSource] == nil, let first = editableSteps.first {
                vm.selectedBranchSource = first.id
            }
        }
    }
}

// MARK: - Interested Leads

struct LeadsView: View {
    @ObservedObject var vm: NevaViewModel
    @State private var query = ""
    @State private var mode = ""
    @State private var selectedLead: Person?

    private var filtered: [Person] {
        let all = Array(vm.interestedPeople.reversed())
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let digits = q.filter(\.isNumber)
        return all.filter { p in
            let modeOK = mode.isEmpty || (mode == "done" ? p.handled : !p.handled)
            let qOK = q.isEmpty
                || "\(p.name) \(p.company) \(p.city)".lowercased().contains(q)
                || (!digits.isEmpty && p.phone.contains(digits))
            return modeOK && qOK
        }
    }

    var body: some View {
        List {
            Section {
                TextField("Найти имя, компанию или номер", text: $query)
                Picker("Статус обработки", selection: $mode) {
                    Text("Все заявки").tag("")
                    Text("Ждут звонка").tag("open")
                    Text("Обработаны").tag("done")
                }
                .pickerStyle(.segmented)
            }

            if filtered.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Text(vm.interestedPeople.isEmpty ? "Пока нет заинтересованных" : "Нет совпадений")
                            .font(.headline)
                        Text(vm.interestedPeople.isEmpty
                             ? "После просьбы о звонке или КП здесь появятся номер, объект и результат разговора."
                             : "Измените фильтр или поисковый запрос.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            } else {
                Section("\(filtered.count) из \(vm.interestedPeople.count)") {
                    ForEach(filtered) { p in
                        Button {
                            selectedLead = p
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(formatPhone(p.phone))
                                        .font(.headline.monospacedDigit())
                                        .foregroundColor(NevaTheme.primary)
                                    Spacer()
                                    StatusBadge(p.handled ? "Обработана" : "Ждёт звонка", color: p.handled ? .secondary : NevaTheme.accent)
                                }
                                let meta = [p.name, p.company, p.city].filter { !$0.isEmpty }.joined(separator: " · ")
                                if !meta.isEmpty {
                                    Text(meta).font(.subheadline).foregroundColor(.primary)
                                }
                                Text([p.object, p.detail.isEmpty ? "Обратный звонок" : p.detail, p.date].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                if !p.memo.isEmpty {
                                    Text(p.memo)
                                        .font(.caption)
                                        .foregroundColor(NevaTheme.primary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .navigationTitle("Заинтересованы")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    vm.exportExcel(kind: "leads")
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(vm.interestedPeople.isEmpty)
            }
        }
        .sheet(item: $selectedLead) { lead in
            ManageLeadSheet(vm: vm, person: lead)
        }
    }
}

struct ManageLeadSheet: View {
    @ObservedObject var vm: NevaViewModel
    let person: Person
    @Environment(\.dismiss) private var dismiss
    @State private var memo = ""
    @State private var handled = false
    @State private var showExcludeAlert = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("\(person.name) \(formatPhone(person.phone))".trimmingCharacters(in: .whitespaces))
                        .font(.headline)
                    Text("\(person.date) · \(person.object.isEmpty ? "Объект не уточнён" : person.object)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text(person.detail.isEmpty ? "Клиент попросил звонок специалиста." : person.detail)
                        .font(.subheadline)
                    if !person.basis.isEmpty {
                        Text("Основание: \(person.basis)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Section("Обработка") {
                    TextField("Комментарий (например, договорились о встрече)", text: $memo, axis: .vertical)
                        .lineLimit(3...5)
                    Toggle("Заявка обработана", isOn: $handled)
                }
                Section {
                    Button("Добавить в стоп-лист", role: .destructive) {
                        showExcludeAlert = true
                    }
                }
            }
            .navigationTitle("Заявка специалисту")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                memo = person.memo
                handled = person.handled
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        vm.manageLead(phone: person.phone, memo: memo, handled: handled)
                        dismiss()
                    }
                }
            }
            .alert("Исключить \(formatPhone(person.phone))?", isPresented: $showExcludeAlert) {
                Button("Отмена", role: .cancel) {}
                Button("Исключить", role: .destructive) {
                    vm.blockPerson(phone: person.phone)
                    dismiss()
                }
            } message: {
                Text("Номер исчезнет из списка заинтересованных. Повторный импорт и звонки на него будут заблокированы.")
            }
        }
    }
}

// MARK: - Reports & Call Journal

struct ReportsView: View {
    @ObservedObject var vm: NevaViewModel

    private var journal: [Entry] { vm.book.journal }

    var body: some View {
        let total = journal.count
        let leadCount = journal.filter { $0.status == "Нужен звонок" }.count
        let totalSec = journal.reduce(0) { $0 + $1.duration }
        let avgClock = total > 0 ? formatClock(Int((Double(totalSec) / Double(total)).rounded())) : "—"
        let shareStr = total > 0 ? String(format: "%.1f %%", Double(leadCount) * 100.0 / Double(total)) : "—"

        var outcomeMap: [String: Int] = [:]
        for e in journal { outcomeMap[e.status, default: 0] += 1 }
        let outcomeList = outcomeMap.sorted { $0.value > $1.value }

        let topicIDs = ["price", "other", "later"] + vm.steps.filter { $0.group == "Ответ" || $0.group == "Удержание" }.map(\.id)
        let topicStats: [(String, Int)] = topicIDs.compactMap { id in
            guard let title = vm.steps.first(where: { $0.id == id })?.title else { return nil }
            let c = journal.filter { $0.path.contains(title) }.count
            return c > 0 ? (title, c) : nil
        }

        return ScrollView {
            VStack(spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    metricCard("Вызовы", "\(total)", highlight: false)
                    metricCard("Среднее время", avgClock, highlight: false)
                    metricCard("Нужен звонок", "\(leadCount)", highlight: false)
                    metricCard("Доля от вызовов", shareStr, highlight: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Итоги вызовов")
                        .font(.headline)
                    if outcomeList.isEmpty {
                        Text("Здесь появятся результаты первых вызовов.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(outcomeList, id: \.key) { item in
                            barRow(title: item.key, count: item.value, total: total)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))

                if !topicStats.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Возражения, удержание и темы")
                            .font(.headline)
                        ForEach(topicStats, id: \.0) { item in
                            barRow(title: item.0, count: item.1, total: total)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Журнал звонков")
                        .font(.headline)
                    if journal.isEmpty {
                        Text("Звонков пока нет. Тренировки и тесты не учитываются.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(Array(journal.reversed())) { e in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(formatPhone(e.phone))
                                        .font(.subheadline.bold().monospacedDigit())
                                    Spacer()
                                    StatusBadge(e.status, color: NevaTheme.statusColor(e.status))
                                }
                                Text([e.date, e.name, e.object.isEmpty ? nil : e.object, formatClock(e.duration)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                if !e.detail.isEmpty {
                                    Text(e.detail).font(.caption).foregroundColor(.primary)
                                }
                                if !e.path.isEmpty {
                                    Text("\(e.voice): \(e.path.joined(separator: " → "))")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.vertical, 6)
                            Divider()
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .padding(16)
        }
        .background(NevaTheme.surface)
        .navigationTitle("Отчёты")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    vm.exportExcel(kind: "report")
                } label: {
                    Label("Excel", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private func metricCard(_ title: String, _ value: String, highlight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundColor(highlight ? .white.opacity(0.8) : .secondary)
            Text(value)
                .font(.title3.bold())
                .foregroundColor(highlight ? .white : NevaTheme.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(highlight ? NevaTheme.primary : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func barRow(title: String, count: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text("\(count)").font(.caption.bold().monospacedDigit())
            }
            ProgressView(value: Double(count), total: Double(max(1, total)))
                .tint(NevaTheme.accent)
        }
    }
}
