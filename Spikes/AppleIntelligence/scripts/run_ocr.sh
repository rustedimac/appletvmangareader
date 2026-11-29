#!/bin/zsh
# Runs the OCR configuration matrix. Usage: run_ocr.sh <samples dir> <out dir>
# One ocr-bench process per configuration so peak memory is per configuration.
set -u
S=$1; O=$2/ocr; B=$(dirname $0)/../.build/release/ocr-bench
mkdir -p $O
python3 -I $(dirname $0)/make_crops.py $S/gt $O/_crops

run() { # set lang tag files... -- extra args
  local set=$1 lang=$2 tag=$3; shift 3
  local -a files extra; local seen=0
  for a in "$@"; do if [[ $a == "--" ]]; then seen=1; elif (( seen )); then extra+=$a; else files+=$a; fi; done
  [[ -f $O/$set/$tag/.done ]] && return
  rm -rf $O/$set/$tag
  # full timing repeats only for the four main configurations; one warm repeat for the rest
  case $tag in vnA|swA|doc|live) ;; *) extra+=(--repeat 1) ;; esac
  if [[ -n $lang ]]; then $B --lang $lang --tag $tag --out $O/$set $extra $files >> $O/$set.log 2>&1
  else $B --tag $tag --out $O/$set $extra $files >> $O/$set.log 2>&1; fi
  touch $O/$set/$tag/.done
}

matrix() { # set lang files...
  local set=$1 lang=$2; shift 2
  run $set $lang vnA "$@" -- --engine vnA
  run $set $lang vnA_nocorr "$@" -- --engine vnA --nocorr
  run $set $lang vnA_auto "$@" -- --engine vnA --auto
  run $set "" vnA_autoonly "$@" -- --engine vnA --auto
  run $set $lang vnF "$@" -- --engine vnF
  run $set $lang swA "$@" -- --chars --engine swA
  run $set $lang swA_nocorr "$@" -- --engine swA --nocorr
  run $set $lang swA_auto "$@" -- --engine swA --auto
  run $set "" swA_autoonly "$@" -- --engine swA --auto
  run $set $lang swF "$@" -- --engine swF
  run $set $lang doc "$@" -- --chars --engine doc
  run $set $lang doc_nocorr "$@" -- --engine doc --nocorr
  run $set "" doc_autoonly "$@" -- --engine doc --auto
  run $set $lang live "$@" -- --engine live
  run $set "" live_autoonly "$@" -- --engine live
  for e in vnA swA doc live; do
    run $set $lang ${e}_down1200 "$@" -- --engine $e --variant down:1200
    run $set $lang ${e}_down800 "$@" -- --engine $e --variant down:800
  done
}

Aja=($S/A/*/hi-res/ja_*P??.jpg); Akr=($S/A/*/hi-res/kr_*P??.jpg)
Lja=($S/A/*/low-res/ja_*P??.jpg); Lkr=($S/A/*/low-res/kr_*P??.jpg)
D=($S/D/sel/*.jpg); Bf=($S/B/full/*.jpg); C=($S/C/gotham/1.jpg $S/C/memil/1.jpg)

matrix A_ja ja-JP $Aja
matrix A_kr ko-KR $Akr
matrix D ja-JP $D
for e in swA doc; do
  run A_ja ja-JP ${e}_crops $Aja -- --engine $e --variant crops --crops $O/_crops/crops_A_ja.json
  run A_kr ko-KR ${e}_crops $Akr -- --engine $e --variant crops --crops $O/_crops/crops_A_kr.json
  run D ja-JP ${e}_crops $D -- --engine $e --variant crops --crops $O/_crops/crops_D.json
  run D ja-JP ${e}_up2 $D -- --engine $e --variant up:2
  run Alow_ja ja-JP ${e} $Lja -- --engine $e
  run Alow_kr ko-KR ${e} $Lkr -- --engine $e
  run Alow_ja ja-JP ${e}_up2 $Lja -- --engine $e --variant up:2
  run Alow_kr ko-KR ${e}_up2 $Lkr -- --engine $e --variant up:2
done
for e in vnA swA doc live; do
  run B ja-JP $e $Bf -- --engine $e
  run B ja-JP ${e}_down2400 $Bf -- --engine $e --variant down:2400
  run B ja-JP ${e}_down1200 $Bf -- --engine $e --variant down:1200
  run C ko-KR $e $C -- --engine $e
  run C ko-KR ${e}_tiled $C -- --engine $e --variant tiled
done
echo done
