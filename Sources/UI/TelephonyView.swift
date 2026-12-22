import SwiftUI

struct TelephonyView: View {
    @ObservedObject var vm: NevaViewModel
    @State private var showTestCallSheet = false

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
                        .onChange(of: vm.sipLogin) { _ in vm.sipVerified = false }

                    TextField("Домен SIP (из кабинета Mango)", text: $vm.sipServer)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onChange(of: vm.sipServer) { _ in vm.sipVerified = false }

                    SecureField("Пароль SIP", text: $vm.sipPassword)
                        .onChange(of: vm.sipPassword) { _ in vm.sipVerified = false }

                    HStack {
                        Text("Порт UDP")
                        Spacer()
                        TextField("5060", text: $vm.sipPort)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                            .onChange(of: vm.sipPort) { _ in vm.sipVerified = false }
                    }

                    Picker("Формат набора", selection: $vm.sipPrefix) {
                        Text("7…").tag("7")
                        Text("+7…").tag("+7")
                        Text("8…").tag("8")
                    }

                    Stepper("Ожидание: \(vm.sipTimeout) с", value: $vm.sipTimeout, in: 10...60, step: 5)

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
                } header: {
                    Text("Учётная запись SIP")
                } footer: {
                    Text("Регистрация без звонка. Линия останется готовой до 45 секунд. Данные SIP хранятся только в памяти и не записываются на диск.")
                }

                Section {
                    TextField("+7 (___) ___-__-__", text: $vm.testPhone)
                        .keyboardType(.phonePad)

                    Button {
                        let cleaned = vm.testPhone.trimmingCharacters(in: .whitespacesAndNewlines)
                        if cleaned.isEmpty {
                            vm.showToast("Введите свой номер телефона.")
                        } else {
                            showTestCallSheet = true
                        }
                    } label: {
                        Label("Позвонить на мой номер", systemImage: "phone.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                } header: {
                    Text("Тест на свой номер")
                } footer: {
                    Text("Проверьте качество звука и отработку возражений на своём телефоне. Во время разговора держите приложение открытым.")
                }

                Section {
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
                    Text("В агрессивном режиме бот удерживает клиента на «нет/не надо/дорого/подумаю» до 4 ступеней. При жёстком «не звоните больше» номер сразу уходит в стоп-лист.")
                }

                Section("Офлайн-распознавание речи") {
                    Toggle("Apple Neural Speech (офлайн)", isOn: Binding(
                        get: { vm.book.appleSpeechEnabled },
                        set: { vm.setAppleSpeechEnabled($0) }
                    ))
                    HStack {
                        Text("Apple On-Device (ru-RU)")
                        Spacer()
                        StatusBadge(
                            vm.appleSpeechAvailable ? "Готов" : "Запасной Vosk",
                            color: vm.appleSpeechAvailable ? NevaTheme.accent : .secondary
                        )
                    }
                    HStack {
                        Text("Vosk ASR (400+ терминов)")
                        Spacer()
                        StatusBadge(
                            vm.modelStatus == "Готово" ? "Готов" : (vm.modelStatus == "Загрузка" ? "Загрузка…" : "Ошибка"),
                            color: vm.modelStatus == "Готово" ? NevaTheme.accent : (vm.modelStatus == "Загрузка" ? NevaTheme.gold : NevaTheme.danger)
                        )
                    }
                    if vm.modelStatus != "Готово" && vm.modelStatus != "Загрузка" {
                        Button("Повторить загрузку модели") { vm.startVoskLoad() }
                    }
                    Text("Работает 100% локально на iPhone без API-ключей и подписок. Понимает КТС, ОС, ОПС, ГБР, СКУД и КП.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Телефония")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { syncSettings() }
            .onChange(of: vm.book.settings) { _ in syncSettings() }
            .sheet(isPresented: $showTestCallSheet) {
                CallConfirmSheet(vm: vm, person: nil, testPhoneOverride: vm.testPhone)
            }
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
