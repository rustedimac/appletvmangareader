#!/bin/zsh
# Runs the harness on one "AI Spike" simulator and takes screenshots.
# usage: sim_shots.sh <udid> <label> <app path> <dict path> <out dir> <local-only out dir> <samples dir>
set -u
U=$1; L=$2; APP=$3; DICT=$4; OUT=$5; LOCAL=$6; S=$7
BID=com.rustedimac.spike.LearnerHarness
xcrun simctl boot $U 2>/dev/null; xcrun simctl bootstatus $U -b >/dev/null 2>&1
xcrun simctl install $U $APP
shot() { # name page title tapX tapY word outdir [extra args]
  local name=$1 page=$2 title=$3 tx=$4 ty=$5 word=$6 dir=$7; shift 7
  local rep=$dir/${L}_${name}.json; rm -f $rep
  xcrun simctl terminate $U $BID >/dev/null 2>&1
  xcrun simctl launch $U $BID -page $page -dict $DICT -title "$title" -tapX $tx -tapY $ty -word "$word" -autoTranslate YES -report $rep "$@" >/dev/null
  for i in $(seq 1 60); do [[ -s $rep ]] && grep -q translationStatus $rep && grep -q 'translationResult\|translationError' $rep && break; sleep 1; done
  sleep 3
  xcrun simctl io $U screenshot --type=png $dir/${L}_${name}.png >/dev/null 2>&1
}
shot pepper $S/A/ep03_The-secret-ingredients/low-res/ja_Pepper-and-Carrot_by-David-Revoy_E03P02.jpg "Pepper&Carrot ep. 3 (ja)" 0.385 0.867 集めてる $OUT -autoSave YES
shot ndl $S/B/full/915241_26.jpg "珍助と平太郎 (1918, NDL)" 0.70 0.72 "" $OUT
xcrun simctl terminate $U $BID >/dev/null 2>&1
xcrun simctl shutdown $U
