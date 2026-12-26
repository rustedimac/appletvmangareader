#!/usr/bin/env bash
# Downloads the dictionary sources into a folder (default: ./sources).
# Used by learner-dict.yml in rustedimac/ato-reader-downloads; needs curl, tar, gunzip and python3.
set -euo pipefail
dest="${1:-sources}"
mkdir -p "$dest/jlpt"
auth=()
if [ -n "${GITHUB_TOKEN:-}" ]; then auth=(-H "Authorization: Bearer $GITHUB_TOKEN"); fi

release_of() { curl -fsSL "${auth[@]}" "https://api.github.com/repos/$1/releases/latest"; }

# jmdict-simplified: the newest release's English JMdict (all entries) and KANJIDIC2.
release="$(release_of scriptin/jmdict-simplified)"
# jmdict-simplified is taken from its newest release on purpose (JMdict changes
# every month). Each file is checked against the SHA-256 GitHub records for
# the release asset ("digest"), so a swapped or truncated download fails.
asset() {
  python3 -c 'import json,re,sys
pattern = re.compile(sys.argv[1])
for a in json.load(sys.stdin)["assets"]:
    if pattern.fullmatch(a["name"]):
        print(a["browser_download_url"], (a.get("digest") or "").removeprefix("sha256:")); break
else:
    sys.exit("no release asset matches " + sys.argv[1])' "$1" <<<"$release"
}
get_asset() {  # <pattern> <output file>
  read -r url digest <<<"$(asset "$1")"
  curl -fsSL -o "$2" "$url"
  if [ -n "$digest" ]; then
    echo "$digest  $2" | sha256sum -c -
  else
    echo "::warning::no digest recorded for $url; size and entry-count checks still apply"
  fi
}
echo "jmdict-simplified release: $(python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])' <<<"$release")"
get_asset 'jmdict-eng-[0-9.+]+\.json\.tgz' "$dest/jmdict-eng.tgz"
# KANJIDIC2 with every language: kanji meanings in French, Spanish and
# Portuguese ride along with the English ones (build.py KANJI_LANGS).
get_asset 'kanjidic2-all-[0-9.+]+\.json\.tgz' "$dest/kanjidic2-all.tgz"
# Every language, for the optional meanings files (build.py --jmdict-all).
get_asset 'jmdict-all-[0-9.+]+\.json\.tgz' "$dest/jmdict-all.tgz"
tar -xzf "$dest/jmdict-eng.tgz" -C "$dest"
tar -xzf "$dest/kanjidic2-all.tgz" -C "$dest"
tar -xzf "$dest/jmdict-all.tgz" -C "$dest"
mv "$dest"/jmdict-eng-*.json "$dest/jmdict-eng.json"
mv "$dest"/kanjidic2-all-*.json "$dest/kanjidic2-all.json"
mv "$dest"/jmdict-all-*.json "$dest/jmdict-all.json"

# KanjiVG (stroke order, CC BY-SA 3.0): the newest release's combined file,
# checked against its recorded digest like the files above. build.py finds
# kanjivg.xml next to jmdict-eng.json and builds learner-strokes.sqlite.gz.
release="$(release_of KanjiVG/kanjivg)"
echo "KanjiVG release: $(python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])' <<<"$release")"
get_asset 'kanjivg-[0-9]+\.xml\.gz' "$dest/kanjivg.xml.gz"
gunzip -f "$dest/kanjivg.xml.gz"

# KRDict (한국어기초사전, National Institute of Korean Language, CC BY-SA 2.0 KR):
# the full dictionary as JSON (seq=223 on its download page, no sign-in).
# build.py --krdict turns it into Korean meanings for Japanese words
# (learner-gloss-kor). The site publishes no checksum; the zip must open and
# the build checks its entry count. A failed download only skips Korean:
# learner-dict-latest keeps the Korean file it has.
# A krdict.zip already in $dest (another runner's copy) is used as is.
# KRDict refuses some runner addresses outright, so connecting gives up
# after 30 s rather than tying up the build.
if [ -f "$dest/krdict.zip" ] || curl -fsSL --connect-timeout 30 --retry 1 --max-time 300 -o "$dest/krdict.zip" "https://krdict.korean.go.kr/dicBatchDownload?seq=223" \
   && python3 -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1]); assert any(n.endswith(".json") for n in z.namelist())' "$dest/krdict.zip"; then
  echo "KRDict: $(python3 -c 'import sys, zipfile; print(", ".join(zipfile.ZipFile(sys.argv[1]).namelist()))' "$dest/krdict.zip")"
else
  rm -f "$dest/krdict.zip"
  echo "::warning::KRDict download failed; building without Korean meanings this time"
fi

# Chinese Wiktionary's Japanese entries (CC BY-SA 4.0), as Kaikki.org's
# wiktextract JSONL: the pages filed under 日语 and under 日語 are two files.
# build.py --zhwikt turns them into Chinese meanings (learner-gloss-zho). Kaikki
# publishes no checksum; each file must be JSON lines and the build checks the
# entry count. A failed download only skips Chinese, like KRDict.
mkdir -p "$dest/zhwikt"
zhwikt_ok=1
for pair in 日语:ja-hans 日語:ja-hant; do
  name="${pair%%:*}" file="$dest/zhwikt/${pair#*:}.jsonl"
  url="https://kaikki.org/zhwiktionary/$(python3 -c 'import sys, urllib.parse; n = urllib.parse.quote(sys.argv[1]); print(n + "/kaikki.org-dictionary-" + n + ".jsonl")' "$name")"
  if ! curl -fsSL --connect-timeout 30 --retry 2 --max-time 600 -o "$file" "$url" \
     || ! python3 -c 'import json, sys; json.loads(open(sys.argv[1], encoding="utf-8").readline())' "$file"; then
    zhwikt_ok=0
  fi
done
if [ "$zhwikt_ok" = 1 ]; then
  echo "Chinese Wiktionary: $(cat "$dest"/zhwikt/*.jsonl | wc -l) entries"
else
  rm -rf "$dest/zhwikt"
  echo "::warning::Chinese Wiktionary download failed; building without Chinese meanings this time"
fi

# Kanjium pitch accents and the JLPT word lists rarely change: pinned to a
# commit, with a checksum per file (audit 2026-12-06). To update, change the
# commit and the checksums in the same PR.
KANJIUM=8a0cdaa16d64a281a2048de2eee2ec5e3a440fa6
JLPT=b062d4e38c4bdd0950ae1d4ec55f04b176182e03
curl -fsSL -o "$dest/accents.txt" "https://raw.githubusercontent.com/mvf/kanjium/$KANJIUM/data/source_files/raw/accents.txt"
for level in 1 2 3 4 5; do
  curl -fsSL -o "$dest/jlpt/n$level.csv" "https://raw.githubusercontent.com/stephenmk/yomitan-jlpt-vocab/$JLPT/original_data/n$level.csv"
done
sha256sum -c - <<EOF2
8bd0dd127dab32ceec94cb03ab1ba6b68858ea73421dfa1731af2f373deb4f20  $dest/accents.txt
7a58f0584e9ec2b0299ccb9b109f3bd03e08b90d129a714307c0a1cb72f07b32  $dest/jlpt/n1.csv
42a4413326e857d701dc9659b2711637ab612304a339fe0d09f4f0f042d3a214  $dest/jlpt/n2.csv
bd4d68c59cfee861351e1bdf9d99818e434392201eabbed4d3657225fe53a3ac  $dest/jlpt/n3.csv
a14dcc7fdc02259b22331a486c6ff66df74c16472c8aeb5a0ebe7e5fa8ee8eb4  $dest/jlpt/n4.csv
07dc6f197b51cc076c65c3c9f23218d10c2b67f76545f5c1c4d9e3750495533a  $dest/jlpt/n5.csv
EOF2
ls -la "$dest" "$dest/jlpt"
