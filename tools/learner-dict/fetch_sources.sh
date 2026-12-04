#!/usr/bin/env bash
# Downloads the dictionary sources into a folder (default: ./sources).
# Used by .github/workflows/learner-dict.yml; needs curl, tar and python3.
set -euo pipefail
dest="${1:-sources}"
mkdir -p "$dest/jlpt"
auth=()
if [ -n "${GITHUB_TOKEN:-}" ]; then auth=(-H "Authorization: Bearer $GITHUB_TOKEN"); fi

# jmdict-simplified: the newest release's English JMdict (all entries) and KANJIDIC2.
release="$(curl -fsSL "${auth[@]}" https://api.github.com/repos/scriptin/jmdict-simplified/releases/latest)"
asset() {
  python3 -c 'import json,re,sys
pattern = re.compile(sys.argv[1])
for a in json.load(sys.stdin)["assets"]:
    if pattern.fullmatch(a["name"]):
        print(a["browser_download_url"]); break
else:
    sys.exit("no release asset matches " + sys.argv[1])' "$1" <<<"$release"
}
curl -fsSL -o "$dest/jmdict-eng.tgz" "$(asset 'jmdict-eng-[0-9.+]+\.json\.tgz')"
curl -fsSL -o "$dest/kanjidic2-en.tgz" "$(asset 'kanjidic2-en-[0-9.+]+\.json\.tgz')"
# Every language, for the optional meanings files (build.py --jmdict-all).
curl -fsSL -o "$dest/jmdict-all.tgz" "$(asset 'jmdict-all-[0-9.+]+\.json\.tgz')"
tar -xzf "$dest/jmdict-eng.tgz" -C "$dest"
tar -xzf "$dest/kanjidic2-en.tgz" -C "$dest"
tar -xzf "$dest/jmdict-all.tgz" -C "$dest"
mv "$dest"/jmdict-eng-*.json "$dest/jmdict-eng.json"
mv "$dest"/kanjidic2-en-*.json "$dest/kanjidic2-en.json"
mv "$dest"/jmdict-all-*.json "$dest/jmdict-all.json"

# Kanjium pitch accents.
curl -fsSL -o "$dest/accents.txt" https://raw.githubusercontent.com/mvf/kanjium/master/data/source_files/raw/accents.txt

# JLPT word lists keyed by JMdict id.
for level in 1 2 3 4 5; do
  curl -fsSL -o "$dest/jlpt/n$level.csv" "https://raw.githubusercontent.com/stephenmk/yomitan-jlpt-vocab/main/original_data/n$level.csv"
done
ls -la "$dest" "$dest/jlpt"
