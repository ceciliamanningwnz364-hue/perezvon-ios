import SwiftUI

struct SimulatorView: View {
    @ObservedObject var vm: NevaViewModel
    @State private var inputText = ""

    private let quickChips = [
        "Мне нужно КТС ОС",
        "Нет, не надо",
        "Ты робот что ли? Какая погода?",
        "А вы точно не мошенники?",
        "Дорого",
        "Уже есть охрана",
        "Я подумаю",
        "Директора нет, я секретарь",
        "Скиньте КП в WhatsApp",
        "Сколько стоит в Москве?",
        "Сейчас занят",
        "Да, давайте расчёт",
        "Больше не звоните",
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack {
                        Toggle(isOn: Binding(
                            get: { vm.book.liveLLMEnabled },
                            set: { vm.setLiveLLMEnabled($0) }
                        )) {
                            HStack(spacing: 6) {
                                Text("Живой ИИ 494M")
                                    .font(.caption.bold())
                                StatusBadge(
                                    vm.llmStatus == 2 ? "Готов" : (vm.llmStatus == 1 ? "Загрузка…" : "Сценарий"),
                                    color: vm.llmStatus == 2 ? NevaTheme.accent : (vm.llmStatus == 1 ? NevaTheme.gold : .secondary)
                                )
                            }
                        }
                        .tint(NevaTheme.accent)
                    }

                    Picker("Режим", selection: Binding(
                        get: { vm.effectiveSettings.style },
                        set: { vm.setSalesStyle($0) }
                    )) {
                        Text("Мягкий").tag(0)
                        Text("50/50").tag(1)
                        Text("Агрессивный").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white)

                Divider()

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(vm.simMessages) { msg in
                                messageBubble(msg)
                                    .id(msg.id)
                            }
                            if vm.simResponding {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text(vm.book.liveLLMEnabled && vm.llmStatus == 2 ? "494M ИИ думает и озвучивает ответ…" : "Подбираю ответ…")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal, 6)
                            }
                        }
                        .padding(16)
                    }
                    .onChange(of: vm.simMessages.count) { _ in
                        if let last = vm.simMessages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
                .background(NevaTheme.surface)

                Divider()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickChips, id: \.self) { chip in
                            Button(chip) {
                                vm.sendSimulatorText(chip)
                            }
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.white)
                            .foregroundColor(NevaTheme.primary)
                            .overlay(Capsule().stroke(NevaTheme.primary.opacity(0.18)))
                            .clipShape(Capsule())
                            .disabled(vm.simEnded || vm.simResponding || vm.isRecordingSim)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .background(NevaTheme.surface)

                HStack(spacing: 8) {
                    TextField("Любой вопрос клиента (или микрофон)", text: $inputText)
                        .textFieldStyle(.roundedBorder)
                        .disabled(vm.simEnded || vm.simResponding || vm.isRecordingSim)
                        .onSubmit { sendTyped() }

                    Button {
                        vm.toggleSimRecording()
                    } label: {
                        Image(systemName: vm.isRecordingSim ? "stop.fill" : "mic.fill")
                            .font(.headline)
                            .foregroundColor(vm.isRecordingSim ? .white : NevaTheme.primary)
                            .frame(width: 40, height: 38)
                            .background(vm.isRecordingSim ? NevaTheme.danger : NevaTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(vm.simEnded || vm.simResponding)

                    Button {
                        sendTyped()
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(width: 40, height: 38)
                            .background(NevaTheme.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(vm.simEnded || vm.simResponding || vm.isRecordingSim || inputText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.white)
            }
            .navigationTitle("Тренажёр")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        vm.resetSimulator(playAudio: true)
                    } label: {
                        Label("Сначала", systemImage: "arrow.counterclockwise")
                            .font(.subheadline)
                    }
                    .disabled(vm.simResponding || vm.isRecordingSim)
                }
            }
        }
    }

    private func sendTyped() {
        let t = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        inputText = ""
        vm.sendSimulatorText(t)
    }

    @ViewBuilder
    private func messageBubble(_ msg: SimMessage) -> some View {
        let canPlay = !msg.clipIDs.isEmpty || (msg.livePCM8k != nil && !(msg.livePCM8k?.isEmpty ?? true))
        VStack(alignment: msg.isUser ? .trailing : .leading, spacing: 6) {
            HStack {
                if msg.isUser { Spacer(minLength: 48) }
                VStack(alignment: .leading, spacing: 6) {
                    if !msg.isUser {
                        HStack {
                            Text(msg.title)
                                .font(.caption.bold())
                                .foregroundColor(NevaTheme.accent)
                            Spacer()
                            if canPlay {
                                Button {
                                    vm.playSimMessage(msg)
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title3)
                                        .foregroundColor(NevaTheme.primary)
                                }
                            }
                        }
                    }
                    Text(msg.text)
                        .font(.body)
                        .foregroundColor(msg.isUser ? .white : .primary)
                }
                .padding(12)
                .background(msg.isUser ? NevaTheme.primary : Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                if !msg.isUser { Spacer(minLength: 36) }
            }
            if let badge = msg.badge {
                StatusBadge(badge, color: NevaTheme.accent)
            }
        }
    }
}
