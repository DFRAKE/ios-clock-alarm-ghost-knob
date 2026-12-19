# ios-alarm-qa — iOS 시계 앱 알람 스위치 '흰 노브' 잔상 실험 기록

iOS 기본 시계 앱 알람 목록에서 스위치를 켜고 끌 때, 헤더나 탭 바 근처에 흰 노브 모양 객체가
약 0.4초 동안 보였다 사라지는 현상을 정량으로 기록하고 최소 재현 조건을 찾는 실험이에요.
영상 분석 코드, XCUITest 자동화, 실험 설계, 집계 결과를 공개해요. 원본 영상과 로그는 개인정보 때문에 올리지 않았고,
테스트 알람만 보이는 짧은 시연 클립 하나만 올렸어요.

## 시연
<img src="media/ghost_knob_slow.gif" width="300" alt="흰 노브 잔상 0.25배속"> 

- 0.25배속 GIF예요. 아래쪽 `03:07` 스위치를 손가락으로 끄는 순간, 위쪽 헤더 유리 밑에 가려진 `02:20` 행 자리
  (`편집`·`+` 버튼 쪽)에 흰 노브가 약 0.4초 떠올라요. 가려진 행의 스위치는 OFF 상태라 OFF 노브 위치에 나타나요.
- 1배속 원본 구간(2초, 여러 번 반복 조작): [media/ghost_knob_1x.mp4](media/ghost_knob_1x.mp4)
- iPhone 15 Plus, iOS 27.2.1, USB 화면 녹화(약 50fps)를 축소한 것이에요.

## 환경
- iPhone 15 Plus, iOS 27.2.1, 다크 모드, 한국어 UI (논리 430×932 pt, @3x → 1290×2796 px)
- Mac: macOS 26.6.2, Apple M4, Xcode 27.2
- Python 3.13 (`requirements.txt`: opencv, numpy, pandas, scipy 등)
- 시뮬레이터에는 시계 앱(`com.apple.mobiletimer`)이 없어서, 시계 앱 실험은 실기기에서만 했어요.

## 방법
1. **영상 분석** (`analysis/`)
   - `detector.py`: 영상에서 정상 노브 모델(크기·x 위치·행 간격)을 학습하고, 트랙 없는 흰 노브를 '흰 객체'로 검출해요.
   - `coordinate_tracker.py`·`delay_v2.py`: 스위치 전환 시각, 스크롤 정지 시각, 흰 객체 위치(행 간격 H 기준)를 구해요.
   - `backtrack.py`·`backtrack_green.py`: 흰 객체 자리 유리 밑에 비치는 가려진 행의 노브 위치·초록빛을 재서 가려진 행의 실제 상태를 추정해요.
2. **실기기 자동화** (`automation/XCUITest/`)
   - 레이블에 `QA_TEST` 가 들어간 테스트 알람만 조작해요. 탭 전에 레이블을 검사하고, 다른 알람 상태가 바뀌면 바로 멈춰요.
   - 테스트가 끝나면 QA 알람을 모두 OFF 로 되돌려요(`ensureAllTestAlarmsOff`).
   - `automation/recorder/`: USB 로 연결된 iPhone 화면을 녹화하는 작은 macOS 도구예요.
3. **최소 재현 앱** (`AlarmQAHost`)
   - `ReproUIKit.swift`: UITabBarController > UINavigationController > UITableView + UISwitch 구성
   - `ReproSwiftUI.swift`: TabView > NavigationStack > List + Toggle 구성

## 결과 (실측)
실험별 기록은 [EXPERIMENTS.md](EXPERIMENTS.md) 에 있어요. 아래는 측정한 값만 적었어요.

- **흰 객체 위치**: 항상 화면에 보이는 첫 행에서 정확히 1행 또는 2행 위(Y0−H, Y0−2H, 편차 ≤0.03H), 또는 탭 바 밑 같은 자리.
  즉 헤더·탭 바 유리에 가려진 '숨은 행'의 스위치 자리예요.
- **흰 객체의 ON/OFF 모양**: 손가락 영상 흰 객체 58건 중 55건이 **숨은 행의 실제 스위치 상태**와 일치했어요
  (Fisher p = 4.7e-6). 누른 행의 새 상태와는 관계가 없었어요(p = 0.42).
- **손가락 vs 자동 탭**: 손가락 조작 영상에서는 반복해서 나왔지만, XCUITest 합성 탭은 약 110회 전환에서 0건이었어요.
  XCUITest 가 연결된 상태로 손가락으로 누르면 18회 중 5건 나왔어요 → "자동화 연결이 현상을 막는다"는 기각했어요.
- **스크롤 정지 후 지연**: 정지 후 3초 넘게 지나서도 나와서 지연은 필수 조건이 아니에요.
- **최소 재현 앱(UIKit, SwiftUI)**: 둘 다 손가락으로 눌러도 재현되지 않았어요(맨눈 판정).
- **설정 앱 스위치 목록**: 같은 조작에서 문제가 보이지 않았어요(맨눈 판정, 녹화 없음).

## 해석 (예상·가설, 검증 전)
- 가설: 다른 스위치를 손가락으로 누를 때, 가려진 행의 노브가 약 0.4초 동안 Liquid Glass 효과 위로 그려진다.
- 합성 탭에서 안 나오는 이유는 터치 이벤트 특성(누름 시간·이동) 차이로 보고 있어요. 아직 확인하지 않았어요.
- 기본 UIKit·SwiftUI 부품과 설정 앱에서는 안 보이므로, Liquid Glass 공통 문제보다 시계 앱 목록 구현 고유 문제일 가능성이 커요.
- 지속 시간(중앙값 0.35~0.38초)이 스위치 전환 애니메이션 길이와 비슷해서, 전환 때 목록이 행을 다시 구성하며
  가려진 행의 스위치도 함께 다시 그려지고 그 노브 레이어가 유리 위로 합성되는 것으로 보고 있어요(추정).

## 실행 방법
```sh
scripts/setup.sh                 # .venv 생성 + 검출기 테스트
.venv/bin/python -m pytest -q tests   # 합성 영상으로 검출기 테스트
scripts/analyze.sh <영상 파일>    # 영상 분석 → data/processed/<이름>/
```

실기기 자동화(본인 기기·본인 개발자 계정 필요):
1. `config/experiments.yaml` 의 `signing.team_id` 를 본인 팀 ID 로, `signing.bundle_prefix` 를 본인 접두어(예: `com.example.alarmqa`)로 바꿔요.
2. iPhone 에서 개발자 모드와 설정 > 개발자 > UI 자동화를 켜요.
3. 레이블에 `QA_TEST` 가 들어간 알람을 만들어요(사운드 없음 권장). 개인 알람은 건드리지 않아요.
4. `scripts/run_experiment.sh poc` → 확인 후 `scripts/run_experiment.sh poc --allow-toggle`
5. `.venv/bin/python scripts/make_plan.py --labels QA_TEST_01,QA_TEST_02` → `scripts/run_experiment.sh plan data/raw/plans/pilot.json`

기기 UDID 는 `QA_DEVICE` 환경 변수로 줄 수 있어요(없으면 연결된 첫 iPhone).

## 폴더
- `analysis/` 영상 분석·통계 스크립트
- `automation/` XCUITest 프로젝트, 재현 앱, 화면 녹화 도구
- `scripts/` 설치·환경 조사·실험 실행·분석 스크립트
- `tests/` 합성 영상 기반 검출기 테스트
- `docs/` 실험 설계, 문제 해결
- `reports/` 영상 분석 보고서
- `data/manual/` 수동 촬영 배정표·기록 양식, `data/processed/` 집계 CSV(숫자만, 개인정보 없음)

녹화 이름(`rec135253` 등)은 녹화 시작 시각을 딴 식별자예요.

## 현재 상태와 다음 할 일
- 진행 중: SwiftUI 재현 앱(`ReproSwiftUI.swift`)으로 손가락 조작 시 재현 여부 확인
- 미실행: M1·M2 수동 촬영(`docs/experiment-design.md`), 대조군 K1~K3, 터치 방식별 비교 본 실험 집계
- 재현되면 Apple Feedback Assistant 에 제보할 예정이에요.

## 공개하지 않은 것
영상·이미지 프레임, 원본 실행 로그(`data/raw/`), 개인 알람을 다루는 스크립트·테스트는 이 저장소에 없어요.
