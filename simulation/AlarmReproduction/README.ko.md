[English](README.md) · **한국어**

# 알람 한 줄을 켰을 때 셀이 어디서 다시 쓰일까?

[후속 실험과 교차검증](../../reports/reload-timing.ko.md) · 같은 셀이 가려진 줄에 다시 쓰여도 즉시 갱신은 5/5회, 비동기 갱신은 11/11회, 약 0.6초 뒤 갱신은 0/5회 깜빡였어요. 자체 앱에서 관찰한 결과예요.

[앱 코드](AlarmQAHost/Host.swift) · [XCUITest](AlarmQAUITests/Lab.swift) · [그림으로 보는 셀 재사용](../../docs/cell-reuse.ko.md)

시뮬레이터 전용 UIKit 앱이에요. 목록의 알람 24개는 메모리에만 있고, 시스템 시계 앱이나 실제 알람과 연결하지 않아요. 흰 토글을 그리는 레이어나 결함을 추가하지 않았어요.

![전체 갱신과 한 줄 갱신 비교](../../media/row-update.gif)

두 화면에서 모두 아래 알람을 한 번 켰어요. 왼쪽은 앱이 목록 전체를 다시 구성하고 오른쪽은 한 줄만 갱신해요. 상단 + 아래를 보세요. 두 영상 모두 0.25배속이고 녹화가 빈 구간에서는 직전 화면을 유지해요.

## 한 가지 동작으로 비교하기

Xcode에서 이 폴더의 `AlarmQA.xcodeproj`를 열고 **AlarmQA** 스킴과 iPhone 15 Plus 시뮬레이터(iOS 26.4, 세로 430×932pt, 기본 배율)를 선택하세요. Run의 Arguments Passed On Launch에 `-mode reload -upper 0`을 지정하면 02번 알람이 상단에 가려져요. 07번을 한 번 누르고 오른쪽 위 + 아래를 살펴보세요. `-mode reconfigure`로 변경해 다시 실행하면 누른 줄만 갱신해요. 인자를 생략하면 local 모드예요.

| 실행 인자 | 비교할 내용 |
| --- | --- |
| `-mode local` | 모델 저장 후 현재 셀의 글자 표시만 바꿔요. |
| `-mode reload` | 목록 전체를 갱신해요. 모든 알람이 같은 재사용 식별자를 쓰면 다른 알람의 셀을 받을 수 있어요. |
| `-mode reconfigure` | 기존 셀을 유지하고 누른 줄만 재구성해요. |
| `-separate 1` | 알람별로 다른 재사용 식별자를 써요. 전체 갱신은 유지한 채 행 사이의 셀 교환만 제한해요. |
| `-upper 0` 또는 `-upper 1` | 가려진 02번 알람을 꺼두거나 켜둬요. |
| `-deep` | 02번 중심을 화면 위에서 97pt 대신 78pt에 둬요. |
| `-confirm` | 갱신 120ms 뒤 중간 관측을 예약해요. 실제 시각은 로그에서 확인하세요. |

## 자동 검사

이 폴더에서 실행하세요. 아래 명령은 새 시뮬레이터를 만들고 대표 조건을 실행해요. 이미 만든 전용 기기를 쓸 때는 생성 명령 대신 해당 시뮬레이터의 식별자를 SIM에 지정하세요.

```sh
SIM=$(xcrun simctl create AlarmReview-N1 com.apple.CoreSimulator.SimDeviceType.iPhone-15-Plus com.apple.CoreSimulator.SimRuntime.iOS-26-4)
xcrun simctl bootstatus "$SIM" -b
DD=$(mktemp -d)
xcodebuild -DVTSimulatorSetLocation="$HOME/Library/Developer/CoreSimulator/Devices" \
  -project AlarmQA.xcodeproj -scheme AlarmQA \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$DD" \
  -parallel-testing-enabled NO -disableAutomaticPackageResolution test \
  -only-testing:AlarmQAUITests/Lab/testContrast \
  -only-testing:AlarmQAUITests/Lab/testDeepReload0 \
  -only-testing:AlarmQAUITests/Lab/testMainReload0 \
  -only-testing:AlarmQAUITests/Lab/testMainReconfigure0
```

전체 13개 메서드를 실행할 때는 `-only-testing` 네 줄을 빼고 `test`에서 명령을 끝내세요. 한 조건씩 실행하려면 원하는 메서드만 남기세요.

- **Main**은 97pt에서 각 모드와 위 알람 OFF·ON을 조합해 07 → 04 → 07 → 04 순으로 눌러요.
- **Deep**은 78pt에서 같은 여섯 조합으로 07만 한 번씩 눌러요.
- **Contrast**는 97pt·위 알람 OFF에서 앱을 매번 새로 시작해 07을 한 번씩 눌러요. 전체 갱신(A1), 전체 갱신과 행별 재사용 분리(B), 한 줄 재구성(C), 전체 갱신 복원(A2) 순서예요.

테스트는 대상의 위치와 조작 가능 여부, 탭 전후 접근성 값 전환을 확인해요. **테스트 성공만으로 깜빡임을 판정할 수 없어요.** 화면 녹화와 모델·셀 기록을 별도로 대조해야 해요. 탭이 취소되면 실패 기록을 남기고 재시도는 별도 시행으로 구분하세요.

## 셀 추적

앱은 시작할 때마다 앱 컨테이너의 `Documents/events.jsonl`을 초기화해요. 로그를 보관하려면 조건별로 한 번씩 실행하고 다음 실행 전에 복사하세요. Contrast는 마지막 A2만 남으므로 각 단계의 로그가 필요하면 위 실행 인자를 사용해 개별 실행하세요.

```sh
DATA=$(xcrun simctl get_app_container "$SIM" org.example.AlarmReproduction.AlarmQAHost data)
cat "$DATA/Documents/events.jsonl"
xcrun simctl shutdown "$SIM"
```

같은 실행 안에서 `before.rows.qa07.cell`과 `settled.rows.qa02.cell`을 비교하세요. 각 줄에서 event가 before 또는 settled인 레코드를 골라 rows를 읽으면 돼요. 두 번호가 같고 02의 model 값이 유지됐다면 아래에서 탭한 셀이 위 알람을 다시 표시한 거예요. 셀마다 UISwitch 하나가 있고 bind가 새 알람 상태를 반영해요. 갱신 직후 attached가 false인 경우 그 시점의 셀은 미확인이에요. 이 기록으로 UIKit 내부 애니메이션의 동작까지 알 수는 없어요.

## 보존한 실험과 공개판의 차이

본시험·보완·확인에 따로 빌드했던 코드를 확인용 앱 기반으로 통합했어요. 초기 위치와 중간 표본은 실행 인자로 선택하며 본시험에도 separatePool 필드가 기록돼요. 테스트에 전환 성공 검사를 추가했고 앱 식별자와 프로젝트 대상은 시뮬레이터 전용으로 분리했어요. 과거 파일럿과 실패 보충 시행은 자동 반복하지 않아요. 원본과 같은 창 배치를 유지해 Xcode 27.2에서는 기존 창 초기화 API 및 UIScene 수명 주기 경고가 나와요. 이후 SDK로 이전할 때는 위치와 셀 전환을 다시 검증해야 해요.

## 공개판 실행 검증

Xcode 27.2, iPhone 15 Plus 시뮬레이터, iOS 26.4에서 위 대표 검사 4개와 나머지 9개를 나누어 실행했어요. 두 실행 모두 통과했고 13탭과 21탭에서 각각 기대한 접근성 값 전환을 확인했어요. 전체 13개를 한 번에 실행하려면 위 명령에서 네 줄의 `-only-testing` 옵션을 빼고 `test`에서 명령을 끝내세요.

97pt에서 07을 처음 켠 뒤 02와 07을 담당한 셀 번호는 한 줄 재구성에서 2·7, 전체 갱신에서 7·12였어요. 두 조건에서 02 값은 꺼짐을 유지했어요. 셀 번호는 실행마다 달라질 수 있어요. 이 검증에서는 화면 픽셀을 새로 판독하지 않았어요. [기존 녹화에서 분석한 34건](../../reports/cell-reuse.ko.md)은 별도 표본이에요.
