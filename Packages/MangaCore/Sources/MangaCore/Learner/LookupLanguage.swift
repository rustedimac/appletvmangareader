import Foundation

/// The language Look Up shows its results in (docs/LOOKUP.md, "Target
/// language"): sentence translations, dictionary meanings and the panel's
/// own labels. Stored per series in `ReaderSettings.lookUpLanguage` with a
/// profile default; empty follows the device.
public enum LookupLanguage {
    /// The setting's value for "follow the device".
    public static let device = ""

    /// Languages offered when the system's own list isn't known (the
    /// simulator, or before it answers): what Apple's Translation framework
    /// translates Japanese into on iOS 18, plus the other JMdict meaning
    /// languages. The app adds whatever `LanguageAvailability` reports.
    public static let knownTargets: [String] = [
        "en", "ar", "zh-Hans", "zh-Hant", "nl", "fr", "de", "hi", "hu", "id", "it", "ko",
        "mn", "pl", "pt", "ru", "sl", "es", "sv", "th", "tr", "uk", "vi",
    ]

    /// The languages with dictionary meanings (each its own download,
    /// `learner-gloss-<code>`), by their ISO 639-2/B codes: JMdict's own, and
    /// Korean from the Basic Korean Dictionary (KRDict), whose Korean words
    /// list their Japanese equivalents (tools/learner-dict/build.py --krdict);
    /// Chinese, both scripts, from Chinese Wiktionary (`LookupChineseScript`).
    public static let jmdictCodes: [String: String] = [
        "en": "eng", "nl": "dut", "fr": "fre", "de": "ger", "hu": "hun",
        "ru": "rus", "sl": "slv", "es": "spa", "sv": "swe", "ko": "kor",
        // Through Korean (KRDict): each meaning names the Korean word it came through.
        "vi": "vie", "th": "tha", "id": "ind", "mn": "mon", "ar": "ara",
        // Chinese Wiktionary (build.py --zhwikt): one file, shown in the reader's script.
        "zh-Hans": "zho", "zh-Hant": "zho",
    ]

    /// "de-AT" → "de", "zh-TW" → "zh-Hant", "zh-Hans-CN" → "zh-Hans": the
    /// form the setting stores. Chinese keeps its script; everything else
    /// is its language code.
    public static func normalized(_ identifier: String) -> String {
        let cleaned = identifier.replacingOccurrences(of: "_", with: "-")
        let parts = cleaned.split(separator: "-").map(String.init)
        guard let first = parts.first?.lowercased(), !first.isEmpty else { return identifier }
        guard first == "zh" else { return first }
        if parts.dropFirst().contains(where: { $0.caseInsensitiveCompare("Hant") == .orderedSame }) { return "zh-Hant" }
        if parts.dropFirst().contains(where: { $0.caseInsensitiveCompare("Hans") == .orderedSame }) { return "zh-Hans" }
        let traditional = ["TW", "HK", "MO"]
        return parts.dropFirst().contains(where: { traditional.contains($0.uppercased()) }) ? "zh-Hant" : "zh-Hans"
    }

    /// The language to show: the setting, or the first preferred language
    /// that isn't Japanese (there is nothing to translate Japanese into
    /// Japanese); English when nothing else fits.
    public static func resolve(_ setting: String, preferred: [String] = Locale.preferredLanguages) -> String {
        if !setting.isEmpty {
            let chosen = normalized(setting)
            return chosen == "ja" ? "en" : chosen
        }
        for identifier in preferred {
            let language = normalized(identifier)
            if language != "ja" { return language }
        }
        return "en"
    }

    /// The meanings file's code for a language, nil when no dictionary has meanings in it.
    public static func jmdictCode(for language: String) -> String? { jmdictCodes[normalized(language)] }

    /// "German", in `locale`'s language.
    public static func name(_ language: String, in locale: Locale = .current) -> String {
        let name = locale.localizedString(forIdentifier: language) ?? language
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "Deutsch": the language's name in itself.
    public static func autonym(_ language: String) -> String {
        name(language, in: Locale(identifier: language))
    }

    /// The language button's label beside Translate Sentence: the autonym
    /// when short ("Deutsch", "한국어"), otherwise the code ("NL").
    public static func shortLabel(_ language: String) -> String {
        let own = autonym(language)
        if own.count <= 8 { return own }
        return normalized(language).uppercased()
    }

    /// The targets to offer: `available` (the system's list, any form) and
    /// the known ones, minus Japanese, sorted by name in `locale`.
    public static func targets(available: [String] = [], locale: Locale = .current) -> [String] {
        var seen: Set<String> = ["ja"]
        let all = (available + knownTargets).map(normalized).filter { seen.insert($0).inserted }
        return all.sorted { name($0, in: locale).localizedCompare(name($1, in: locale)) == .orderedAscending }
    }
}

/// Chinese meanings come from Chinese Wiktionary, whose pages mix
/// simplified and traditional characters: the card shows them in the
/// reader's script, converted on the device (ICU's transforms, no data of
/// our own). Character by character, so a rare traditional form can come
/// out as its most common one.
public enum LookupChineseScript: String, Sendable {
    case simplified = "zh-Hans", traditional = "zh-Hant"

    /// The script a target language reads, nil for any other language.
    public init?(target: String) { self.init(rawValue: LookupLanguage.normalized(target)) }

    public func convert(_ text: String) -> String {
        #if canImport(Darwin)
        let transform = StringTransform(self == .simplified ? "Traditional-Simplified" : "Simplified-Traditional")
        return text.applyingTransform(transform, reverse: false) ?? text
        #else
        return text
        #endif
    }
}

/// The Look Up panel's words in the target language. English is the base;
/// the panel is translated into the JMdict meaning languages and a few of
/// the most used translation targets (`LookupText.languages`). Others show
/// English labels (said in docs/LOOKUP.md).
public struct LookupText: Sendable, Equatable {
    public enum Key: String, CaseIterable, Sendable {
        case speak, translateSentence, machineTranslation, translateFailed, translateOffline, translateUnsupported
        case commonWord, jlpt, jlptNote, couldAlsoBe, strokes, grade, secondary
        case language, deviceLanguage, forThisSeries, useForAll
        case meaningsEnglishOnly, meaningsMissingForWord, meaningsNotDownloaded, downloadMeanings, downloading
        case translateMeanings, close, copySentence, kanjiInEnglish
        case kanjiOnReadings, kanjiKunReadings, kanjiWords, kanjiStrokeOrder, replay
        case saveWord, savePhrase, saved, addThisPage
        case inThisSentence, otherMeanings, pickedByGrammar, pickedByTranslation, pickedByModel, anyOfThese
        case notInDictionary, misreadMended, englishMeanings, noDictionaryInLanguage, viaKorean
        case koreanMeaningsNotDownloaded, koreanMeaningMissing, koreanBeginner, koreanIntermediate, koreanAdvanced
        case wordColors, wordColorsJLPT, wordColorsPartOfSpeech, notInDictionaryShort, posNoun, posVerb, posAdjective, posAdverb
        case share, sharePanel, shareText, cancel, shareSentence, shareWord
    }

    /// The panel languages, in the table's column order.
    public static let languages = ["en", "de", "fr", "es", "nl", "sv", "ru", "hu", "sl", "it", "pt", "ko", "zh-Hans", "zh-Hant"]

    /// The column used: the target when the table has it, else English.
    public let language: String

    public init(_ target: String) {
        let normalized = LookupLanguage.normalized(target)
        language = Self.languages.contains(normalized) ? normalized : "en"
    }

    /// True when the panel's words are in the target language (not English for want of a translation).
    public static func covers(_ target: String) -> Bool { languages.contains(LookupLanguage.normalized(target)) }

    public func callAsFunction(_ key: Key, _ arguments: String...) -> String {
        Self.fill(Self.table[key.rawValue]?[column] ?? key.rawValue, arguments)
    }

    private var column: Int { Self.languages.firstIndex(of: language) ?? 0 }

    private static func fill(_ format: String, _ arguments: [String]) -> String {
        var out = format
        for argument in arguments {
            guard let range = out.range(of: "%@") else { break }
            out.replaceSubrange(range, with: argument)
        }
        return out
    }

    /// A part-of-speech name or usage note from `PartOfSpeechNames`
    /// ("godan verb (行く)", "usually written in kana") in this language.
    /// Unknown words stay as they are.
    public func term(_ english: String) -> String {
        if language == "en" { return english }
        if let row = Self.table[english] { return row[column] }
        // "godan verb (行く)", "godan verb (irregular)": the name, then its note.
        if english.hasSuffix(")"), let open = english.range(of: " (", options: .backwards) {
            let base = String(english[..<open.lowerBound])
            let note = String(english[open.upperBound..<english.index(before: english.endIndex)])
            return term(base) + " (" + (Self.table[note]?[column] ?? note) + ")"
        }
        // "な-adjective", "と-adverb", "する verb", "irregular ぬ verb".
        for (suffix, template, prefix) in [("-adjective", "%@-adjective", ""), ("-adverb", "%@-adverb", ""),
                                           (" verb", "irregular %@ verb", "irregular "), (" verb", "%@ verb", "")] {
            guard english.hasSuffix(suffix), english.hasPrefix(prefix) else { continue }
            let word = String(english.dropFirst(prefix.count).dropLast(suffix.count))
            guard !word.isEmpty, word.unicodeScalars.allSatisfy({ $0.value > 0x2FFF }), let row = Self.table[template] else { continue }
            return Self.fill(row[column], [word])
        }
        return english
    }

    // MARK: Table

    /// key | en | de | fr | es | nl | sv | ru | hu | sl | it | pt | ko | zh-Hans | zh-Hant.
    /// Part-of-speech names and notes are keyed by their English text. A
    /// plain string, parsed once, so the compiler doesn't type-check a
    /// thousand literals.
    static let table: [String: [String]] = {
        var rows: [String: [String]] = [:]
        for line in source.split(separator: "\n") {
            let cells = line.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count == languages.count + 1 else { continue }
            rows[cells[0]] = Array(cells.dropFirst())
        }
        return rows
    }()

    /// Rows that don't have one cell per language (a test checks it's empty).
    static var malformedRows: [String] {
        source.split(separator: "\n").map(String.init).filter {
            !$0.trimmingCharacters(in: .whitespaces).isEmpty
                && $0.split(separator: "|", omittingEmptySubsequences: false).count != languages.count + 1
        }
    }

    private static let source = """
    speak | Speak | Vorlesen | Écouter | Escuchar | Voorlezen | Läs upp | Озвучить | Felolvasás | Preberi | Ascolta | Ouvir | 듣기 | 朗读 | 朗讀
    translateSentence | Translate Sentence | Satz übersetzen | Traduire la phrase | Traducir frase | Zin vertalen | Översätt mening | Перевести фразу | Mondat fordítása | Prevedi stavek | Traduci frase | Traduzir frase | 문장 번역 | 翻译句子 | 翻譯句子
    machineTranslation | Machine translation | Maschinelle Übersetzung | Traduction automatique | Traducción automática | Machinevertaling | Maskinöversättning | Машинный перевод | Gépi fordítás | Strojni prevod | Traduzione automatica | Tradução automática | 기계 번역 | 机器翻译 | 機器翻譯
    translateFailed | Couldn't translate this sentence. | Dieser Satz konnte nicht übersetzt werden. | Impossible de traduire cette phrase. | No se pudo traducir esta frase. | Deze zin kon niet worden vertaald. | Det gick inte att översätta meningen. | Не удалось перевести эту фразу. | Nem sikerült lefordítani ezt a mondatot. | Stavka ni bilo mogoče prevesti. | Impossibile tradurre questa frase. | Não foi possível traduzir esta frase. | 이 문장을 번역할 수 없습니다. | 无法翻译这句话。 | 無法翻譯這句話。
    translateOffline | The translation language isn't downloaded yet. Connect to the internet once and try again. | Die Übersetzungssprache ist noch nicht geladen. Stelle einmal eine Internetverbindung her und versuche es erneut. | La langue de traduction n'est pas encore téléchargée. Connectez-vous une fois à Internet, puis réessayez. | El idioma de traducción aún no se ha descargado. Conéctate a internet una vez y vuelve a intentarlo. | De vertaaltaal is nog niet gedownload. Maak één keer verbinding met internet en probeer het opnieuw. | Översättningsspråket har inte hämtats än. Anslut till internet en gång och försök igen. | Язык перевода ещё не загружен. Подключитесь к интернету и повторите попытку. | A fordítási nyelv még nincs letöltve. Csatlakozz egyszer az internethez, majd próbáld újra. | Jezik prevoda še ni prenesen. Enkrat se povežite z internetom in poskusite znova. | La lingua di traduzione non è ancora scaricata. Connettiti a internet una volta e riprova. | O idioma de tradução ainda não foi baixado. Conecte-se à internet uma vez e tente novamente. | 번역 언어가 아직 다운로드되지 않았습니다. 인터넷에 한 번 연결한 후 다시 시도하세요. | 尚未下载翻译语言。请连接一次互联网后重试。 | 尚未下載翻譯語言。請連接一次網際網路後再試一次。
    translateUnsupported | This device can't translate Japanese into this language. | Dieses Gerät kann Japanisch nicht in diese Sprache übersetzen. | Cet appareil ne peut pas traduire le japonais dans cette langue. | Este dispositivo no puede traducir del japonés a este idioma. | Dit apparaat kan Japans niet naar deze taal vertalen. | Den här enheten kan inte översätta japanska till det här språket. | Это устройство не может переводить с японского на этот язык. | Ez az eszköz nem tud japánról erre a nyelvre fordítani. | Ta naprava ne more prevajati iz japonščine v ta jezik. | Questo dispositivo non può tradurre dal giapponese in questa lingua. | Este dispositivo não pode traduzir do japonês para este idioma. | 이 기기에서는 일본어를 이 언어로 번역할 수 없습니다. | 此设备无法将日语翻译成这种语言。 | 此裝置無法將日文翻譯成這種語言。
    commonWord | Common word | Häufiges Wort | Mot courant | Palabra común | Veelgebruikt woord | Vanligt ord | Частое слово | Gyakori szó | Pogosta beseda | Parola comune | Palavra comum | 자주 쓰는 단어 | 常用词 | 常用詞
    jlpt | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@ | JLPT N%@
    jlptNote | The JLPT hasn't published official word lists since 2010. These levels come from Jonathan Waller's lists. | Die JLPT veröffentlicht seit 2010 keine offiziellen Wortlisten. Diese Stufen stammen aus den Listen von Jonathan Waller. | Le JLPT ne publie plus de listes officielles de vocabulaire depuis 2010. Ces niveaux viennent des listes de Jonathan Waller. | El JLPT no publica listas oficiales de vocabulario desde 2010. Estos niveles proceden de las listas de Jonathan Waller. | De JLPT publiceert sinds 2010 geen officiële woordenlijsten. Deze niveaus komen uit de lijsten van Jonathan Waller. | JLPT har inte publicerat officiella ordlistor sedan 2010. Nivåerna kommer från Jonathan Wallers listor. | С 2010 года JLPT не публикует официальных списков слов. Эти уровни взяты из списков Джонатана Уоллера. | A JLPT 2010 óta nem ad ki hivatalos szólistákat. Ezek a szintek Jonathan Waller listáiból származnak. | JLPT od leta 2010 ne objavlja uradnih seznamov besed. Te ravni izhajajo iz seznamov Jonathana Wallerja. | Dal 2010 il JLPT non pubblica elenchi ufficiali di vocaboli. Questi livelli vengono dagli elenchi di Jonathan Waller. | O JLPT não publica listas oficiais de vocabulário desde 2010. Estes níveis vêm das listas de Jonathan Waller. | JLPT는 2010년 이후 공식 단어 목록을 발표하지 않습니다. 이 급수는 Jonathan Waller의 목록을 따릅니다. | 自2010年起，JLPT不再公布官方词汇表。这些级别来自Jonathan Waller的词表。 | 自2010年起，JLPT不再公布官方詞彙表。這些級別來自Jonathan Waller的詞表。
    couldAlsoBe | Could also be | Könnte auch sein | Peut aussi être | También podría ser | Kan ook zijn | Kan också vara | Также может быть | Lehet még | Lahko je tudi | Potrebbe anche essere | Também pode ser | 다른 가능성 | 也可能是 | 也可能是
    strokes | %@ strokes | %@ Striche | %@ traits | %@ trazos | %@ streken | %@ streck | черт: %@ | %@ vonás | potez: %@ | %@ tratti | %@ traços | %@획 | %@画 | %@畫
    grade | taught in grade %@ | in Klasse %@ gelernt | appris en année %@ du primaire | se enseña en %@.º de primaria | geleerd in leerjaar %@ | lärs ut i årskurs %@ | изучается в %@ классе | %@. osztályban tanítják | poučujejo v %@. razredu | insegnato al %@° anno di scuola | ensinado no %@º ano | 초등 %@학년 | 小学%@年级 | 小學%@年級
    secondary | taught in secondary school | in der Mittelstufe gelernt | appris au collège | se enseña en secundaria | geleerd op de middelbare school | lärs ut på högstadiet | изучается в средней школе | középiskolában tanítják | poučujejo v srednji šoli | insegnato alle medie | ensinado no ensino secundário | 중학교 이상에서 학습 | 中学阶段学习 | 中學階段學習
    language | Language | Sprache | Langue | Idioma | Taal | Språk | Язык | Nyelv | Jezik | Lingua | Idioma | 언어 | 语言 | 語言
    deviceLanguage | Device Language | Gerätesprache | Langue de l'appareil | Idioma del dispositivo | Apparaattaal | Enhetens språk | Язык устройства | Eszköz nyelve | Jezik naprave | Lingua del dispositivo | Idioma do dispositivo | 기기 언어 | 设备语言 | 裝置語言
    forThisSeries | Language for This Series | Sprache für diese Serie | Langue pour cette série | Idioma para esta serie | Taal voor deze serie | Språk för den här serien | Язык для этой серии | Nyelv ehhez a sorozathoz | Jezik za to serijo | Lingua per questa serie | Idioma para esta série | 이 시리즈의 언어 | 此系列的语言 | 此系列的語言
    useForAll | Use %@ for All Series | %@ für alle Serien verwenden | Utiliser %@ pour toutes les séries | Usar %@ en todas las series | %@ voor alle series gebruiken | Använd %@ för alla serier | Использовать %@ для всех серий | %@ minden sorozathoz | Uporabi %@ za vse serije | Usa %@ per tutte le serie | Usar %@ em todas as séries | 모든 시리즈에 %@ 사용 | 所有系列都使用%@ | 所有系列都使用%@
    meaningsEnglishOnly | The dictionary has no meanings in this language, so they are in English. | Das Wörterbuch hat keine Bedeutungen in dieser Sprache, daher auf Englisch. | Le dictionnaire n'a pas de définitions dans cette langue : elles sont en anglais. | El diccionario no tiene significados en este idioma, así que están en inglés. | Het woordenboek heeft geen betekenissen in deze taal, dus ze staan in het Engels. | Ordboken har inga betydelser på det här språket, så de visas på engelska. | В словаре нет значений на этом языке, поэтому они на английском. | A szótárban nincsenek jelentések ezen a nyelven, ezért angolul látod őket. | Slovar nima pomenov v tem jeziku, zato so v angleščini. | Il dizionario non ha significati in questa lingua, quindi sono in inglese. | O dicionário não tem significados neste idioma, então aparecem em inglês. | 사전에 이 언어의 뜻이 없어 영어로 표시합니다. | 词典没有这种语言的释义，因此显示英文。 | 字典沒有這種語言的釋義，因此顯示英文。
    meaningsMissingForWord | No meaning in this language for this word; English shown. | Für dieses Wort gibt es keine Bedeutung in dieser Sprache; Englisch wird gezeigt. | Pas de définition dans cette langue pour ce mot : affichage en anglais. | Esta palabra no tiene significado en este idioma; se muestra en inglés. | Geen betekenis in deze taal voor dit woord; Engels getoond. | Ordet saknar betydelse på det här språket; engelska visas. | Для этого слова нет значения на этом языке; показан английский. | Ennek a szónak nincs jelentése ezen a nyelven; angolul látható. | Ta beseda nima pomena v tem jeziku; prikazana je angleščina. | Nessun significato in questa lingua per questa parola; mostrato in inglese. | Sem significado neste idioma para esta palavra; mostrado em inglês. | 이 단어는 이 언어의 뜻이 없어 영어로 표시합니다. | 此词没有这种语言的释义，显示英文。 | 此詞沒有這種語言的釋義，顯示英文。
    meaningsNotDownloaded | Meanings in this language are a separate download. English until then. | Bedeutungen in dieser Sprache werden separat geladen. Bis dahin Englisch. | Les définitions dans cette langue se téléchargent à part. En anglais en attendant. | Los significados en este idioma se descargan aparte. Hasta entonces, en inglés. | Betekenissen in deze taal zijn een aparte download. Tot dan Engels. | Betydelser på det här språket hämtas separat. Till dess engelska. | Значения на этом языке загружаются отдельно. Пока на английском. | Az ezen a nyelvű jelentések külön tölthetők le. Addig angolul. | Pomeni v tem jeziku so ločen prenos. Do takrat v angleščini. | I significati in questa lingua si scaricano a parte. Fino ad allora in inglese. | Os significados neste idioma são um download separado. Até lá, em inglês. | 이 언어의 뜻은 따로 다운로드합니다. 그 전까지는 영어입니다. | 这种语言的释义需单独下载，下载前显示英文。 | 這種語言的釋義需另外下載，下載前顯示英文。
    downloadMeanings | Download Meanings (%@) | Bedeutungen laden (%@) | Télécharger les définitions (%@) | Descargar significados (%@) | Betekenissen downloaden (%@) | Hämta betydelser (%@) | Загрузить значения (%@) | Jelentések letöltése (%@) | Prenesi pomene (%@) | Scarica significati (%@) | Baixar significados (%@) | 뜻 다운로드 (%@) | 下载释义（%@） | 下載釋義（%@）
    downloading | Downloading… | Wird geladen … | Téléchargement… | Descargando… | Downloaden… | Hämtar … | Загрузка… | Letöltés… | Prenašanje … | Download in corso… | Baixando… | 다운로드 중… | 正在下载… | 正在下載…
    translateMeanings | Translate Meanings | Bedeutungen übersetzen | Traduire les définitions | Traducir significados | Betekenissen vertalen | Översätt betydelser | Перевести значения | Jelentések fordítása | Prevedi pomene | Traduci significati | Traduzir significados | 뜻 번역 | 翻译释义 | 翻譯釋義
    close | Close Look Up | Nachschlagen schließen | Fermer la recherche | Cerrar consulta | Opzoeken sluiten | Stäng uppslag | Закрыть словарь | Szótár bezárása | Zapri iskanje | Chiudi ricerca | Fechar consulta | 찾아보기 닫기 | 关闭查词 | 關閉查詞
    share | Share | Teilen | Partager | Compartir | Delen | Dela | Поделиться | Megosztás | Deli | Condividi | Compartilhar | 공유 | 共享 | 分享
    sharePanel | Share Panel | Panel teilen | Partager la case | Compartir viñeta | Paneel delen | Dela ruta | Поделиться кадром | Képkocka megosztása | Deli okvir | Condividi vignetta | Compartilhar quadro | 컷 공유 | 共享分格 | 分享分格
    shareText | Share Text | Text teilen | Partager le texte | Compartir texto | Tekst delen | Dela text | Поделиться текстом | Szöveg megosztása | Deli besedilo | Condividi testo | Compartilhar texto | 텍스트 공유 | 共享文本 | 分享文字
    cancel | Cancel | Abbrechen | Annuler | Cancelar | Annuleren | Avbryt | Отменить | Mégsem | Prekliči | Annulla | Cancelar | 취소 | 取消 | 取消
    shareSentence | Sentence | Satz | Phrase | Frase | Zin | Mening | Фраза | Mondat | Stavek | Frase | Frase | 문장 | 句子 | 句子
    shareWord | Word | Wort | Mot | Palabra | Woord | Ord | Слово | Szó | Beseda | Parola | Palavra | 단어 | 单词 | 單字
    copySentence | Copy Sentence | Satz kopieren | Copier la phrase | Copiar frase | Zin kopiëren | Kopiera mening | Скопировать фразу | Mondat másolása | Kopiraj stavek | Copia frase | Copiar frase | 문장 복사 | 拷贝句子 | 拷貝句子
    saveWord | Save Word | Wort speichern | Enregistrer le mot | Guardar palabra | Woord bewaren | Spara ord | Сохранить слово | Szó mentése | Shrani besedo | Salva parola | Salvar palavra | 단어 저장 | 保存单词 | 儲存單字
    savePhrase | Save Phrase | Satz speichern | Enregistrer la phrase | Guardar frase | Zin bewaren | Spara fras | Сохранить фразу | Kifejezés mentése | Shrani frazo | Salva frase | Salvar frase | 표현 저장 | 保存短句 | 儲存短句
    saved | Saved | Gespeichert | Enregistré | Guardado | Bewaard | Sparat | Сохранено | Mentve | Shranjeno | Salvato | Salvo | 저장됨 | 已保存 | 已儲存
    addThisPage | Add This Page | Diese Seite hinzufügen | Ajouter cette page | Añadir esta página | Deze pagina toevoegen | Lägg till den här sidan | Добавить эту страницу | Oldal hozzáadása | Dodaj to stran | Aggiungi questa pagina | Adicionar esta página | 이 페이지 추가 | 添加此页 | 加入此頁
    notInDictionary | Not in the dictionary: a name, a rare word, or text misread from the page. | Nicht im Wörterbuch: ein Name, ein seltenes Wort oder falsch von der Seite gelesener Text. | Absent du dictionnaire : un nom, un mot rare ou un texte mal lu sur la page. | No está en el diccionario: un nombre, una palabra rara o texto mal leído de la página. | Niet in het woordenboek: een naam, een zeldzaam woord of verkeerd gelezen tekst. | Finns inte i ordboken: ett namn, ett ovanligt ord eller text som lästs fel från sidan. | Нет в словаре: имя, редкое слово или неверно распознанный текст. | Nincs a szótárban: név, ritka szó vagy az oldalról rosszul olvasott szöveg. | Ni v slovarju: ime, redka beseda ali napačno prebrano besedilo s strani. | Non è nel dizionario: un nome, una parola rara o testo letto male dalla pagina. | Não está no dicionário: um nome, uma palavra rara ou texto lido errado da página. | 사전에 없는 말입니다. 이름, 드문 단어, 또는 페이지에서 잘못 읽은 글자일 수 있습니다. | 词典中没有：可能是名字、罕见词，或从页面误读的文字。 | 字典中沒有：可能是名字、罕見詞，或從頁面誤讀的文字。
    misreadMended | The page was read as %@; its furigana %@ shows this word. | Die Seite wurde als %@ gelesen; die Furigana %@ zeigen dieses Wort. | La page a été lue comme %@ ; ses furigana %@ indiquent ce mot. | La página se leyó como %@; su furigana %@ indica esta palabra. | De pagina werd gelezen als %@; de furigana %@ wijst op dit woord. | Sidan lästes som %@; dess furigana %@ visar det här ordet. | На странице распознано %@; фуригана %@ указывает на это слово. | Az oldalt %@ alakban olvastuk; a furigana (%@) ezt a szót mutatja. | Stran je bila prebrana kot %@; furigana %@ kaže to besedo. | La pagina è stata letta come %@; il furigana %@ indica questa parola. | A página foi lida como %@; o furigana %@ indica esta palavra. | 페이지에서 %@(으)로 읽혔지만, 후리가나 %@에 따라 이 단어로 고쳤습니다. | 页面识别为 %@；注音假名 %@ 表明是这个词。 | 頁面辨識為 %@；注音假名 %@ 表明是這個詞。
    englishMeanings | English meanings | Englische Bedeutungen | Définitions en anglais | Significados en inglés | Engelse betekenissen | Engelska betydelser | Значения на английском | Angol jelentések | Angleški pomeni | Significati in inglese | Significados em inglês | 영어 뜻 | 英文释义 | 英文釋義
    noDictionaryInLanguage | There is no %@ dictionary for Japanese yet, so these meanings are translated on this device from English. | Es gibt noch kein Japanisch-Wörterbuch auf %@, daher werden diese Bedeutungen auf diesem Gerät aus dem Englischen übersetzt. | Il n'existe pas encore de dictionnaire japonais en %@ : ces définitions sont traduites de l'anglais sur cet appareil. | Aún no hay un diccionario japonés en %@, así que estos significados se traducen del inglés en este dispositivo. | Er is nog geen Japans woordenboek in het %@, dus deze betekenissen worden op dit apparaat uit het Engels vertaald. | Det finns ännu ingen japansk ordbok på %@, så betydelserna översätts från engelska på den här enheten. | Японского словаря на языке «%@» пока нет, поэтому значения переведены с английского на этом устройстве. | Még nincs japán szótár %@ nyelven, ezért ezek a jelentések angolból fordítódnak ezen az eszközön. | Japonskega slovarja v jeziku %@ še ni, zato so pomeni prevedeni iz angleščine na tej napravi. | Non esiste ancora un dizionario giapponese in %@, quindi questi significati sono tradotti dall'inglese su questo dispositivo. | Ainda não há um dicionário japonês em %@, então estes significados são traduzidos do inglês neste aparelho. | 아직 일본어-%@ 사전이 없어, 이 뜻은 이 기기에서 영어를 번역한 것입니다. | 目前还没有日语-%@词典，这些释义是在本设备上从英文翻译的。 | 目前還沒有日語-%@字典，這些釋義是在本裝置上從英文翻譯的。
    viaKorean | via Korean %@ | über Koreanisch %@ | via le coréen %@ | a través del coreano %@ | via het Koreaans %@ | via koreanska %@ | через корейский %@ | koreain keresztül: %@ | prek korejščine %@ | tramite il coreano %@ | via coreano %@ | 한국어 %@ 경유 | 经由韩语 %@ | 經由韓語 %@
    koreanMeaningsNotDownloaded | Meanings in this language are a separate download. Korean definitions until then. | Bedeutungen in dieser Sprache werden separat geladen. Bis dahin koreanische Erklärungen. | Les définitions dans cette langue sont un téléchargement à part. D'ici là, les définitions en coréen. | Los significados en este idioma se descargan aparte. Hasta entonces, definiciones en coreano. | Betekenissen in deze taal zijn een aparte download. Tot dan Koreaanse uitleg. | Betydelser på det här språket hämtas separat. Till dess koreanska förklaringar. | Значения на этом языке загружаются отдельно. Пока — корейские толкования. | Az ezen a nyelven írt jelentések külön letöltések. Addig koreai magyarázatok. | Pomeni v tem jeziku so ločen prenos. Do takrat korejske razlage. | I significati in questa lingua sono un download a parte. Fino ad allora, definizioni in coreano. | Os significados neste idioma são um download à parte. Até lá, definições em coreano. | 이 언어의 뜻은 따로 내려받아야 합니다. 그때까지는 한국어 뜻풀이를 보여 줍니다. | 该语言的释义需单独下载。在此之前显示韩语释义。 | 該語言的釋義需另外下載。在此之前顯示韓語釋義。
    koreanMeaningMissing | No meaning in this language for this word; the Korean definition is shown. | Für dieses Wort gibt es keine Bedeutung in dieser Sprache; die koreanische Erklärung wird gezeigt. | Pas de définition dans cette langue pour ce mot ; la définition en coréen est affichée. | No hay significado en este idioma para esta palabra; se muestra la definición en coreano. | Geen betekenis in deze taal voor dit woord; de Koreaanse uitleg staat erbij. | Ingen betydelse på det här språket för ordet; den koreanska förklaringen visas. | Для этого слова нет значения на этом языке; показано корейское толкование. | Ennek a szónak nincs jelentése ezen a nyelven; a koreai magyarázat látható. | Za to besedo ni pomena v tem jeziku; prikazana je korejska razlaga. | Nessun significato in questa lingua per questa parola; è mostrata la definizione in coreano. | Sem significado neste idioma para esta palavra; mostra-se a definição em coreano. | 이 단어는 이 언어의 뜻이 없어 한국어 뜻풀이를 보여 줍니다. | 该词没有此语言的释义，显示韩语释义。 | 該詞沒有此語言的釋義，顯示韓語釋義。
    koreanBeginner | Beginner | Anfänger | Débutant | Principiante | Beginner | Nybörjare | Начальный | Kezdő | Začetna | Principiante | Iniciante | 초급 | 初级 | 初級
    koreanIntermediate | Intermediate | Mittelstufe | Intermédiaire | Intermedio | Gevorderd | Mellannivå | Средний | Középhaladó | Srednja | Intermedio | Intermediário | 중급 | 中级 | 中級
    koreanAdvanced | Advanced | Fortgeschritten | Avancé | Avanzado | Vergevorderd | Avancerad | Продвинутый | Haladó | Napredna | Avanzato | Avançado | 고급 | 高级 | 高級
    verb | verb | Verb | verbe | verbo | werkwoord | verb | глагол | ige | glagol | verbo | verbo | 동사 | 动词 | 動詞
    adjective | adjective | Adjektiv | adjectif | adjetivo | bijvoeglijk naamwoord | adjektiv | прилагательное | melléknév | pridevnik | aggettivo | adjetivo | 형용사 | 形容词 | 形容詞
    bound noun | bound noun | gebundenes Nomen | nom dépendant | sustantivo dependiente | gebonden zelfstandig naamwoord | bundet substantiv | зависимое существительное | kötött főnév | vezani samostalnik | nome dipendente | substantivo dependente | 의존 명사 | 依存名词 | 依存名詞
    ending | ending | Endung | terminaison | terminación | uitgang | ändelse | окончание | végződés | končnica | desinenza | terminação | 어미 | 词尾 | 詞尾
    affix | affix | Affix | affixe | afijo | affix | affix | аффикс | toldalék | pripona | affisso | afixo | 접사 | 词缀 | 詞綴
    wordColors | Word colors | Wortfarben | Couleurs des mots | Colores de palabras | Woordkleuren | Ordfärger | Цвета слов | Szószínek | Barve besed | Colori delle parole | Cores das palavras | 단어 색 | 词语颜色 | 詞語顏色
    wordColorsJLPT | Word colors: JLPT level | Wortfarben: JLPT-Stufe | Couleurs des mots : niveau JLPT | Colores de palabras: nivel JLPT | Woordkleuren: JLPT-niveau | Ordfärger: JLPT-nivå | Цвета слов: уровень JLPT | Szószínek: JLPT-szint | Barve besed: raven JLPT | Colori delle parole: livello JLPT | Cores das palavras: nível JLPT | 단어 색: JLPT 급수 | 词语颜色：JLPT 级别 | 詞語顏色：JLPT 級別
    wordColorsPartOfSpeech | Word colors: part of speech | Wortfarben: Wortart | Couleurs des mots : classe grammaticale | Colores de palabras: categoría gramatical | Woordkleuren: woordsoort | Ordfärger: ordklass | Цвета слов: часть речи | Szószínek: szófaj | Barve besed: besedna vrsta | Colori delle parole: parte del discorso | Cores das palavras: classe gramatical | 단어 색: 품사 | 词语颜色：词性 | 詞語顏色：詞性
    notInDictionaryShort | Not in the dictionary | Nicht im Wörterbuch | Absent du dictionnaire | No está en el diccionario | Niet in het woordenboek | Finns inte i ordboken | Нет в словаре | Nincs a szótárban | Ni v slovarju | Non è nel dizionario | Não está no dicionário | 사전에 없음 | 词典中没有 | 字典中沒有
    posNoun | Noun | Substantiv | Nom | Sustantivo | Zelfstandig naamwoord | Substantiv | Существительное | Főnév | Samostalnik | Sostantivo | Substantivo | 명사 | 名词 | 名詞
    posVerb | Verb | Verb | Verbe | Verbo | Werkwoord | Verb | Глагол | Ige | Glagol | Verbo | Verbo | 동사 | 动词 | 動詞
    posAdjective | Adjective | Adjektiv | Adjectif | Adjetivo | Bijvoeglijk naamwoord | Adjektiv | Прилагательное | Melléknév | Pridevnik | Aggettivo | Adjetivo | 형용사 | 形容词 | 形容詞
    posAdverb | Adverb | Adverb | Adverbe | Adverbio | Bijwoord | Adverb | Наречие | Határozószó | Prislov | Avverbio | Advérbio | 부사 | 副词 | 副詞
    kanjiInEnglish | Kanji meanings are in English. | Kanji-Bedeutungen sind auf Englisch. | Les sens des kanji sont en anglais. | Los significados de los kanji están en inglés. | Kanjibetekenissen staan in het Engels. | Kanjibetydelser visas på engelska. | Значения кандзи даны на английском. | A kandzsik jelentése angolul olvasható. | Pomeni kandžijev so v angleščini. | I significati dei kanji sono in inglese. | Os significados dos kanji estão em inglês. | 한자 뜻은 영어로 표시됩니다. | 汉字释义为英文。 | 漢字釋義為英文。
    kanjiOnReadings | On readings | On-Lesungen | Lectures on | Lecturas on | On-lezingen | On-läsningar | Онные чтения | On olvasatok | Branja on | Letture on | Leituras on | 음독 | 音读 | 音讀
    kanjiKunReadings | Kun readings | Kun-Lesungen | Lectures kun | Lecturas kun | Kun-lezingen | Kun-läsningar | Кунные чтения | Kun olvasatok | Branja kun | Letture kun | Leituras kun | 훈독 | 训读 | 訓讀
    kanjiWords | Common words with it | Häufige Wörter damit | Mots courants avec ce kanji | Palabras comunes con este kanji | Veelgebruikte woorden ermee | Vanliga ord med det | Частые слова с ним | Gyakori szavak vele | Pogoste besede z njim | Parole comuni con questo kanji | Palavras comuns com ele | 이 한자가 쓰인 낱말 | 含此字的常用词 | 含此字的常用詞
    kanjiStrokeOrder | Stroke order | Strichfolge | Ordre des traits | Orden de trazos | Schrijfvolgorde | Streckordning | Порядок черт | Vonássorrend | Vrstni red potez | Ordine dei tratti | Ordem dos traços | 획순 | 笔顺 | 筆順
    replay | Replay | Wiederholen | Rejouer | Repetir | Opnieuw afspelen | Spela igen | Повторить | Újra | Ponovi | Ripeti | Repetir | 다시 보기 | 重播 | 重播
    inThisSentence | In this sentence (likely) | In diesem Satz (wahrscheinlich) | Dans cette phrase (probablement) | En esta frase (probablemente) | In deze zin (waarschijnlijk) | I den här meningen (troligen) | В этом предложении (вероятно) | Ebben a mondatban (valószínűleg) | V tem stavku (verjetno) | In questa frase (probabilmente) | Nesta frase (provavelmente) | 이 문장에서 (추정) | 在这句话中（可能） | 在這句話中（可能）
    otherMeanings | Other meanings (%@) | Weitere Bedeutungen (%@) | Autres sens (%@) | Otros significados (%@) | Andere betekenissen (%@) | Andra betydelser (%@) | Другие значения (%@) | További jelentések (%@) | Drugi pomeni (%@) | Altri significati (%@) | Outros significados (%@) | 다른 뜻 (%@) | 其他含义（%@） | 其他含義（%@）
    pickedByGrammar | From how the word is used here | Nach der Verwendung des Wortes hier | D’après l’emploi du mot ici | Según cómo se usa la palabra aquí | Op grond van hoe het woord hier wordt gebruikt | Utifrån hur ordet används här | По тому, как слово употреблено здесь | A szó itteni használata alapján | Glede na to, kako je beseda rabljena tukaj | In base a come è usata la parola qui | Pela forma como a palavra é usada aqui | 여기서 쓰인 방식으로 판단 | 根据该词在此处的用法 | 根據該詞在此處的用法
    pickedByTranslation | Its meaning appears in the sentence’s translation | Die Bedeutung steht in der Übersetzung des Satzes | Ce sens apparaît dans la traduction de la phrase | Este significado aparece en la traducción de la frase | Deze betekenis staat in de vertaling van de zin | Betydelsen finns i meningens översättning | Это значение есть в переводе предложения | Ez a jelentés szerepel a mondat fordításában | Ta pomen je v prevodu stavka | Questo significato compare nella traduzione della frase | Este significado aparece na tradução da frase | 문장 번역에 이 뜻이 나옵니다 | 句子的译文中出现了这个含义 | 句子的譯文中出現了這個含義
    pickedByModel | Picked on this device by Apple Intelligence | Auf diesem Gerät von Apple Intelligence gewählt | Choisi sur cet appareil par Apple Intelligence | Elegido en este dispositivo por Apple Intelligence | Op dit apparaat gekozen door Apple Intelligence | Valt på den här enheten av Apple Intelligence | Выбрано на этом устройстве с Apple Intelligence | Ezen az eszközön az Apple Intelligence választotta | Na tej napravi izbrala Apple Intelligence | Scelto su questo dispositivo da Apple Intelligence | Escolhido neste dispositivo pelo Apple Intelligence | 이 기기에서 Apple Intelligence가 고름 | 由 Apple 智能在本设备上选出 | 由 Apple Intelligence 在本裝置上選出
    anyOfThese | Same reading, could be any of these | Gleiche Lesung, jedes davon möglich | Même lecture, chacun est possible | Misma lectura, puede ser cualquiera | Zelfde lezing, elk ervan kan | Samma läsning, kan vara vilket som helst | То же чтение, подходит любое | Azonos olvasat, bármelyik lehet | Enako branje, lahko je katero koli | Stessa lettura, può essere uno qualsiasi | Mesma leitura, pode ser qualquer um | 읽는 법이 같아 어느 쪽일 수도 있음 | 读音相同，可能是其中任何一个 | 讀音相同，可能是其中任何一個
    noun | noun | Substantiv | nom | sustantivo | zelfstandig naamwoord | substantiv | существительное | főnév | samostalnik | sostantivo | substantivo | 명사 | 名词 | 名詞
    pronoun | pronoun | Pronomen | pronom | pronombre | voornaamwoord | pronomen | местоимение | névmás | zaimek | pronome | pronome | 대명사 | 代词 | 代名詞
    adverbial noun | adverbial noun | adverbiales Substantiv | nom adverbial | sustantivo adverbial | bijwoordelijk zelfstandig naamwoord | adverbiellt substantiv | наречное существительное | határozói főnév | prislovni samostalnik | sostantivo avverbiale | substantivo adverbial | 부사적 명사 | 副词性名词 | 副詞性名詞
    prefix | prefix | Präfix | préfixe | prefijo | voorvoegsel | prefix | префикс | előtag | predpona | prefisso | prefixo | 접두사 | 前缀 | 前綴
    suffix | suffix | Suffix | suffixe | sufijo | achtervoegsel | suffix | суффикс | utótag | pripona | suffisso | sufixo | 접미사 | 后缀 | 後綴
    counter | counter | Zählwort | classificateur | contador | maatwoord | klassificerare | счётный суффикс | számlálószó | števni sufiks | classificatore | classificador | 조수사 | 量词 | 量詞
    numeral | numeral | Zahlwort | numéral | numeral | telwoord | räkneord | числительное | számnév | števnik | numerale | numeral | 수사 | 数词 | 數詞
    %@-adjective | %@-adjective | %@-Adjektiv | adjectif en %@ | adjetivo %@ | %@-bijvoeglijk naamwoord | %@-adjektiv | %@-прилагательное | %@-melléknév | pridevnik na %@ | aggettivo in %@ | adjetivo %@ | %@형용사 | %@形容词 | %@形容詞
    pre-noun adjective | pre-noun adjective | pränominales Adjektiv | adjectif prénominal | adjetivo prenominal | prenominaal bijvoeglijk naamwoord | prenominalt adjektiv | предыменное прилагательное | jelzői melléknév | prednominalni pridevnik | aggettivo prenominale | adjetivo pré-nominal | 연체사 | 连体词 | 連體詞
    noun used as adjective | noun used as adjective | adjektivisch gebrauchtes Substantiv | nom employé comme adjectif | sustantivo usado como adjetivo | bijvoeglijk gebruikt zelfstandig naamwoord | substantiv som adjektiv | существительное в роли прилагательного | melléknévként használt főnév | samostalnik v vlogi pridevnika | sostantivo usato come aggettivo | substantivo usado como adjetivo | 형용사로 쓰는 명사 | 作形容词用的名词 | 作形容詞用的名詞
    adverb | adverb | Adverb | adverbe | adverbio | bijwoord | adverb | наречие | határozószó | prislov | avverbio | advérbio | 부사 | 副词 | 副詞
    %@-adverb | %@-adverb | %@-Adverb | adverbe en %@ | adverbio %@ | %@-bijwoord | %@-adverb | наречие на %@ | %@-határozószó | prislov na %@ | avverbio in %@ | advérbio %@ | %@부사 | %@副词 | %@副詞
    auxiliary | auxiliary | Hilfswort | auxiliaire | auxiliar | hulpwoord | hjälpord | вспомогательное слово | segédszó | pomožna beseda | ausiliare | auxiliar | 보조어 | 辅助词 | 輔助詞
    auxiliary verb | auxiliary verb | Hilfsverb | verbe auxiliaire | verbo auxiliar | hulpwerkwoord | hjälpverb | вспомогательный глагол | segédige | pomožni glagol | verbo ausiliare | verbo auxiliar | 조동사 | 助动词 | 助動詞
    auxiliary adjective | auxiliary adjective | Hilfsadjektiv | adjectif auxiliaire | adjetivo auxiliar | hulpbijvoeglijk naamwoord | hjälpadjektiv | вспомогательное прилагательное | segédmelléknév | pomožni pridevnik | aggettivo ausiliare | adjetivo auxiliar | 보조 형용사 | 补助形容词 | 補助形容詞
    conjunction | conjunction | Konjunktion | conjonction | conjunción | voegwoord | konjunktion | союз | kötőszó | veznik | congiunzione | conjunção | 접속사 | 连词 | 連詞
    copula | copula | Kopula | copule | cópula | koppelwerkwoord | kopula | связка | kopula | kopula | copula | cópula | 계사 | 系词 | 繫詞
    expression | expression | Ausdruck | expression | expresión | uitdrukking | uttryck | выражение | kifejezés | izraz | espressione | expressão | 표현 | 惯用语 | 慣用語
    interjection | interjection | Interjektion | interjection | interjección | tussenwerpsel | interjektion | междометие | indulatszó | medmet | interiezione | interjeição | 감탄사 | 感叹词 | 感嘆詞
    particle | particle | Partikel | particule | partícula | partikel | partikel | частица | partikula | členek | particella | partícula | 조사 | 助词 | 助詞
    ichidan verb | ichidan verb | Ichidan-Verb | verbe ichidan | verbo ichidan | ichidan-werkwoord | ichidan-verb | глагол ичидан | ichidan ige | glagol ichidan | verbo ichidan | verbo ichidan | 1단 동사 | 一段动词 | 一段動詞
    godan verb | godan verb | Godan-Verb | verbe godan | verbo godan | godan-werkwoord | godan-verb | глагол годан | godan ige | glagol godan | verbo godan | verbo godan | 5단 동사 | 五段动词 | 五段動詞
    %@ verb | %@ verb | %@-Verb | verbe %@ | verbo %@ | %@-werkwoord | %@-verb | глагол %@ | %@ ige | glagol %@ | verbo %@ | verbo %@ | %@ 동사 | %@动词 | %@動詞
    irregular %@ verb | irregular %@ verb | unregelmäßiges %@-Verb | verbe irrégulier en %@ | verbo irregular en %@ | onregelmatig %@-werkwoord | oregelbundet %@-verb | неправильный глагол на %@ | rendhagyó %@ ige | nepravilni glagol na %@ | verbo irregolare in %@ | verbo irregular em %@ | 불규칙 %@ 동사 | 不规则%@动词 | 不規則%@動詞
    irregular | irregular | unregelmäßig | irrégulier | irregular | onregelmatig | oregelbundet | неправильный | rendhagyó | nepravilni | irregolare | irregular | 불규칙 | 不规则 | 不規則
    intransitive | intransitive | intransitiv | intransitif | intransitivo | onovergankelijk | intransitivt | непереходный | tárgyatlan | neprehodni | intransitivo | intransitivo | 자동사 | 不及物 | 不及物
    transitive | transitive | transitiv | transitif | transitivo | overgankelijk | transitivt | переходный | tárgyas | prehodni | transitivo | transitivo | 타동사 | 及物 | 及物
    usually written in kana | usually written in kana | meist in Kana geschrieben | généralement écrit en kana | normalmente escrito en kana | meestal in kana geschreven | skrivs oftast med kana | обычно пишется каной | általában kanával írják | običajno zapisano s kano | di solito scritto in kana | geralmente escrito em kana | 보통 가나로 표기 | 通常用假名书写 | 通常用假名書寫
    colloquial | colloquial | umgangssprachlich | familier | coloquial | spreektaal | vardagligt | разговорное | köznyelvi | pogovorno | colloquiale | coloquial | 구어 | 口语 | 口語
    slang | slang | Slang | argot | jerga | slang | slang | сленг | szleng | sleng | gergo | gíria | 속어 | 俚语 | 俚語
    honorific | honorific | respektvoll | honorifique | honorífico | honorifiek | hedersform | почтительное | tiszteleti | spoštljivo | onorifico | honorífico | 존경어 | 尊敬语 | 尊敬語
    humble | humble | bescheiden | humble | humilde | nederig | ödmjukt | скромное | szerény | ponižno | umile | humilde | 겸양어 | 谦让语 | 謙讓語
    polite | polite | höflich | poli | cortés | beleefd | artigt | вежливое | udvarias | vljudno | cortese | polido | 정중어 | 礼貌语 | 禮貌語
    familiar | familiar | vertraut | intime | familiar | familiair | familjärt | фамильярное | bizalmas | domače | familiare | familiar | 친근한 말 | 亲昵 | 親暱
    male speech | male speech | Männersprache | langage masculin | habla masculina | mannentaal | manligt tal | мужская речь | férfibeszéd | moški govor | linguaggio maschile | fala masculina | 남성어 | 男性用语 | 男性用語
    female speech | female speech | Frauensprache | langage féminin | habla femenina | vrouwentaal | kvinnligt tal | женская речь | női beszéd | ženski govor | linguaggio femminile | fala feminina | 여성어 | 女性用语 | 女性用語
    vulgar | vulgar | vulgär | vulgaire | vulgar | vulgair | vulgärt | вульгарное | közönséges | vulgarno | volgare | vulgar | 비속어 | 粗俗 | 粗俗
    derogatory | derogatory | abwertend | péjoratif | despectivo | denigrerend | nedsättande | уничижительное | pejoratív | slabšalno | dispregiativo | pejorativo | 경멸어 | 贬义 | 貶義
    archaic | archaic | archaisch | archaïque | arcaico | archaïsch | ålderdomligt | архаизм | archaikus | arhaično | arcaico | arcaico | 고어 | 古语 | 古語
    obsolete | obsolete | veraltet | obsolète | obsoleto | verouderd | föråldrat | устаревшее | elavult | zastarelo | obsoleto | obsoleto | 폐어 | 废语 | 廢語
    dated | dated | altmodisch | vieilli | anticuado | ouderwets | gammaldags | устаревающее | régies | starinsko | datato | antiquado | 옛말 | 旧式 | 舊式
    rare | rare | selten | rare | raro | zeldzaam | sällsynt | редкое | ritka | redko | raro | raro | 드묾 | 罕见 | 罕見
    abbreviation | abbreviation | Abkürzung | abréviation | abreviatura | afkorting | förkortning | сокращение | rövidítés | okrajšava | abbreviazione | abreviação | 약어 | 缩写 | 縮寫
    sound or mimetic word | sound or mimetic word | Lautmalerei | onomatopée | onomatopeya | klanknabootsing | ljudhärmande ord | звукоподражание | hangutánzó szó | onomatopeja | onomatopea | onomatopeia | 의성어·의태어 | 拟声拟态词 | 擬聲擬態詞
    idiom | idiom | Redewendung | locution | modismo | idioom | idiom | идиома | szólás | frazem | modo di dire | expressão idiomática | 관용구 | 习语 | 習語
    children's language | children's language | Kindersprache | langage enfantin | lenguaje infantil | kindertaal | barnspråk | детская речь | gyereknyelv | otroški govor | linguaggio infantile | linguagem infantil | 유아어 | 儿语 | 兒語
    humorous | humorous | scherzhaft | humoristique | humorístico | schertsend | skämtsamt | шутливое | tréfás | šaljivo | scherzoso | humorístico | 익살스러운 말 | 诙谐 | 詼諧
    formal | formal | förmlich | soutenu | formal | formeel | formellt | официальное | választékos | formalno | formale | formal | 격식체 | 正式 | 正式
    four-character idiom | four-character idiom | Vier-Zeichen-Idiom | expression en quatre caractères | expresión de cuatro caracteres | uitdrukking van vier tekens | fyrteckensidiom | идиома из четырёх иероглифов | négykarakteres kifejezés | štiripismenski frazem | espressione di quattro caratteri | expressão de quatro caracteres | 사자성어 | 四字成语 | 四字成語
    proverb | proverb | Sprichwort | proverbe | proverbio | spreekwoord | ordspråk | пословица | közmondás | pregovor | proverbio | provérbio | 속담 | 谚语 | 諺語
    poetic | poetic | poetisch | poétique | poético | poëtisch | poetiskt | поэтическое | költői | pesniško | poetico | poético | 시어 | 诗歌用语 | 詩歌用語
    medicine | medicine | Medizin | médecine | medicina | geneeskunde | medicin | медицина | orvostudomány | medicina | medicina | medicina | 의학 | 医学 | 醫學
    computing | computing | Informatik | informatique | informática | informatica | data | информатика | informatika | računalništvo | informatica | informática | 컴퓨터 | 计算机 | 電腦
    mathematics | mathematics | Mathematik | mathématiques | matemáticas | wiskunde | matematik | математика | matematika | matematika | matematica | matemática | 수학 | 数学 | 數學
    law | law | Recht | droit | derecho | recht | juridik | право | jog | pravo | diritto | direito | 법률 | 法律 | 法律
    food | food | Essen | cuisine | comida | eten | mat | еда | étel | hrana | cibo | comida | 음식 | 饮食 | 飲食
    sports | sports | Sport | sport | deportes | sport | sport | спорт | sport | šport | sport | esportes | 스포츠 | 体育 | 體育
    music | music | Musik | musique | música | muziek | musik | музыка | zene | glasba | musica | música | 음악 | 音乐 | 音樂
    Buddhism | Buddhism | Buddhismus | bouddhisme | budismo | boeddhisme | buddhism | буддизм | buddhizmus | budizem | buddismo | budismo | 불교 | 佛教 | 佛教
    physics | physics | Physik | physique | física | natuurkunde | fysik | физика | fizika | fizika | fisica | física | 물리학 | 物理 | 物理
    chemistry | chemistry | Chemie | chimie | química | scheikunde | kemi | химия | kémia | kemija | chimica | química | 화학 | 化学 | 化學
    biology | biology | Biologie | biologie | biología | biologie | biologi | биология | biológia | biologija | biologia | biologia | 생물학 | 生物学 | 生物學
    linguistics | linguistics | Linguistik | linguistique | lingüística | taalkunde | lingvistik | лингвистика | nyelvészet | jezikoslovje | linguistica | linguística | 언어학 | 语言学 | 語言學
    military | military | Militär | militaire | militar | militair | militärt | военное дело | katonai | vojska | militare | militar | 군사 | 军事 | 軍事
    baseball | baseball | Baseball | baseball | béisbol | honkbal | baseboll | бейсбол | baseball | bejzbol | baseball | beisebol | 야구 | 棒球 | 棒球
    martial arts | martial arts | Kampfkunst | arts martiaux | artes marciales | vechtsport | kampsport | боевые искусства | harcművészet | borilne veščine | arti marziali | artes marciais | 무술 | 武术 | 武術
    sumo | sumo | Sumo | sumo | sumo | sumo | sumo | сумо | szumó | sumo | sumo | sumô | 스모 | 相扑 | 相撲
    grammar | grammar | Grammatik | grammaire | gramática | grammatica | grammatik | грамматика | nyelvtan | slovnica | grammatica | gramática | 문법 | 语法 | 文法
    economics | economics | Wirtschaft | économie | economía | economie | ekonomi | экономика | közgazdaságtan | ekonomija | economia | economia | 경제 | 经济 | 經濟
    finance | finance | Finanzen | finance | finanzas | financiën | finans | финансы | pénzügy | finance | finanza | finanças | 금융 | 金融 | 金融
    business | business | Geschäft | affaires | negocios | zaken | affärer | бизнес | üzlet | posel | affari | negócios | 비즈니스 | 商务 | 商務
    anatomy | anatomy | Anatomie | anatomie | anatomía | anatomie | anatomi | анатомия | anatómia | anatomija | anatomia | anatomia | 해부학 | 解剖学 | 解剖學
    """
}
