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
                                Text("Мой менеджер")
                                Text("Тембр голоса (OpenVoice) и разбор разговоров")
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
                                    Text("Клиенты, запросившие обратный звонок")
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

                Section("Состояние нейросетей на iPhone") {
                    HStack {
                        Text("Vosk ASR (русский)")
                        Spacer()
                        StatusBadge(
                            vm.modelStatus == "Готово" ? "Готов" : (vm.modelStatus == "Загрузка" ? "Загрузка…" : "Ошибка"),
                            color: vm.modelStatus == "Готово" ? NevaTheme.accent : (vm.modelStatus == "Загрузка" ? NevaTheme.gold : NevaTheme.danger)
                        )
                    }
                    HStack {
                        Text("RuBERT Tiny2 (смысловой поиск)")
                        Spacer()
                        StatusBadge(
                            vm.brainStatus == 2 ? "Готов" : (vm.brainStatus == -1 ? "Базовый режим" : "Загрузка…"),
                            color: vm.brainStatus == 2 ? NevaTheme.accent : (vm.brainStatus == -1 ? .secondary : NevaTheme.gold)
                        )
                    }
                    HStack {
                        Text("OpenVoice V2 (тембр)")
                        Spacer()
                        StatusBadge(vm.hasClonedVoice ? "Голос создан" : "Доступен", color: NevaTheme.accent)
                    }
                }
            }
            .navigationTitle("Ещё")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Personal Manager (Voice Cloning + Call Recording Analyzer)

struct PersonalManagerView: View {
    @ObservedObject var vm: NevaViewModel
    @State private var consentOwnVoice = false
    @State private var showClonePicker = false
    @State private var showAnalyzePicker = false
    @State private var showDeleteCloneAlert = false
    @State private var examplePhrase = ""
    @State private var selectedTopicID = "identity"

    private var answerTopics: [Step] {
        vm.steps.filter { $0.group == "Ответ" && !$0.hints.isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Voice Cloning Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Тембр по записи")
                            .font(.headline)
                        Spacer()
                        StatusBadge(
                            vm.brainStatus == 2 ? "RuBERT готов" : (vm.brainStatus == -1 ? "Базовый режим" : "Загрузка RuBERT"),
                            color: vm.brainStatus == 2 ? NevaTheme.accent : .secondary
                        )
                    }
                    Text("Загрузите или запишите 5–30 секунд своей чистой речи без музыки. OpenVoice V2 перенесёт тембр на все 44 реплики Дмитрия локально на iPhone.")
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    Toggle(isOn: $consentOwnVoice) {
                        Text("Это мой голос, я разрешаю его обработку.")
                            .font(.subheadline)
                    }

                    HStack(spacing: 10) {
                        Button {
                            guard consentOwnVoice else {
                                vm.showToast("Подтвердите права на голос.")
                                return
                            }
                            showClonePicker = true
                        } label: {
                            Label("Из файла", systemImage: "folder")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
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
                                .padding(.vertical, 10)
                                .background(vm.isRecordingClone ? NevaTheme.danger : NevaTheme.accent)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .disabled(vm.cloning)
                    }

                    if vm.hasClonedVoice {
                        Button("Удалить созданный голос", role: .destructive) {
                            showDeleteCloneAlert = true
                        }
                        .font(.footnote.weight(.semibold))
                        .disabled(vm.cloning)
                    }

                    if vm.cloning {
                        ProgressView()
                    }
                    if !vm.cloneStatus.isEmpty {
                        Text(vm.cloneStatus)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(16)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))

                // Business Tariffs Card
                VStack(alignment: .leading, spacing: 10) {
                    Text("Тарифы для бизнеса")
                        .font(.headline)
                    Text("Пультовая охрана в месяц")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    tariffRow("Москва и область", "от 4 500 ₽")
                    tariffRow("Санкт-Петербург", "от 3 000 ₽")
                    tariffRow("ЮФО", "от 3 500 ₽")
                    Text("Стартовые цены из комплекта. Озвученные условия можно менять в разделе «Сценарий».")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(16)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))

                // Call Recording Analyzer Card
                VStack(alignment: .leading, spacing: 12) {
                    Text("Разбор разговора")
                        .font(.headline)
                    Text("Выберите обезличенную аудиозапись до 10 минут (до 30 МБ). Vosk распознает речь, оценит темп и поможет добавить примеры вопросов клиента.")
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    Button {
                        showAnalyzePicker = true
                    } label: {
                        HStack {
                            if vm.analyzing { ProgressView().tint(.white) }
                            Label("Выбрать и разобрать запись", systemImage: "waveform.circle")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(NevaTheme.primary)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(vm.analyzing || vm.busy)

                    if !vm.analysisStatus.isEmpty {
                        Text(vm.analysisStatus)
                            .font(.caption)
                            .foregroundColor(.primary)
                    }

                    if vm.analysisReady {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Что удалось распознать")
                                .font(.caption.bold())
                            TextEditor(text: $vm.analysisTranscript)
                                .frame(minHeight: 110)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.25)))

                            TextField("Пример вопроса клиента (например, у меня лабрадор)", text: $examplePhrase)
                                .textFieldStyle(.roundedBorder)

                            Picker("Подходящий ответ", selection: $selectedTopicID) {
                                ForEach(answerTopics) { t in
                                    Text(t.title).tag(t.id)
                                }
                            }
                            .pickerStyle(.menu)

                            HStack(spacing: 10) {
                                Button("Запомнить пример") {
                                    vm.learnExample(topicID: selectedTopicID, phrase: examplePhrase)
                                    examplePhrase = ""
                                }
                                .buttonStyle(.bordered)

                                Button("Применить темп (\(vm.recommendedRate)%)") {
                                    vm.applyRecommendedTempo()
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
                .padding(16)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .padding(16)
        }
        .background(NevaTheme.surface)
        .navigationTitle("Мой менеджер")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let first = answerTopics.first { selectedTopicID = first.id }
        }
        .fileImporter(isPresented: $showClonePicker, allowedContentTypes: [.audio, .wav, .mp3], allowsMultipleSelection: false) { res in
            if case .success(let urls) = res, let u = urls.first {
                vm.cloneVoice(fromFile: u)
            }
        }
        .fileImporter(isPresented: $showAnalyzePicker, allowedContentTypes: [.audio, .wav, .mp3], allowsMultipleSelection: false) { res in
            if case .success(let urls) = res, let u = urls.first {
                vm.analyzeRecording(url: u)
            }
        }
        .alert("Удалить голос?", isPresented: $showDeleteCloneAlert) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) { vm.deleteClonedVoice() }
        } message: {
            Text("Удалить все созданные копии реплик этого голоса?")
        }
    }

    private func tariffRow(_ title: String, _ price: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            Text(price)
                .font(.subheadline.bold())
                .foregroundColor(NevaTheme.primary)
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
                Text("«Нет, спасибо» → отказ. «Не звоните» → стоп-лист. Прямая просьба о звонке → заявка специалисту. При неясном ответе бот переспросит один раз.")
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
    @State private var mode = "" // "", "open", "done"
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
                             ? "После просьбы о звонке здесь появятся номер, объект и результат разговора."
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

        let topicIDs = ["price", "other", "later"] + vm.steps.filter { $0.group == "Ответ" }.map(\.id)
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
                        Text("Возражения и вопросы")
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
