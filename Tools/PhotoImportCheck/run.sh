#!/bin/zsh
# 사진 등록 인식 점검. 내시간표.json으로 여러 형태의 시간표 이미지를 그리고(render.swift),
# 앱의 TimetableImageImporter를 그대로 컴파일해 읽힌 결과를 정답과 칸 단위로 비교한다(check.swift).
#
#   Tools/PhotoImportCheck/run.sh             맥(Mac Catalyst 대상)에서 실행. 실제 기기 Vision 결과에 가깝다.
#   Tools/PhotoImportCheck/run.sh <sim-udid>  부팅된 iOS 시뮬레이터 안에서 실행. 시뮬레이터 Vision은 조금 덜 읽는다.
#
# 이미지는 임시 폴더에 만들고 경로를 마지막에 출력한다. 시뮬레이터 사진 보관함에 넣으려면 xcrun simctl addmedia.
set -e
cd "$(dirname "$0")/../.."
for app in /Applications/Xcode-beta.app /Applications/Xcode.app; do
  [[ -z $DEVELOPER_DIR && -d $app ]] && export DEVELOPER_DIR=$app/Contents/Developer
done

out=$(mktemp -d)
xcrun swiftc Tools/PhotoImportCheck/render.swift -o $out/render
$out/render 내시간표.json Docs/Design/weekly-grid.png $out

sources=(SchoolTimetable/Models/*.swift SchoolTimetable/Services/TimetableImageImporter.swift Tools/PhotoImportCheck/check.swift)
if [[ -n $1 ]]; then
  xcrun --sdk iphonesimulator swiftc -swift-version 6 -O -target arm64-apple-ios27.0-simulator $sources -o $out/check
  xcrun simctl spawn $1 $out/check $out/*.(png|jpeg|heic)
else
  sdk=$(xcrun --sdk macosx --show-sdk-path)
  xcrun swiftc -swift-version 6 -O -target arm64-apple-ios27.0-macabi -sdk $sdk \
    -Fsystem $sdk/System/iOSSupport/System/Library/Frameworks -L $sdk/System/iOSSupport/usr/lib/swift -L /usr/lib/swift \
    $sources -o $out/check
  $out/check $out/*.(png|jpeg|heic)
fi
echo "이미지: $out"
