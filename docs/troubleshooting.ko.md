[English](troubleshooting.md) · **한국어** · [저장소 안내](../README.ko.md)

> 초기 실기기 조사용 문서예요. [시뮬레이터 재현 앱](../simulation/AlarmReproduction/README.ko.md)은 실기기 연결이나 설정 변경이 필요 없어요. 기존 자동화는 안전성 검증이 끝나지 않아 개인 알람에 사용하면 안 돼요.

# 문제 해결

## 시뮬레이터에 시계 앱이 없음
iOS 시뮬레이터 런타임에는 com.apple.mobiletimer 가 없다. 시계 앱 검증은 실기기에서만 가능.
드라이버 로직은 `AlarmQAHost` 모의 목록으로 시뮬레이터에서 먼저 검증한다.

## 실기기가 목록에 안 보임
USB 연결 → 잠금 해제 → "이 컴퓨터를 신뢰" → 설정 > 개인정보 보호 및 보안 > 개발자 모드 켜기(재시동).
`xcrun devicectl list devices` 로 확인.

## 첫 실기기 실행에서 서명 오류
Xcode > Settings > Accounts 에 Apple ID 로그인 필요. 러너 번들 ID 는 `<signing.bundle_prefix>.AlarmQAHost` (예: `com.example.alarmqa.AlarmQAHost`).
기기에서 설정 > 일반 > VPN 및 기기 관리 에서 개발자 앱 신뢰.

## 화면 밖 알람을 탭하면 엉뚱한 곳이 눌림
트리의 화면 밖 행은 자리표시 frame(x=0, y=-5876 또는 y=165)을 준다. `scrollUntilVisible(label:)` 로
시각순 비교 스크롤 → `waitForSettle()` → 스위치 요소 `tap()` 순서를 지킨다.

## 실행할 때마다 '알람 추가' 화면이 떠 있음
시계 앱이 이전 화면을 복원한다. `openAlarmTab()` 이 '알람 추가/편집' 화면을 취소(저장 없음)로 닫는다.

## UI 테스트가 "Timed out while enabling automation mode"
iPhone 설정 > 개발자 > UI 자동화 활성화.
