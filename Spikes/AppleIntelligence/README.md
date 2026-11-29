# Apple on-device AI spike (throwaway)

**This folder is a throwaway research spike. It must never be merged into `main`.**
It lives only on a spike branch and does not touch the product app
(`App/`, `Packages/`, `TopShelf/`, `project.yml`).

Goal: measure how well Apple's on-device frameworks (Vision, VisionKit, Translation,
FoundationModels, NaturalLanguage) work on real manga pages, to decide later what, if anything,
to add to the iPhone/iPad reader.

- `Package.swift`, `Sources/`: Swift package with command-line tools that run on macOS. `Sources/LearnerKit` (dictionary, deinflection, word finding, furigana, Anki export) is the part written to be movable into the app.
- `scripts/`: benchmark drivers and scorers.
- `LICENSES-learner.md`: licence verdicts for the dictionary data.
- `Harness/`: small iOS + macOS app (xcodegen). The dictionary database and pages are passed as launch arguments (`-dict <sqlite> -page <image>`), nothing large is bundled.
- `PROBE.md`: what the frameworks report on the test Mac, and the API inventory from the SDK.
- `RESULTS.md`: results per prototype.
- `CREDITS.md`: attribution for every image in this folder.
- `report-images/`: a few overlay images and screenshots, made only from freely licensed pages.

No dictionary data, sample pages or raw benchmark outputs are in this folder; `dict-build` builds the
database from files you download yourself (see `LICENSES-learner.md`).

Rules followed: only human-made public-domain / CC / free-use pages in the repository, everything
runs on device (no cloud OCR, translation or LLM), simulators and macOS command line only.

Build and run a tool:

```bash
swift build --product probe
```

```bash
.build/debug/probe
```
