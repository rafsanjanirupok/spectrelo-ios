#!/usr/bin/env bash
# On GitHub's Mac: builds for the simulator, then takes the pictures, or runs the tour test while filming it.
set -euo pipefail
PART="${1:?pictures, film or scroll}"
# previews.plan comes from publish.sh: SCREENS and FILMS ("full" for everything, empty for none).
SCREENS=full FILMS=full; [ ! -f previews.plan ] || . ./previews.plan
step() { echo "== ${SECONDS}s $*"; } # shows where the minutes go
case "$PART" in pictures) WANT="$SCREENS" ACTION=build;; scroll) WANT="${TESTS:--:test26TeacherPaper -:test25Batch -:test24CourseExam -:test40PracticeSession -:test41OwnQuestions -:test42MockExam -:test30Classes -:test31ClassTalk -:test32StudyGroups -:test33PlannerWeek -:test34PlannerPlans -:test35HscAndReady -:test36Dictionary -:test37ProgressNoticesAndCompare -:test38OwnSubjects -:test23Files -:test22Kept -:test21Shop -:test14Island -:test20Today -:test19Courses -:test16Slides -:test17Exams -:test18Bank -:test12Home -:test13Reader -:test1Tour -:test11Settings -:test43Paying -:test44Care -:test45Assistant -:test46StartAndFreeLesson -:test47ThoughtPad -:test48Decks -:test49NextStepAndOwnSearch -:test9Pace}" ACTION=build-for-testing;; *) WANT="$FILMS" ACTION=build-for-testing;; esac
mkdir -p out
[ -z "${ONLY-}" ] || WANT="$ONLY" # the iPad round has its own few
[ -n "$WANT" ] || { echo "nothing asked" | tee out/none.txt; exit 0; }
APP_ID=com.spectrelo.student
OUT="$PWD/out"; mkdir -p "$OUT"
phone="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
all=[(k,x) for k,v in d.items() if "iOS-26" in k or "iOS-27" in k for x in v]
import os
for want in (("iPad Pro 11-inch","iPad Air 11-inch","iPad") if os.environ.get("PAD") else ("iPhone 17 Pro","iPhone 17")):
    hit=[x["udid"] for k,x in sorted(all,key=lambda p:p[0],reverse=True) if (x["name"].startswith(want) if os.environ.get("PAD") else x["name"]==want)]
    if hit: print(hit[0]); break')"
echo "simulator $phone"
xcrun simctl boot "$phone" || true
step "building ($ACTION)"
xcodebuild -project Spectrelo.xcodeproj -scheme Spectrelo -configuration Debug -destination "id=$phone" -derivedDataPath build COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES SWIFT_OPTIMIZATION_LEVEL=-O $ACTION > sim.log 2>&1 \
  || { grep -E "error:|FAILED" sim.log | sort -u | head -60; tail -15 sim.log; exit 1; }
step "built, simulator starting"
xcrun simctl bootstatus "$phone" -b > /dev/null
step "simulator ready"
xcrun simctl ui "$phone" appearance light; xcrun simctl ui "$phone" content_size large # as new: the parts share one Mac
xcrun simctl status_bar "$phone" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$phone" build/Build/Products/Debug-iphonesimulator/Spectrelo.app

shot() { take "$@" || echo "missed: $1"; } # one bad screen does not cost the others
take() { # <file> <screen> <language> <locale> [more launch arguments]
  xcrun simctl terminate "$phone" $APP_ID 2>/dev/null || true
  xcrun simctl launch "$phone" $APP_ID -demo YES -screen "$2" -AppleLanguages "($3)" -AppleLocale "$4" "${@:5}" > /dev/null
  sleep "${WAIT:-3}"
  xcrun simctl io "$phone" screenshot --type=png "$OUT/$1.png" > /dev/null 2>&1
  sips -Z 1400 -s format jpeg -s formatOptions 82 "$OUT/$1.png" --out "$OUT/$1.jpg" > /dev/null && rm "$OUT/$1.png"
}
if [ "$PART" = pictures ]; then
xcrun simctl ui "$phone" appearance light
WAIT=12 shot warmup today en en_US; rm -f "$OUT/warmup.jpg"
if [ "$WANT" != full ]; then
  # "bn:course" and "ar:course" are the same screen in the other two languages.
  # "law:today" is the same screen for a student of law who is new here.
  for s in $WANT; do case $s in law:*) shot "law-${s#*:}" ${s#*:} en en_US -student law;; paper:*|desert:*|night:*|vice:*|rose:*|plum:*) shot "theme-${s%%:*}-${s#*:}" ${s#*:} en en_US -theme ${s%%:*};; bn:*) shot "bangla-${s#*:}" ${s#*:} bn bn_BD;; ar:*) shot "arabic-${s#*:}" ${s#*:} ar ar_SA;; *) shot "light-$s" $s en en_US;; esac; done; step "pictures"; ls -lh "$OUT"; exit 0
fi
for s in signin setup1 setup2 setup3 today books shelf folder book kept saved reader exams exam-rules exam result exam-again exam-saved exam-ranking bank bank-chapter bank-result courses course lesson shop item item-book item-course search you account studies study home appearance notifications privacy ai; do shot "light-$s" $s en en_US; done
for s in today books exams exam result item setup1; do shot "bangla-$s" $s bn bn_BD; done
for s in today books exams exam result item signin setup1 you; do shot "arabic-$s" $s ar ar_SA; done
xcrun simctl ui "$phone" appearance dark
for t in paper desert night vice rose plum; do shot "theme-$t" today en en_US -theme $t; done
shot theme-vice-books books en en_US -theme vice; shot theme-desert-item item en en_US -theme desert
for s in signin today books exams exam result item appearance; do shot "dark-$s" $s en en_US; done
for t in paper rose plum; do shot "theme-$t-night" today en en_US -theme $t; done
shot dark-you you en en_US
xcrun simctl ui "$phone" appearance light
xcrun simctl ui "$phone" content_size accessibility-large
for s in today exam item; do shot "large-$s" $s en en_US; done
step "pictures"; ls -lh "$OUT"; exit 0
fi

bad=0
film() { # <file or -> <test>: filming starts when the test does
  local log="$2.log" film=; rm -rf "$2.xcresult" "kept-$2"
  xcodebuild -project Spectrelo.xcodeproj -scheme Spectrelo -destination "id=$phone" -derivedDataPath build test-without-building "-only-testing:SpectreloUITests/TourTests/$2" -resultBundlePath "$2.xcresult" > "$log" 2>&1 & local run=$!
  if [ "$1" != - ]; then
    until grep -q "Test Case.*started" "$log" || ! kill -0 $run 2> /dev/null; do sleep 0.5; done
    xcrun simctl io "$phone" recordVideo --codec=h264 --force "$OUT/$1.mp4" > /dev/null 2>&1 & film=$!
  fi
  wait $run || bad=1
  xcrun xcresulttool export attachments --path "$2.xcresult" --output-path "kept-$2" > /dev/null 2>&1 && python3 - "kept-$2" "$OUT" <<'P' || true
import json,subprocess,sys
for t in json.load(open(sys.argv[1]+"/manifest.json")):
    for a in t["attachments"]:
        n=a["suggestedHumanReadableName"].split("_")[0]
        if a.get("isAssociatedWithFailure") and a["exportedFileName"].endswith((".png",".jpeg",".heic")): n="failed-"+sys.argv[1]
        if n.startswith(("scroll-","failed-")): subprocess.run(["sips","-Z","1400","-s","format","jpeg","-s","formatOptions","80",sys.argv[1]+"/"+a["exportedFileName"],"--out",f"{sys.argv[2]}/{n}.jpg"],stdout=subprocess.DEVNULL)
P
  if [ -n "$film" ]; then kill -INT $film; wait $film || true; fi
  grep -E "Test Case|error:|PACE|\*\* TEST" "$log" | tail -40 || true
  # What was measured and what failed, whole, before the long story that is cut short.
  grep -E "error:|PACE" "$log" | sed "s#$HOME#~#g" | sort -u > "$OUT/found-$2.txt" || true; grep "error:" "$log" | sed "s#$HOME#~#g" | sort -u || true
  local lines=60; if grep -q "' failed (" "$log"; then lines=600; fi # a failed one tells all it did
  sed "s#$HOME#~#g" "$log" | tail -$lines >> "$OUT/test-log.txt"
}
[ "$WANT" != full ] || WANT="tour:test1Tour scroll-light:test4ScrollLight scroll-dark:test5ScrollDark themes:test6Themes settings:test11Settings home:test12Home reader:test13Reader island:test14Island setup:test7Setup -:test2LanguageChangesInTheApp -:test3SignInScreen -:test8Edges -:test9Pace}"
xcrun simctl launch "$phone" $APP_ID -demo YES > /dev/null; sleep 20; xcrun simctl terminate "$phone" $APP_ID 2>/dev/null || true; step "warm"
for f in $WANT; do film "${f%%:*}" "${f#*:}"; step "$f"
  if [ "$f" = -:test16Slides ]; then xcrun simctl spawn "$phone" log show --last 3m --style compact --predicate 'subsystem == "com.spectrelo.focus"' 2>/dev/null | cut -c1-200 | tail -80 > "$OUT/book-log.txt" || true; fi
  if [ "$f" = -:test14Island ]; then # what the card outside the app itself had to say
    xcrun simctl spawn "$phone" log show --last 4m --style compact --predicate '(subsystem == "com.spectrelo.focus") OR (process CONTAINS "SpectreloWidgets") OR (process == "liveactivitiesd") OR (process == "SpringBoard" AND eventMessage CONTAINS[c] "activity" AND eventMessage CONTAINS "com.spectrelo") OR (eventMessage CONTAINS "FocusIntent") OR (process == "runningboardd" AND eventMessage CONTAINS "com.spectrelo.student" AND eventMessage CONTAINS[c] "state") OR (eventMessage CONTAINS[c] "SpectreloWidgets" AND messageType == error)' 2>/dev/null | cut -c1-300 | tail -900 > "$OUT/island-log.txt" || true
  fi
done
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i spectrelo || echo "no crash of ours"
ls -lh "$OUT"
exit $bad
