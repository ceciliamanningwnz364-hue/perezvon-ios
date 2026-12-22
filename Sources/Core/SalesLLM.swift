import Foundation

public struct ChatTurn: Codable, Equatable, Sendable {
    public let role: String // "user" (клиент) или "assistant" (менеджер)
    public let text: String

    public init(role: String, text: String) {
        self.role = role
        self.text = text
    }
}

public struct SalesLLMDecision: Equatable, Sendable {
    public let reply: String
    public let stepTitle: String
    public let endStatus: String // "" (continue), "Нужен звонок", "Отказ", "Не звонить"
    public let emotion: EmotionStyle
    public let usedLLM: Bool
    public let ragExamplesUsed: Int
    public let updatedFlow: Flow

    public init(
        reply: String,
        stepTitle: String,
        endStatus: String = "",
        emotion: EmotionStyle = .confident,
        usedLLM: Bool = false,
        ragExamplesUsed: Int = 0,
        updatedFlow: Flow = Flow()
    ) {
        self.reply = reply
        self.stepTitle = stepTitle
        self.endStatus = endStatus
        self.emotion = emotion
        self.usedLLM = usedLLM
        self.ragExamplesUsed = ragExamplesUsed
        self.updatedFlow = updatedFlow
    }
}

/// Core 494M Russian Sales Brain orchestrator:
/// Combines deterministic compliance/state tracking, real-time RAG over user's uploaded
/// voice notes & calls, ChatML prompting for Vikhr-Qwen-2.5-0.5B-instruct, and strict
/// anti-robot sanitization so the manager ALWAYS sounds like a sharp, warm human.
public enum SalesBrainCore {

    public static func managerDisplayName(for speakerID: String) -> String {
        switch speakerID {
        case "denis": return "Денис"
        case "natasha": return "Наташа"
        default: return "Дмитрий"
        }
    }

    // MARK: - Real-Time RAG over Uploaded Calls & Voice Notes

    public static func retrieveRelevantMemory(
        query: String,
        pairs: [LearnedPair],
        notes: [LearnedNote],
        limit: Int = 3
    ) -> (pairs: [LearnedPair], notes: [LearnedNote]) {
        let qNorm = normalizeSecurityASR(query)
        let qWords = Set(qNorm.split(separator: " ").map(String.init).filter { $0.count >= 3 })
        let qTri = trigramFeatures(qNorm)

        func score(_ text: String) -> Double {
            let tNorm = normalizeSecurityASR(text)
            let tWords = Set(tNorm.split(separator: " ").map(String.init).filter { $0.count >= 3 })
            var wordOverlap = 0.0
            if !qWords.isEmpty && !tWords.isEmpty {
                let common = qWords.intersection(tWords).count
                wordOverlap = Double(common) / sqrt(Double(qWords.count * tWords.count))
            }
            let tTri = trigramFeatures(tNorm)
            var triOverlap = 0.0
            if qTri.count >= 3 && tTri.count >= 3 {
                let common = qTri.intersection(tTri).count
                triOverlap = Double(common) / sqrt(Double(qTri.count * tTri.count))
            }
            return wordOverlap * 0.6 + triOverlap * 0.4
        }

        let rankedPairs = pairs
            .map { (pair: $0, s: max(score($0.clientPhrase), score($0.managerReply) * 0.5)) }
            .filter { $0.s >= 0.16 }
            .sorted { $0.s > $1.s }
            .prefix(limit)
            .map(\.pair)

        let rankedNotes: [LearnedNote]
        if notes.isEmpty {
            rankedNotes = []
        } else {
            let scoredNotes = notes
                .map { (note: $0, s: score($0.text)) }
                .sorted { $0.s > $1.s }
            // Always include the latest high-signal note or top matching notes
            var picked = scoredNotes.filter { $0.s >= 0.12 }.prefix(2).map(\.note)
            if picked.isEmpty, let newest = notes.first {
                picked = [newest]
            }
            rankedNotes = Array(picked)
        }

        return (Array(rankedPairs), rankedNotes)
    }

    // MARK: - ChatML System + RAG + History Prompt Builder (Vikhr-Qwen-2.5-0.5B-instruct)

    public static func buildChatMLPrompt(
        speakerID: String,
        style: Int,
        city: String,
        flow: Flow,
        history: [ChatTurn],
        clientInput: String,
        retrievedPairs: [LearnedPair],
        retrievedNotes: [LearnedNote],
        customIntro: String
    ) -> String {
        let name = managerDisplayName(for: speakerID)
        let styleBlock: String
        switch style {
        case 0:
            styleBlock = "Стиль: МЯГКИЙ и уважительный. На отказ сделай 1 деликатную попытку удержания, если снова откажет — вежливо попрощайся."
        case 2:
            styleBlock = "Стиль: АГРЕССИВНЫЙ ДОЖИМ (уверенный, энергичный). На «нет / не надо / дорого / подумаю» НЕ сдавайся! Удерживай клиента аргументами (цена 100-150 руб/день против потерь при краже, бесплатный выезд инженера на аудит, бесплатное переподключение старых датчиков, КП в WhatsApp без обязательств) до 4 раз."
        default:
            styleBlock = "Стиль: БАЛАНС 50/50. На отказ мягко сними давление и предложи отправить короткий расчёт/КП в WhatsApp или Telegram без обязательств (2 попытки удержания)."
        }

        var contextLines: [String] = []
        if !flow.object.isEmpty { contextLines.append("Объект клиента: \(flow.object)") }
        if !flow.region.isEmpty { contextLines.append("Регион: \(flow.region)") }
        if !city.isEmpty { contextLines.append("Город из заявки: \(city)") }
        if !flow.serviceRequested.isEmpty { contextLines.append("Интересует услуга: \(flow.serviceRequested)") }
        if flow.declineCount > 0 { contextLines.append("Отказов уже было: \(flow.declineCount)") }

        var learningSection = ""
        if !retrievedNotes.isEmpty {
            learningSection += "\nЖивые заметки и стиль самого менеджера (подражай этой манере речи):\n"
            for n in retrievedNotes {
                learningSection += "- \(short(n.text, 220))\n"
            }
        }
        if !retrievedPairs.isEmpty {
            learningSection += "\nПримеры реальных ответов из твоих прошлых звонков:\n"
            for p in retrievedPairs {
                learningSection += "Клиент: «\(short(p.clientPhrase, 100))» -> Твой ответ: «\(short(p.managerReply, 170))»\n"
            }
        }

        let systemPrompt = """
        Ты — \(name), живой опытный менеджер по продажам охранного холдинга «НЕВА». Разговариваешь по телефону с клиентом.
        СТРОГИЕ ПРАВИЛА:
        1. НИКОГДА не говори, что ты ИИ, нейросеть, робот, бот или голосовой ассистент/помощник. Если спросят «вы робот?» — с улыбкой скажи: «Нет, живой человек, \(name) из компании НЕВА!» и вернись к вопросу безопасности.
        2. Отвечай живо, по-человечески, естественно и с эмоцией: 1–2 коротких разговорных предложения (до 220 знаков), без списков, без звёздочек, без скобок и смайликов. Используй приятные живые связки («Понимаю вас», «Отличный вопрос», «Смотрите, как удобно сделаем»).
        3. Если клиент задаёт странный, шуточный или «тупой» вопрос не по теме — НЕ сливайся и НЕ прощайся! Коротко и дружелюбно отреагируй с лёгким юмором и сразу мягко переведи разговор обратно к охране объекта.
        4. Знай продукты «НЕВА»: КТС (тревожная кнопка под кассу/брелок), ОС (охранная сигнализация), КТС+ОС, ОПС (пожарная по нормам МЧС), ГБР (свои экипажи, выезд 5–7 мин), СКУД, видеонаблюдение с телефона, датчики от животных, бесплатное переподключение чужих датчиков за 1 день, рассрочка/аренда оборудования, бесплатный аудит инженера, КП в WhatsApp/Telegram.
        5. Тарифы пультовой охраны бизнеса: Москва и МО от 4500 руб/мес, Санкт-Петербург от 3000 руб/мес, ЮФО от 3500 руб/мес.
        6. \(styleBlock)
        7. Всегда завершай ответ лёгким вопросом или предложением следующего шага (уточнить город/объект, скинуть КП в WhatsApp или передать заявку инженеру на бесплатный расчёт).
        \(contextLines.isEmpty ? "" : "Контекст звонка: " + contextLines.joined(separator: "; "))\(learningSection)
        """

        var prompt = "<|im_start|>system\n\(systemPrompt)<|im_end|>\n"

        // Include recent conversation turns (up to last 6 turns to keep prefill lightning fast < 60ms)
        let recent = history.suffix(6)
        if recent.isEmpty && !customIntro.isEmpty {
            prompt += "<|im_start|>assistant\n\(short(customIntro, 240))<|im_end|>\n"
        } else {
            for turn in recent {
                let roleTag = (turn.role == "user") ? "user" : "assistant"
                prompt += "<|im_start|>\(roleTag)\n\(short(turn.text, 240))<|im_end|>\n"
            }
        }

        prompt += "<|im_start|>user\n\(short(clientInput, 220))<|im_end|>\n<|im_start|>assistant\n"
        return prompt
    }

    // MARK: - Strict Anti-Robot & Conversational Sanitizer

    public static func sanitizeLLMReply(_ raw: String, fallback: String, managerName: String) -> String {
        var s = raw
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "##", with: "")
            .replacingOccurrences(of: "•", with: "")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip leaked speaker prefixes
        for prefix in ["Менеджер:", "Дмитрий:", "Денис:", "Наташа:", "Ассистент:", "Ответ:", "Бот:"] {
            if s.lowercased().hasPrefix(prefix.lowercased()) {
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        // Strip outer quotes if entire reply is wrapped in «...» or "..."
        if (s.hasPrefix("«") && s.hasSuffix("»")) || (s.hasPrefix("\"") && s.hasSuffix("\"")) {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Remove parenthetical stage directions like (улыбается) or [пауза]
        s = s.replacingOccurrences(of: #"\([^)]{1,40}\)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[[^\]]{1,40}\]"#, with: "", options: .regularExpression)
        s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")

        // CRITICAL: Never allow AI/assistant/bot self-identification to leak into speech!
        let lower = s.lowercased()
        let forbidden = [
            "искусственный интеллект", "я ии", "ии-ассистент", "ии ассистент",
            "голосовой помощник", "голосовой ассистент", "виртуальный помощник",
            "я — бот", "я бот", "я робот", "как языковая модель", "я нейросеть",
        ]
        if forbidden.contains(where: { lower.contains($0) }) {
            return fallback
        }

        // Verify valid Russian text (must contain Cyrillic and not degenerate gibberish)
        let cyrillicCount = s.unicodeScalars.filter { $0.value >= 0x0400 && $0.value <= 0x04FF }.count
        guard cyrillicCount >= 12 else {
            return fallback
        }

        // Trim cleanly to at most 3 sentences / 270 characters so phone replies stay punchy & fast
        if s.count > 270 {
            var cut = ""
            var sentences = 0
            for ch in s {
                cut.append(ch)
                if ch == "." || ch == "!" || ch == "?" {
                    sentences += 1
                    if sentences >= 2 && cut.count >= 90 { break }
                }
                if cut.count >= 260 { break }
            }
            s = cut.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.hasSuffix(".") && !s.hasSuffix("!") && !s.hasSuffix("?") {
                s += "."
            }
        }

        // Ensure manager name matches active speaker if model defaulted
        if managerName != "Дмитрий" {
            s = s.replacingOccurrences(of: "Меня зовут Дмитрий", with: "Меня зовут \(managerName)")
        }
        return s
    }

    public static func detectEmotion(reply: String, clientInput: String, fallbackEmotion: EmotionStyle) -> EmotionStyle {
        let r = reply.lowercased()
        let c = clientInput.lowercased()
        if c.contains("дорог") || c.contains("не надо") || c.contains("нет ") || r.contains("понимаю вас") || r.contains("слышу вас") {
            return .empathetic
        }
        if r.contains("отлично!") || r.contains("супер") || r.contains("класс") || r.contains("бесплатн") {
            return .energetic
        }
        if r.contains("давайте") || r.contains("скину") || r.contains("договорились") || r.contains("удобно") {
            return .persuasive
        }
        if r.contains("всего доброго") || r.contains("хорошего дня") || r.contains("извинения") {
            return .calm
        }
        return fallbackEmotion
    }

    // MARK: - Unified Hybrid Decision Engine (Safety + Rule State + 494M LLM Live Generation)

    /// Produces the next conversational turn:
    /// - Enforces immediate stop-list opt-out BEFORE LLM
    /// - Tracks CRM/Excel metadata (object, region, agreed, declineCount, topics)
    /// - Uses 494M Vikhr-Qwen-2.5 LLM with live RAG from uploaded voice notes/calls to generate
    ///   smart, natural, human replies to ANY client input (including unexpected/"stupid" questions!)
    /// - Seamlessly falls back to the 62-step scenario if LLM is disabled or not yet loaded
    public static func decideNextTurn(
        rules: Rules,
        flow: Flow,
        clientInput: String,
        history: [ChatTurn],
        speakerID: String,
        customIntro: String,
        learnedPairs: [LearnedPair],
        learnedNotes: [LearnedNote],
        useLLM: Bool,
        llmGenerator: ((String, Int, Float) -> String?)?
    ) -> SalesLLMDecision {
        // 1. Run deterministic state machine first to extract CRM entities, safety opt-out & fallback step
        let (nextFlow, ruleStep) = rules.next(flow: flow, input: clientInput)

        // 2. Hard compliance opt-out ("не звоните больше / удалите номер") ALWAYS executes instantly without LLM
        if ruleStep.id == "block" {
            return SalesLLMDecision(
                reply: ruleStep.text,
                stepTitle: ruleStep.title,
                endStatus: ruleStep.end,
                emotion: .calm,
                usedLLM: false,
                ragExamplesUsed: 0,
                updatedFlow: nextFlow
            )
        }

        // 3. Final polite wrap-up when client already agreed and says goodbye, or exceeded retention limit
        if ruleStep.id == "thanks" || ruleStep.id == "decline" || ruleStep.id == "goodbye" {
            return SalesLLMDecision(
                reply: ruleStep.text,
                stepTitle: ruleStep.title,
                endStatus: ruleStep.end,
                emotion: ruleStep.emotion,
                usedLLM: false,
                ragExamplesUsed: 0,
                updatedFlow: nextFlow
            )
        }

        // 4. Empty silence on first turn -> opening greeting (exact user-defined starting speech!)
        if flow.last.isEmpty {
            return SalesLLMDecision(
                reply: customIntro.isEmpty ? ruleStep.text : customIntro,
                stepTitle: ruleStep.title,
                endStatus: "",
                emotion: .friendly,
                usedLLM: false,
                ragExamplesUsed: 0,
                updatedFlow: nextFlow
            )
        }

        // 5. Empty silence mid-call -> quick retry/finish without wasting LLM cycle
        if clientInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return SalesLLMDecision(
                reply: ruleStep.text,
                stepTitle: ruleStep.title,
                endStatus: ruleStep.end,
                emotion: ruleStep.emotion,
                usedLLM: false,
                ragExamplesUsed: 0,
                updatedFlow: nextFlow
            )
        }

        // 6. Retrieve top relevant real examples from user's uploaded voice notes & calls (Live RAG!)
        let rag = retrieveRelevantMemory(query: clientInput, pairs: learnedPairs, notes: learnedNotes, limit: 3)
        let ragCount = rag.pairs.count + rag.notes.count

        // Build composed fallback text (in case ruleStep has a service part prefix)
        var fallbackText = ruleStep.text
        if !nextFlow.part.isEmpty, let partStep = findStep(nextFlow.part) {
            fallbackText = partStep.text + " " + ruleStep.text
        }

        // 7. Invoke 494M Russian Sales LLM for live intelligent human response!
        if useLLM, let generate = llmGenerator {
            let prompt = buildChatMLPrompt(
                speakerID: speakerID,
                style: rules.style,
                city: rules.city,
                flow: nextFlow,
                history: history,
                clientInput: clientInput,
                retrievedPairs: rag.pairs,
                retrievedNotes: rag.notes,
                customIntro: customIntro
            )
            let temp: Float = rules.style == 2 ? 0.58 : 0.48
            if let raw = generate(prompt, 96, temp), !raw.isEmpty {
                let mgrName = managerDisplayName(for: speakerID)
                let clean = sanitizeLLMReply(raw, fallback: fallbackText, managerName: mgrName)
                let usedRealLLM = (clean != fallbackText)
                let emotion = detectEmotion(reply: clean, clientInput: clientInput, fallbackEmotion: ruleStep.emotion)

                // If ruleStep was "retry"/"finish" because the client asked an off-script/"stupid" question,
                // keep the dialog ALIVE instead of dropping!
                var liveFlow = nextFlow
                var endStatus = ruleStep.end
                var title = usedRealLLM ? "Живой ИИ (494M)" : ruleStep.title
                if usedRealLLM && (ruleStep.id == "retry" || ruleStep.id == "finish" || ruleStep.id == "unknown") {
                    endStatus = ""
                    liveFlow.repeated = false
                    if liveFlow.last == "finish" { liveFlow.last = "ask" }
                    title = "Живой ИИ · Нестандартный вопрос"
                } else if usedRealLLM && ruleStep.group == "Удержание" {
                    title = "Живой ИИ · Удержание"
                } else if usedRealLLM && !ruleStep.end.isEmpty && ruleStep.id == "lead" {
                    title = "Живой ИИ · Заявка"
                }

                return SalesLLMDecision(
                    reply: clean,
                    stepTitle: title,
                    endStatus: endStatus,
                    emotion: emotion,
                    usedLLM: usedRealLLM,
                    ragExamplesUsed: ragCount,
                    updatedFlow: liveFlow
                )
            }
        }

        // 8. Graceful fallback to 62-step scenario if LLM is still loading or turned off
        return SalesLLMDecision(
            reply: fallbackText,
            stepTitle: ruleStep.title,
            endStatus: ruleStep.end,
            emotion: ruleStep.emotion,
            usedLLM: false,
            ragExamplesUsed: ragCount,
            updatedFlow: nextFlow
        )
    }
}
