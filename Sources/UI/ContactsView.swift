import SwiftUI
import UniformTypeIdentifiers

struct ContactsView: View {
    @ObservedObject var vm: NevaViewModel
    @State private var searchQuery = ""
    @State private var statusFilter = ""
    @State private var showImportSheet = false
    @State private var showClearAlert = false
    @State private var selectedLeadForManage: Person?

    private var availableStatuses: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for p in vm.book.people where !seen.contains(p.status) {
            seen.insert(p.status)
            out.append(p.status)
        }
        return out
    }

    private var filteredPeople: [Person] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digits = q.filter(\.isNumber)
        return vm.book.people.filter { p in
            let matchesStatus = statusFilter.isEmpty || p.status == statusFilter
            let matchesText = q.isEmpty
                || "\(p.name) \(p.company) \(p.city)".lowercased().contains(q)
                || (!digits.isEmpty && p.phone.contains(digits))
            return matchesStatus && matchesText
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statsGrid
                    filterBar

                    if vm.book.people.isEmpty {
                        emptyStateCard
                    } else if filteredPeople.isEmpty {
                        Text("Нет подходящих заявок")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.vertical, 32)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredPeople) { person in
                                contactCard(person)
                            }
                        }
                    }

                    Text("Номеров в стоп-листе: \(vm.book.excluded.count). Вызов только по выбранной заявке после подтверждения согласия. Звонки оплачиваются по тарифу оператора.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
                .padding(16)
            }
            .background(NevaTheme.surface)
            .navigationTitle("Заявки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        vm.exportExcel(kind: "report")
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    Button {
                        showImportSheet = true
                    } label: {
                        Label("Импорт", systemImage: "square.and.arrow.down")
                    }
                }
            }
            .sheet(isPresented: $showImportSheet) {
                ImportExcelSheet(vm: vm, isPresented: $showImportSheet)
            }
            .sheet(item: $vm.pendingCallPerson) { person in
                CallConfirmSheet(vm: vm, person: person)
            }
            .sheet(item: $selectedLeadForManage) { person in
                ManageLeadSheet(vm: vm, person: person)
            }
            .alert("Импорт завершён", isPresented: Binding(
                get: { vm.lastImportResult != nil },
                set: { if !$0 { vm.lastImportResult = nil } }
            )) {
                Button("К заявкам") { vm.lastImportResult = nil }
            } message: {
                if let r = vm.lastImportResult {
                    Text("Добавлено заявок: \(r.added)\nДубли: \(r.duplicates) · Стоп-лист: \(r.blocked) · Некорректные: \(r.invalid)" + (r.lines.isEmpty ? "" : "\nПроверьте строки: \(r.lines.map(String.init).joined(separator: ", "))"))
                }
            }
            .alert("Очистить заявки и журнал?", isPresented: $showClearAlert) {
                Button("Отмена", role: .cancel) {}
                Button("Очистить", role: .destructive) { vm.clearAllContacts() }
            } message: {
                Text("Все заявки и история звонков будут удалены с этого iPhone. Стоп-лист, голос и словарь сохранятся.")
            }
        }
    }

    private var statsGrid: some View {
        let p = vm.book.people
        let items: [(String, Int, Bool)] = [
            ("Всего заявок", p.count, false),
            ("Новые", p.filter { $0.status == "Новая" }.count, false),
            ("Вызовы", vm.book.journal.count, false),
            ("Нужен звонок", vm.interestedPeople.count, true),
        ]
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.0)
                        .font(.caption)
                        .foregroundColor(item.2 ? .white.opacity(0.8) : .secondary)
                    Text("\(item.1)")
                        .font(.title3.bold())
                        .foregroundColor(item.2 ? .white : NevaTheme.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(item.2 ? NevaTheme.primary : Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var filterBar: some View {
        VStack(spacing: 8) {
            TextField("Найти имя, компанию или номер", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
            HStack {
                Picker("Статус", selection: $statusFilter) {
                    Text("Все статусы").tag("")
                    ForEach(availableStatuses, id: \.self) { st in
                        Text(st).tag(st)
                    }
                }
                .pickerStyle(.menu)
                Spacer()
                if !vm.book.people.isEmpty {
                    Button(role: .destructive) {
                        showClearAlert = true
                    } label: {
                        Label("Очистить", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                    }
                }
            }
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 38))
                .foregroundColor(NevaTheme.accent)
            Text("Загрузите заявки из Excel")
                .font(.headline)
            Text("В шаблоне есть столбцы для номера, компании, города и сценария. Каждый звонок запускается отдельно.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Скачать шаблон") { vm.exportExcel(kind: "template") }
                    .buttonStyle(.bordered)
                Button("Импорт .xlsx") { showImportSheet = true }
                    .buttonStyle(.borderedProminent)
                    .tint(NevaTheme.primary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func contactCard(_ p: Person) -> some View {
        let subtitle = [p.name, p.company, p.city].filter { !$0.isEmpty }.joined(separator: " · ")
        let blockedOrDeclined = (p.status == "Не звонить" || p.status == "Отказ")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(formatPhone(p.phone))
                        .font(.headline.monospacedDigit())
                        .foregroundColor(NevaTheme.primary)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                StatusBadge(p.status, color: NevaTheme.statusColor(p.status))
            }

            if !p.basis.isEmpty {
                Text("Основание: \(p.basis)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if !p.object.isEmpty || !p.detail.isEmpty || !p.date.isEmpty {
                Text([p.date, p.object, p.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                Spacer()
                Button {
                    if p.status == "Нужен звонок" {
                        selectedLeadForManage = p
                    } else {
                        vm.pendingCallPerson = p
                    }
                } label: {
                    Label(p.status == "Нужен звонок" ? "Заявка" : "Позвонить", systemImage: p.status == "Нужен звонок" ? "doc.text" : "phone.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(blockedOrDeclined ? Color.gray.opacity(0.2) : NevaTheme.primary)
                        .foregroundColor(blockedOrDeclined ? .secondary : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .disabled(blockedOrDeclined)
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct ImportExcelSheet: View {
    @ObservedObject var vm: NevaViewModel
    @Binding var isPresented: Bool
    @State private var showFilePicker = false

    private var xlsxType: UTType {
        UTType(filenameExtension: "xlsx") ?? .data
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Выберите файл .xlsx до 8 МБ. На первом листе нужны столбцы «Телефон», «Имя», «Основание». Можно загрузить только номера в столбце A.")
                    .font(.subheadline)
                Text("Дубли по номеру или названию компании, скрытые строки и номера из стоп-листа пропускаются. В столбце «Сценарий» укажите Бизнес, Магазин или Жильё.")
                    .font(.footnote)
                    .foregroundColor(.secondary)

                Button {
                    vm.exportExcel(kind: "template")
                } label: {
                    Label("Скачать шаблон Excel", systemImage: "arrow.down.doc")
                        .font(.subheadline.weight(.semibold))
                }

                Spacer()

                Button {
                    showFilePicker = true
                } label: {
                    HStack {
                        if vm.busy { ProgressView().tint(.white) }
                        Label("Выбрать файл .xlsx", systemImage: "folder")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(NevaTheme.primary)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .disabled(vm.busy)
            }
            .padding(20)
            .navigationTitle("Импорт заявок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { isPresented = false }
                }
            }
            .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [xlsxType, .data], allowsMultipleSelection: false) { res in
                if case .success(let urls) = res, let u = urls.first {
                    isPresented = false
                    vm.importExcel(url: u)
                }
            }
        }
    }
}

struct CallConfirmSheet: View {
    @ObservedObject var vm: NevaViewModel
    let person: Person? // nil => test call
    var testPhoneOverride: String = ""

    @Environment(\.dismiss) private var dismiss
    @State private var scriptVariant = "hello"
    @State private var city = ""
    @State private var basis = ""
    @State private var consent = false
    @State private var introOnly = false
    @State private var showBlockConfirm = false

    private var isTest: Bool { person == nil }
    private var targetPhone: String { isTest ? testPhoneOverride : (person?.phone ?? "") }
    private var audioReady: Bool { isTest ? (vm.lengths["line"] != nil) : (vm.allStepsHaveAudio && vm.modelStatus == "Готово") }
    private var sipReady: Bool { !vm.sipLogin.isEmpty && !vm.sipPassword.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(formatPhone(normalizePhone(targetPhone).isEmpty ? targetPhone : normalizePhone(targetPhone)))
                        .font(.title3.bold().monospacedDigit())
                    if let p = person {
                        let meta = [p.name, p.company].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !meta.isEmpty { Text(meta).foregroundColor(.secondary) }
                        Text("\(p.status) \(p.date)".trimmingCharacters(in: .whitespaces))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Button("Добавить в стоп-лист", role: .destructive) {
                            showBlockConfirm = true
                        }
                    }
                }

                Section("Параметры звонка") {
                    Picker("Сценарий", selection: $scriptVariant) {
                        Text("Бизнес").tag("hello")
                        Text("Магазин").tag("retail")
                        Text("Жильё").tag("home")
                    }
                    TextField("Город или регион (уточнить в разговоре)", text: $city)
                    if isTest {
                        Toggle("Только проверка линии без диалога", isOn: $introOnly)
                            .disabled(vm.modelStatus != "Готово" || !vm.allStepsHaveAudio)
                    } else {
                        TextField("Источник и дата согласия", text: $basis)
                    }
                }

                if !audioReady || !sipReady {
                    Section {
                        Text(!audioReady && vm.modelStatus != "Готово"
                             ? "Сначала дождитесь загрузки Vosk или повторите загрузку."
                             : (!audioReady ? "Восстановите недостающую реплику в разделе «Сценарий»." : "Сначала заполните данные SIP в разделе «Связь»."))
                            .foregroundColor(NevaTheme.danger)
                            .font(.footnote)
                        Button(audioReady ? "Открыть «Связь»" : "Открыть «Сценарий»") {
                            dismiss()
                            vm.selectedTab = audioReady ? 3 : 0
                        }
                    }
                } else {
                    Section {
                        Toggle(isOn: $consent) {
                            Text(isTest
                                 ? "Это мой номер, которого нет в списке клиентов."
                                 : "Клиент запросил обратный звонок и согласился на разговор об услугах охраны. Подтверждение согласия у меня есть.")
                                .font(.footnote)
                        }
                    } footer: {
                        Text("Будет выполнен один вызов через Mango. Действует тариф оператора.")
                    }
                }
            }
            .navigationTitle(isTest ? "Тестовый звонок" : "Звонок по заявке")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let p = person {
                    scriptVariant = p.script.isEmpty ? "hello" : p.script
                    city = p.city
                    basis = p.basis
                } else {
                    introOnly = (vm.modelStatus != "Готово" || !vm.allStepsHaveAudio)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                if audioReady && sipReady {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Позвонить") {
                            dismiss()
                            if let p = person {
                                vm.startClientCall(person: p, script: scriptVariant, city: city, basis: basis)
                            } else {
                                vm.startTestCall(phone: targetPhone, script: scriptVariant, city: city, introOnly: introOnly)
                            }
                        }
                        .disabled(!consent || (!isTest && basis.trimmingCharacters(in: .whitespaces).count < 4))
                    }
                }
            }
            .alert("Исключить номер?", isPresented: $showBlockConfirm) {
                Button("Отмена", role: .cancel) {}
                Button("Исключить", role: .destructive) {
                    if let p = person {
                        vm.blockPerson(phone: p.phone)
                        dismiss()
                    }
                }
            } message: {
                Text("Повторный импорт и звонки на этот номер будут заблокированы.")
            }
        }
    }
}

struct CallActivitySheet: View {
    @ObservedObject var vm: NevaViewModel

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(vm.activity.kind == "check" ? "Проверка SIP" : formatPhone(vm.activity.number))
                            .font(.title3.bold().monospacedDigit())
                        Text(vm.activity.active ? vm.activity.phase : vm.activity.result)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(vm.activity.active ? NevaTheme.accent : NevaTheme.primary)
                    }
                    Spacer()
                    Text(formatClock(vm.activity.seconds))
                        .font(.title3.monospacedDigit().bold())
                        .foregroundColor(.secondary)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(vm.activity.trace.enumerated()), id: \.offset) { item in
                                Text(item.element)
                                    .font(.caption.monospaced())
                                    .foregroundColor(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(item.offset)
                            }
                        }
                        .padding(12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(NevaTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .onChange(of: vm.activity.trace.count) { count in
                        if count > 0 {
                            withAnimation { proxy.scrollTo(count - 1, anchor: .bottom) }
                        }
                    }
                }

                if vm.nextCardSeconds > 0 {
                    Text("Следующая карточка через \(vm.nextCardSeconds) с. «Готово» отменит переход.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Button {
                    if vm.activity.active {
                        vm.stopActivity()
                    } else {
                        vm.cancelNextCard()
                        vm.showActivitySheet = false
                    }
                } label: {
                    Text(vm.activity.active ? "Остановить" : "Готово")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(vm.activity.active ? NevaTheme.danger : NevaTheme.primary)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(20)
            .navigationTitle("Активный вызов")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
