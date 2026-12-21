# Reload timing / 갱신 시점 비교

[English instructions and measurements](../../reports/reload-timing.md) · [한국어 실행 방법과 측정 결과](../../reports/reload-timing.ko.md)

Open AlarmQA.xcodeproj and press ⌘U on an iPhone 15 Plus simulator running iOS 26.4. Use a fresh simulator or test container. The test writes per-case logs in the sample app and may replace logs from earlier runs. It does not access Clock.

iOS 26.4의 iPhone 15 Plus 시뮬레이터에서 AlarmQA.xcodeproj를 열고 ⌘U를 누르세요. 전용 시뮬레이터나 새 테스트 컨테이너를 사용하세요. 재현 앱 내부의 조건별 로그는 다시 실행하면 바뀔 수 있어요. 시계 앱에 접근하지 않아요.

[Eight test cases](AlarmQAUITests/Lab.swift) · [UIKit app](AlarmQAHost/Host.swift) · [CSV](../../data/processed/reload-timing/)
