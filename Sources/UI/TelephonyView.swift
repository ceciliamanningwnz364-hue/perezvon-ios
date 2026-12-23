import SwiftUI

struct TelephonyView: View {
    @ObservedObject var vm: NevaViewModel
    @State private var showTestCallSheet = false
    @State private var showClearSIPAlert = false

    @State private var delaySec: Double = 0.35
    @State private var nextDelay: Int = 10
    @State private var capacity: Int = 5000
    @State private var styleMode: Int = 1
    @State private var tempoRate: Int = 100

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Логин или логин@домен", text: $vm.sipLogin)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: vm.sipLogin) { _ in
                            vm.sipVerified = false
                            vm.persistSIPCredentials()
                        }

                    TextField("Домен SIP (из кабинета Mango)", text: $vm.sipServer)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onChange(of: vm.sipServer) { _ in
                            vm.sipVerified = false
                            vm.persistSIPCredentials()
                        }

                    SecureField("Пароль SIP", text: $vm.sipPassword)
                        .onChange(of: vm.sipPassword) { _ in
                            vm.sipVerified = false
                            vm.persistSIPCredentials()
                        }

                    HStack {
                        Text("Порт UDP")
                        Spacer()
                        TextField("5060", text: $vm.sipPort)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                            .onChange(of: vm.sipPort) { _ in
                                vm.sipVerified = false
                                vm.persistSIPCredentials()
                            }
                    }

                    Picker("Формат набора", selection: $vm.sipPrefix) {
                        Text("7…").tag("7")
                        Text("+7…").tag("+7")
                        Text("8…").tag("8")
                    }
                    .onChange(of: vm.sipPrefix) { _ in vm.persistSIPCredentials() }

                    Stepper("Ожидание: \(vm.sipTimeout) с", value: $vm.sipTimeout, in: 10...60, step: 5)
                        .onChange(of: vm.sipTimeout) { _ in vm.persistSIPCredentials() }

                    HStack {
                        Button {
                            vm.persistSIPCredentials(showNotification: true)
                        } label: {
                            Label("Сохранить SIP", systemImage: "lock.shield")
                                .font(.subheadline.weight(.semibold))
                        }
                        Spacer()
                        if vm.sipSaved {
                            StatusBadge("Сохранено в Keychain", color: NevaTheme.accent)
                        }
                    }

                    Button {
                        vm.checkSIP()
                    } label: {
                        HStack {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                            Text("Проверить регистрацию")
                            Spacer()
                            if vm.sipVerified {
                                StatusBadge("SIP проверен", color: NevaTheme.accent)
                            }
                        }
                    }
                    .font(.subheadline.weight(.semibold))

                    if vm.sipSaved || !vm.sipLogin.isEmpty {
                        Button("Очистить учётную запись SIP", role: .destructive) {
                            showClearSIPAlert = true
                        }
                        .font(.footnote)
                    }
                } header: {
                    Text("Учётная запись SIP")
                } footer: {
                    Text("Логин, сервер и пароль автоматически сохраняются в защищённом Keychain iPhone и больше не сбрасываются после закрытия приложения.")
                }

                Section {
                    TextField("+7 (___) ___-__-__", text: $vm.testPhone)
                        .keyboardType(.phonePad)
                        .onChange(of: vm.testPhone) { _ in vm.persistSIPCredentials() }

                    Button {
                        let cleaned = vm.testPhone.trimmingCharacters(in: .whitespacesAndNewlines)
                        if cleaned.isEmpty {
                            vm.showToast("Введите свой номер телефона.")
                        } else {
                            vm.persistSIPCredentials()
                            showTestCallSheet = true
                        }
                    } label: {
                        Label("Позвонить на мой номер", systemImage: "phone.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                } header: {
                    Text("Тест на свой номер")
                } footer: {
                    Text("Проверьте живой 494M ИИ, голос и отработку возражений на своём телефоне. Во время разговора держите приложение открытым.")
                }

                Section {
                    Toggle("Живой ИИ-менеджер (Vikhr 494M)", isOn: Binding(
                        get: { vm.book.liveLLMEnabled },
                        set: { vm.setLiveLLMEnabled($0) }
                    ))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Пауза после речи")
                            Spacer()
                            Text(String(format: "%.2f с", delaySec))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $delaySec, in: 0.15...3.0, step: 0.05)
                    }

                    Stepper("Следующая карточка: \(nextDelay == 0 ? "выкл" : "\(nextDelay) с")", value: $nextDelay, in: 0...300, step: 5)
                    Stepper("Лимит контактов: \(capacity)", value: $capacity, in: 100...5000, step: 100)

                    Picker("Стиль и удержание", selection: $styleMode) {
                        Text("Мягкий · 1 удержание").tag(0)
                        Text("Баланс 50/50 · 2 удержания + КП").tag(1)
                        Text("Агрессивный · 4 ступени дожима").tag(2)
                    }

                    Stepper("Скорость речи: \(tempoRate)%", value: $tempoRate, in: 90...110, step: 1)

                    Button("Сохранить настройки") {
                        let s = Settings(
                            delay: Int((delaySec * 1000.0).rounded()),
                            next: nextDelay,
                            limit: capacity,
                            style: styleMode,
                            speed: tempoRate
                        )
                        vm.saveSettings(s)
                    }
                    .font(.subheadline.weight(.semibold))
                } header: {
                    Text("Настройки разговора")
                } footer: {
                    Text("При включённом «Живом ИИ 494M» бот начинает с вашей стартовой речи, а затем сам анализирует любые вопросы клиента, отвечает по-человечески и озвучивает ответ живым нейро-голосом.")
                }

                Section("Офлайн-нейросети на iPhone (~795M)") {
                    statusRow("Vikhr-Qwen-2.5 LLM (494M)", status: vm.llmStatus)
                    statusRow("Sber GigaAM-v3 ASR (240M)", status: vm.gigaAMStatus)
                    statusRow("Piper VITS живой TTS (30M)", status: vm.neuralTTSStatus)
                    Toggle("Apple Neural Speech (запасной)", isOn: Binding(
                        get: { vm.book.appleSpeechEnabled },
                        set: { vm.setAppleSpeechEnabled($0) }
                    ))
                    HStack {
                        Text("Vosk потоковый VAD (15M)")
                        Spacer()
                        StatusBadge(
                            vm.modelStatus == "Готово" ? "Готов" : (vm.modelStatus == "Загрузка" ? "Загрузка…" : (vm.modelStatus == "Не загружено" ? "Выкл." : "Ошибка")),
                            color: vm.modelStatus == "Готово" ? NevaTheme.accent : (vm.modelStatus == "Загрузка" ? NevaTheme.gold : NevaTheme.danger)
                        )
                    }
                    if vm.modelStatus == "Не загружено" {
                        Button("Включить базовое распознавание") { vm.startVoskLoad() }
                    } else if vm.modelStatus != "Готово" && vm.modelStatus != "Загрузка" {
                        Button("Повторить загрузку модели") { vm.startVoskLoad() }
                    }
                }
            }
            .navigationTitle("Телефония")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { syncSettings() }
            .onChange(of: vm.book.settings) { _ in syncSettings() }
            .sheet(isPresented: $showTestCallSheet) {
                CallConfirmSheet(vm: vm, person: nil, testPhoneOverride: vm.testPhone)
            }
            .alert("Очистить учётную запись SIP?", isPresented: $showClearSIPAlert) {
                Button("Отмена", role: .cancel) {}
                Button("Очистить", role: .destructive) { vm.clearSIPCredentials() }
            } message: {
                Text("Логин, домен и пароль SIP будут удалены из Keychain iPhone.")
            }
        }
    }

    private func statusRow(_ title: String, status: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            StatusBadge(
                status == 2 ? "Готов" : (status == 1 ? "Загрузка…" : "Ожидание"),
                color: status == 2 ? NevaTheme.accent : (status == 1 ? NevaTheme.gold : .secondary)
            )
        }
    }

    private func syncSettings() {
        let s = vm.effectiveSettings
        delaySec = Double(s.delay) / 1000.0
        nextDelay = s.next
        capacity = s.limit
        styleMode = s.style
        tempoRate = s.speed
    }
}
