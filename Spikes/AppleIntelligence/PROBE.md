# Probe: what the on-device frameworks report on this Mac

Recorded 2026-11-29. Nothing here changed any system setting or downloaded any model.

## Machine

| | |
|---|---|
| macOS | 26.6.2 (25G83) |
| Chip / RAM | Apple M4 Pro, 24 GB |
| Xcode | 27.2 (27B52) |
| SDKs | iOS 27.2, macOS 27.2, tvOS 27.2, visionOS 27.2, watchOS 27.2 |
| iOS simulator runtimes | iOS 26.2 (23C54), iOS 27.2 (24B8117), iOS 27.2 (24B91016s, special device runtime) |
| tvOS simulator runtime | tvOS 26.5 (not used) |

Important consequence: the Mac runs macOS **26**, the SDK is **27**. The command-line tools therefore exercise the macOS 26.6 system models. APIs marked iOS/macOS 27.0+ (image input to the language model, `LanguageModel` protocol, `SystemLanguageModel.variant`) compile but cannot run on this host; they can only be tried in the iOS 27.2 simulator.

## What the APIs report at run time (tool: `probe`)

## FoundationModels
- SystemLanguageModel.default.availability: available
- isAvailable: true
- contextSize: 4096
- supportedLanguages (23): da-Latn-DK, de-Latn-DE, en-Latn-AU, en-Latn-GB, en-Latn-US, es-Latn-419, es-Latn-ES, es-Latn-US, fr-Latn-CA, fr-Latn-FR, it-Latn-IT, ja-Jpan-JP, ko-Kore-KR, nb-Latn-NO, nl-Latn-NL, pt-Latn-BR, pt-Latn-PT, sv-Latn-SE, tr-Latn-TR, vi-Latn-VN, zh-Hans-CN, zh-Hant-HK, zh-Hant-TW
- supportsLocale(en_US): true
- supportsLocale(ja_JP): true
- supportsLocale(ko_KR): true
- contentTagging model availability: available

## Translation
- supportedLanguages (21): ar-Arab-AE, de-Latn-DE, en-Latn-GB, en-Latn-US, es-Latn-ES, fr-Latn-FR, hi-Deva-IN, id-Latn-ID, it-Latn-IT, ja-Jpan-JP, ko-Kore-KR, nl-Latn-NL, pl-Latn-PL, pt-Latn-BR, ru-Cyrl-RU, th-Thai-TH, tr-Latn-TR, uk-Cyrl-UA, vi-Latn-VN, zh-Hans-CN, zh-Hant-TW
- status ja→en: supported
- status ko→en: supported
- status ja→ko: supported
- status ko→ja: supported
- status en→ko: supported
- status en→ja: supported
- preferredStrategy default: lowLatency
- [highFidelity] status ja→en: installed
- [highFidelity] status ko→en: installed
- [highFidelity] status ja→ko: installed
- [highFidelity] status ko→ja: installed
- [lowLatency] status ja→en: supported
- [lowLatency] status ko→en: supported
- [lowLatency] status ja→ko: supported
- [lowLatency] status ko→ja: supported

## Vision text recognition languages
- VNRecognizeTextRequest revision 1 accurate (1): en-US | ja-JP: false ko-KR: false
- VNRecognizeTextRequest revision 1 fast (1): en-US | ja-JP: false ko-KR: false
- VNRecognizeTextRequest revision 2 accurate (8): en-US, fr-FR, it-IT, de-DE, es-ES, pt-BR, zh-Hans, zh-Hant | ja-JP: false ko-KR: false
- VNRecognizeTextRequest revision 2 fast (6): en-US, fr-FR, it-IT, de-DE, es-ES, pt-BR | ja-JP: false ko-KR: false
- VNRecognizeTextRequest revision 3 accurate (30): en-US, fr-FR, it-IT, de-DE, es-ES, pt-BR, zh-Hans, zh-Hant, yue-Hans, yue-Hant, ko-KR, ja-JP, ru-RU, uk-UA, th-TH, vi-VT, ar-SA, ars-SA, tr-TR, id-ID, cs-CZ, da-DK, nl-NL, no-NO, nn-NO, nb-NO, ms-MY, pl-PL, ro-RO, sv-SE | ja-JP: true ko-KR: true
- VNRecognizeTextRequest revision 3 fast (6): en-US, fr-FR, it-IT, de-DE, es-ES, pt-BR | ja-JP: false ko-KR: false
- RecognizeTextRequest revisions: [Vision.RecognizeTextRequest.Revision.revision3] default revision3
- RecognizeTextRequest accurate: en-Latn-US, fr-Latn-FR, it-Latn-IT, de-Latn-DE, es-Latn-ES, pt-Latn-BR, zh-Hans-CN, zh-Hant-TW, yue-Hans-CN, yue-Hant-HK, ko-Kore-KR, ja-Jpan-JP, ru-Cyrl-RU, uk-Cyrl-UA, th-Thai-TH, vi-Latn-VT, ar-Arab-SA, ars-Arab-SA, tr-Latn-TR, id-Latn-ID, cs-Latn-CZ, da-Latn-DK, nl-Latn-NL, no-Latn-NO, nn-Latn-NO, nb-Latn-NO, ms-Latn-MY, pl-Latn-PL, ro-Latn-RO, sv-Latn-SE
- RecognizeTextRequest fast: en-Latn-US, fr-Latn-FR, it-Latn-IT, de-Latn-DE, es-Latn-ES, pt-Latn-BR
- RecognizeDocumentsRequest revisions: [Vision.RecognizeDocumentsRequest.Revision.revision1]; languages: en-Latn-US, fr-Latn-FR, it-Latn-IT, de-Latn-DE, es-Latn-ES, pt-Latn-BR, zh-Hans-CN, zh-Hant-TW, yue-Hans-CN, yue-Hant-HK, ko-Kore-KR, ja-Jpan-JP, ru-Cyrl-RU, uk-Cyrl-UA, th-Thai-TH, vi-Latn-VT, ar-Arab-SA, ars-Arab-SA, tr-Latn-TR, id-Latn-ID, cs-Latn-CZ, da-Latn-DK, nl-Latn-NL, no-Latn-NO, nn-Latn-NO, nb-Latn-NO, ms-Latn-MY, pl-Latn-PL, ro-Latn-RO, sv-Latn-SE

## VisionKit
- ImageAnalyzer.isSupported: true
- ImageAnalyzer.supportedTextRecognitionLanguages: en-US, fr-FR, it-IT, de-DE, es-ES, pt-BR, zh-Hans, zh-Hant, yue-Hans, yue-Hant, ko-KR, ja-JP, ru-RU, uk-UA, th-TH, vi-VT, ar-SA, ars-SA, tr-TR, id-ID, cs-CZ, da-DK, nl-NL, no-NO, nn-NO, nb-NO, ms-MY, pl-PL, ro-RO, sv-SE

## NaturalLanguage
- NLTagger word schemes ja: Language, Script, TokenType
- NLEmbedding.wordEmbedding(ja): false; sentenceEmbedding: false
- NLContextualEmbedding(ja): id 12784592-5D67-4F4C-83D6-A346519146AE dim 512 maxSeq 256 hasAvailableAssets true
- NLTagger word schemes ko: Language, Script, TokenType
- NLEmbedding.wordEmbedding(ko): false; sentenceEmbedding: false
- NLContextualEmbedding(ko): id 12784592-5D67-4F4C-83D6-A346519146AE dim 512 maxSeq 256 hasAvailableAssets true
- NLTagger word schemes en: Language, Script, TokenType, NameType, LexicalClass, NameTypeOrLexicalClass, Lemma
- NLEmbedding.wordEmbedding(en): true; sentenceEmbedding: true
- NLContextualEmbedding(en): id 5C45D94E-BAB4-4927-94B6-8B5745C46289 dim 512 maxSeq 256 hasAvailableAssets true

## Speech synthesis voices (ja / ko)
- ja-JP Kyoko quality=1 id=com.apple.voice.super-compact.ja-JP.Kyoko
- ko-KR Yuna quality=1 id=com.apple.voice.super-compact.ko-KR.Yuna
- ja-JP Eddy quality=1 id=com.apple.eloquence.ja-JP.Eddy
- ko-KR Eddy quality=1 id=com.apple.eloquence.ko-KR.Eddy
- ja-JP Flo quality=1 id=com.apple.eloquence.ja-JP.Flo
- ko-KR Flo quality=1 id=com.apple.eloquence.ko-KR.Flo
- ja-JP Grandma quality=1 id=com.apple.eloquence.ja-JP.Grandma
- ko-KR Grandma quality=1 id=com.apple.eloquence.ko-KR.Grandma
- ja-JP Grandpa quality=1 id=com.apple.eloquence.ja-JP.Grandpa
- ko-KR Grandpa quality=1 id=com.apple.eloquence.ko-KR.Grandpa
- ja-JP Reed quality=1 id=com.apple.eloquence.ja-JP.Reed
- ko-KR Reed quality=1 id=com.apple.eloquence.ko-KR.Reed
- ja-JP Rocko quality=1 id=com.apple.eloquence.ja-JP.Rocko
- ko-KR Rocko quality=1 id=com.apple.eloquence.ko-KR.Rocko
- ja-JP Sandy quality=1 id=com.apple.eloquence.ja-JP.Sandy
- ko-KR Sandy quality=1 id=com.apple.eloquence.ko-KR.Sandy
- ja-JP Shelley quality=1 id=com.apple.eloquence.ja-JP.Shelley
- ko-KR Shelley quality=1 id=com.apple.eloquence.ko-KR.Shelley

Reading of the above:

- **Apple Intelligence is available** (`SystemLanguageModel.default.availability == .available`), Japanese and Korean are in `supportedLanguages`, context size on macOS 26 is 4096 tokens.
- **Translation has two strategies since 26.4.** The default `LanguageAvailability()` (strategy `lowLatency`, the classic downloadable language packs) says `supported` (= not installed) for every ja/ko pair. `LanguageAvailability(preferredStrategy: .highFidelity)` says `installed` for ja→en, ko→en, ja→ko, ko→ja. So translation can be measured here through `TranslationSession(installedSource:target:preferredStrategy: .highFidelity)` with no download and no UI. No download was triggered for the low-latency packs.
- **Vision OCR**: Japanese and Korean exist only in revision 3, `.accurate`. `.fast` has six Latin languages only, so `.fast` is useless for manga. `RecognizeDocumentsRequest` (26.0+) supports the same 30 languages.
- **VisionKit Live Text**: `ImageAnalyzer.isSupported == true`, same 30 languages.
- **NaturalLanguage**: for ja and ko `NLTagger` offers only Language / Script / TokenType. No lemma, no part of speech, no word or sentence embedding for ja/ko. `NLContextualEmbedding` exists for ja and ko (one shared CJK model, 512 dimensions, max 256 tokens) with assets present.
- **Speech**: only compact ja-JP "Kyoko" and ko-KR "Yuna" plus the Eloquence novelty voices are installed (quality = default). Enhanced/premium voices are a user download in Settings.

## API inventory from the SDK interfaces (iOS 27.2 SDK `.swiftinterface` / headers)

### Vision (Swift API, `import Vision`)

| API | Available | Notes for a manga reader |
|---|---|---|
| `VNRecognizeTextRequest` (Obj-C style) | iOS 13; revision 3 with ja/ko iOS 16 | In our test it returned **nothing** for vertical Japanese (see ocr-bench) |
| `RecognizeTextRequest` | iOS 18, macOS 15, tvOS 18 | Reads vertical text. `recognitionLevel`, `recognitionLanguages`, `automaticallyDetectsLanguage`, `usesLanguageCorrection`, `customWords`, `minimumTextHeightFraction`, `regionOfInterest` |
| `RecognizedTextObservation.textDirection` (`.topToBottom` / `.leftToRight` / `.rightToLeft`), `.transcript`, `.isTitle`, `.shouldWrapToNextLine`, `.recognitionLanguages`, `.boundingRegion` | iOS 26, macOS 26, tvOS 26 | Only filled in by `RecognizeDocumentsRequest` in our runs |
| `RecognizedText.boundingBox(for: Range<String.Index>)` | iOS 18 | Per-character boxes for tap-to-look-up |
| `RecognizeDocumentsRequest` → `DocumentObservation` (paragraphs, lines, words, lists, tables, `transcript`, data-detector matches) | iOS 26, macOS 26, tvOS 26 | Groups lines into paragraphs = roughly one speech bubble each; only revision 1 exists in the 27.2 SDK |
| `DetectContoursRequest`, `DetectRectanglesRequest`, `DetectDocumentSegmentationRequest` | iOS 18 (Swift form) | Tried for panels |
| `GenerateAttentionBasedSaliencyImageRequest`, `GenerateObjectnessBasedSaliencyImageRequest` | iOS 18 | Tried for panels / describe |
| `ClassifyImageRequest`, `RecognizeAnimalsRequest`, `DetectHumanRectanglesRequest`, `DetectFaceRectanglesRequest` | iOS 18 | Tried for describe |
| `GenerateForegroundInstanceMaskRequest` (subject lifting) | iOS 18, macOS 15, tvOS 18 | |
| `GenerateImageFeaturePrintRequest` | iOS 18 | Image similarity (duplicate pages / covers) |
| `ImageTranslationAlignmentObservation` | iOS 18 | Image *registration* (shift between two frames). Not language translation, despite the name |
| `CalculateImageAestheticsScoresRequest`, `DetectLensSmudgeRequest` (26) | iOS 18 / 26 | Camera-oriented, not relevant |

Nothing new for text or documents appears in the iOS 27 SDK compared with iOS 26: `RecognizeTextRequest` still has only `revision3`, `RecognizeDocumentsRequest` only `revision1`. The 27 changes in Vision are watchOS 27 availability on many types.

### VisionKit

| API | Available | Notes |
|---|---|---|
| `ImageAnalyzer`, `ImageAnalysis` (`transcript`, `hasResults(for:)`) | iOS 16, macOS 13, Mac Catalyst 17 | The public analysis object exposes **only the transcript string**. No line boxes, no quads |
| `ImageAnalysisInteraction` (UIKit) / `ImageAnalysisOverlayView` (AppKit) | iOS 16 / macOS 13 | Live Text selection UI; `selectedText`, `selectedRanges`, `text`, `hasText(at:)` iOS 17 |
| `.imageSubject`, `.visualLookUp`, `subjects`, `image(for:)` | iOS 17 | Subject lifting UI |
| VisionKit is **absent from the tvOS SDK** | | |

### Translation

| API | Available | Notes |
|---|---|---|
| `TranslationSession` via SwiftUI `.translationTask(...)` | iOS 18, macOS 15 | Needs a view in the hierarchy; shows the system download sheet when packs are missing |
| `.translationPresentation(isPresented:text:)` (system translation popover) | iOS 17.4, macOS 14.4 | System UI, no data returned except optional replacement |
| `TranslationSession(installedSource:target:)` direct init, `isReady`, `canRequestDownloads`, `cancel()`, `TranslationError.notInstalled` | **iOS 26, macOS 26** | No UI needed when the languages are installed |
| `TranslationSession.Strategy` (`.highFidelity`, `.lowLatency`), `init(installedSource:target:preferredStrategy:)`, `LanguageAvailability(preferredStrategy:)`, `translationTask(…preferredStrategy:)` | **iOS 26.4, macOS 26.4** | High fidelity = the Apple Intelligence translation model; no pack download needed here |
| `AttributedString` translation, `skipsTranslation` attribute | iOS 26.4 | Lets names / SFX be protected from translation |
| `translate(batch:)`, `translations(from:)`, `prepareTranslation()` | iOS 18 | |
| Whole framework | **unavailable on tvOS, watchOS, visionOS**; Mac Catalyst 26 | |

No new Translation API is marked iOS 27 in the SDK.

### FoundationModels

| API | Available | Notes |
|---|---|---|
| `SystemLanguageModel`, `LanguageModelSession`, `@Generable`, `@Guide`, tools, streaming | iOS 26, macOS 26, visionOS 26 | tvOS and watchOS unavailable (watchOS partly 27) |
| `SystemLanguageModel(useCase: .contentTagging)`, `Guardrails.permissiveContentTransformations` | iOS 26 | |
| `tokenCount(for:)`, back-deployed `contextSize` | iOS 26.4 | `contextSize` returns the constant 4096 before OS 27 |
| **Image input**: `Attachment(cgImage)`, `Transcript.ImageAttachment`, `LanguageModelCapabilities.Capability.vision` | **iOS 27.0, macOS 27.0** | New in 27. Not runnable on this macOS 26 host |
| `Transcript.DataAttachment`, `supportsDataAttachmentType(_:)` | iOS 27.2 | |
| `LanguageModel` protocol, `LanguageModelExecutor`, `SystemLanguageModel.variant` (`.core3`, `.coreAdvanced3`), dynamic `contextSize` | iOS 27.0 | |
| `PrivateCloudComputeLanguageModel` | iOS 27.0 | Apple's cloud, **not on device**; out of scope by the rules of this spike |
| `SystemLanguageModel.Adapter` | iOS 26, obsoleted 27 | |

### NaturalLanguage, CoreFoundation

| API | Available | Notes |
|---|---|---|
| `NLTokenizer`, `NLLanguageRecognizer` | iOS 12 | ja/ko word segmentation works |
| `NLTagger` lemma / lexicalClass | iOS 12 | Not for ja/ko (see run-time report) |
| `NLContextualEmbedding` | iOS 17 | ja/ko/en present |
| `CFStringTokenizer` + `kCFStringTokenizerAttributeLatinTranscription`, `CFStringTransform` | old | Kanji → reading, Hangul → Latin |

### Others

| API | Available | Notes |
|---|---|---|
| `UIReferenceLibraryViewController` (system dictionary sheet) | iOS 5; unavailable on tvOS | |
| `AVSpeechSynthesizer` | iOS 7, tvOS 7 | Read-aloud works on tvOS too |
| `ImagePlayground` | iOS 18.1 | Image *generation*; not relevant, absent from tvOS SDK |
| Core Spotlight, App Intents | present in iOS and tvOS SDKs | |

### tvOS summary (from the tvOS 27.2 SDK)

| Framework | tvOS |
|---|---|
| Vision (`RecognizeTextRequest`, `RecognizeDocumentsRequest`, contours, classification) | **available** (tvOS 18 / 26) |
| VisionKit | not in the SDK |
| Translation | framework present, every type marked `@available(tvOS, unavailable)` |
| FoundationModels | framework present, every type marked `@available(tvOS, unavailable)` |
| NaturalLanguage, AVSpeechSynthesizer, Core Spotlight, App Intents | available |
| UIReferenceLibraryViewController, ImagePlayground | unavailable |

So on Apple TV only OCR (and classic NLP / speech) would be possible on device; translation and the language model are not.
