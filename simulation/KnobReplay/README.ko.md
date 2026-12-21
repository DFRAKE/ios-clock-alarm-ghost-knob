[English](README.md) · **한국어**

# 가림막과 확대 효과를 분리해 보는 UIKit 예제

[기본 UIKit 셀 재사용 실험](../AlarmReproduction/README.ko.md)

시뮬레이터에서만 빌드하는 별도 Xcode 프로젝트예요. 시계 앱과 연결하지 않고 네 행의 표시를 직접 그려요. 기존 실기기 자동화 프로젝트와 타깃·번들·실행 경로를 공유하지 않아요. 화면 중앙의 두 UISwitch에 앱이 직접 값을 넣고 오른쪽의 손잡이·배경·가림막을 바꿔요. 이 표시부에는 비교하려고 의도적으로 넣은 결함이 있어요.

## 빌드와 실행 범위

이 폴더에서 Xcode와 iOS 26 이상 시뮬레이터 SDK로 빌드할 수 있어요.

```sh
xcodebuild -project KnobReplay.xcodeproj -scheme KnobReplay \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ./DerivedData -disableAutomaticPackageResolution \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

위 명령은 앱과 UI 테스트를 컴파일해요. 화면을 보려면 Xcode에서 **KnobReplay** 스킴과 세로 430×932pt 시뮬레이터를 골라 Run 또는 Test를 사용해요. 이전 실험의 환경은 iOS 26.4, 60Hz였어요. 다른 크기에서는 고정한 표시부가 화면 밖으로 나갈 수 있어요. 입력 간격은 60Hz 기준으로 반올림한 갱신 횟수여서 실제 경과 시간과 다를 수 있어요.

- [Host.swift](KnobReplayHost/Host.swift)가 31장면에서 가시 행 1·2를 150회 바꿔요. 장면마다 순서·초깃값·상대 초를 지정하고 각 가림 위치의 노출 결과는 코드가 결정해요. 위쪽 작은 사각형 열은 장면 번호 + 32 × 전환 단계 + 512를 하위 비트부터 나타내요.
- [VariantB.swift](KnobReplayHost/VariantB.swift)는 화면 중간 기준선의 반대편 마스크까지 빌리는 오류와 반환 시점을 다뤄요. STATE와 EDGE는 화면 복구 뒤 점유를 언제 풀지 달라요. DEFER는 취소한 마스크를 다음 갱신에서 다시 연결해요.
- [VariantC.swift](KnobReplayHost/VariantC.swift)는 확대를 처리해요. 공유 슬롯에서 같은 행이 다시 들어오면 값만 바뀌고 새 확대가 누락될 수 있어요. FIX는 다른 행의 가림막을 만지지 않고 같은 행의 효과만 정리한 뒤 새로 시작해요. 완료 콜백에서 소유 토큰과 애니메이터를 확인해요.
- [Lab.swift](KnobReplayUITests/Lab.swift)는 자체 앱을 시작하고 완료 표시의 검증 결과를 읽어요. 각 장면에서 목표 위치, 시작·반환 수, 점유와 가림 복원, 유휴 상태를 대조해요. FIX 여섯 장면은 33회 확대 시작과 다른 행의 취소·마스크 대여가 없는지도 검사해요. 테스트가 화면 픽셀까지 판독하지는 않아요.

| 장면 | 비교할 동작 |
|---|---|
| 1~6 | 연속 여덟 전환에서 상단·하단 순서와 여섯째 미검출 |
| 7~10 | 첫째부터 셋째까지 약 333ms, 넷째에 남는 반례 |
| 11~16 | 같은 행 재입력 시 기존 확대가 남아 보이는 경우 |
| 17~21, 30~31 | 두 효과의 중첩, 마스크 반환 순서, 시차 |
| 22~24, 25~29 | 연속 11회와 세 전환씩 분리한 지연 대조 |

공개 예제는 본실험의 입력과 결함 분기를 옮기고 창 초기화와 자동 검사를 정리했어요. 장면별 검사는 메모리에서 처리하고 녹화나 로그 파일을 만들지 않아요. 공개본의 빌드를 확인했고, 별도 사본으로 iOS 26.4 시뮬레이터에서 `KnobReplayUITests/Lab/testComparison`을 실행해 1건 통과, 실패 0건을 확인했어요(77.111초). 31장면의 값 변경 150회와 FIX 시작 33회를 포함한 앱 내부 검사예요. 이 실행의 화면 픽셀 재측정은 미실행이에요. [이전 실측표](../../reports/replay-results.md)는 별도로 계측한 이전 앱에서 얻었어요. 갱신 번호 보완, 사후 PRE 대조와 별도 해제 순서 실험은 이 프로젝트의 실행 대상에 포함하지 않아요.
