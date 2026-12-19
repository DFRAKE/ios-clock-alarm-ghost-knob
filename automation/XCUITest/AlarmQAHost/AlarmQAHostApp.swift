import SwiftUI

// UI Test Runner 호스트 겸 "모의 알람 목록".
// 시뮬레이터에는 시계 앱이 없어서, 드라이버의 행 식별·좌표·스크롤 측정·토글/복구 로직을
// 이 화면으로 먼저 검증한다. 실제 버그 재현과는 무관하다(대상은 실기기 시계 앱).
//
// 실행 인자:
//   -rowCount N      행 개수 (기본 20)
//   -qaPrefix TEXT   테스트 알람 레이블 접두어 (기본 QA_TEST). 짝수 행만 테스트 알람으로 만든다.

struct MockAlarm: Identifiable {
    let id: Int
    let time: String
    let label: String
    var isOn: Bool
}

@main
struct AlarmQAHostApp: App {
    var body: some Scene {
        // 원인 분석용 재현 화면. mode: swiftui(기본)/uikit/mock(예전 모의 목록, 실행 인자 -mode mock).
        WindowGroup {
            switch UserDefaults.standard.string(forKey: "mode") {
            case "mock": MockAlarmList()
            case "uikit": ReproUIKitRoot().ignoresSafeArea()
            default: ReproSwiftUIRoot()   // 기본: SwiftUI 재현(UIKit 재현은 손가락으로도 안 나옴)
            }
        }
    }
}

struct MockAlarmList: View {
    @State private var alarms: [MockAlarm] = {
        let d = UserDefaults.standard
        let n = d.integer(forKey: "rowCount") > 0 ? d.integer(forKey: "rowCount") : 20
        let prefix = d.string(forKey: "qaPrefix") ?? "QA_TEST"
        return (0..<n).map { i in
            let h = 5 + i / 2, m = (i % 2) * 30
            let label = i % 2 == 0 ? String(format: "%@_%02d", prefix, i) : "Personal \(i)"
            return MockAlarm(id: i, time: String(format: "%d:%02d", h, m), label: label, isOn: i % 3 == 0)
        }
    }()

    var body: some View {
        TabView {
            NavigationStack {
                List($alarms) { $alarm in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(alarm.time).font(.system(size: 52, weight: .light))
                            Text(alarm.label).font(.subheadline)
                        }
                        Spacer()
                        Toggle(isOn: $alarm.isOn) { Text("\(alarm.time), \(alarm.label)") }
                            .labelsHidden()
                            .accessibilityLabel("\(alarm.time), \(alarm.label)")
                            .accessibilityIdentifier("alarm_switch_\(alarm.id)")
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("alarm_row_\(alarm.id)")
                }
                .listStyle(.plain)
                .navigationTitle("Alarms")
            }
            .tabItem { Label("Alarms", systemImage: "alarm.fill") }
            Text("World Clock").tabItem { Label("World Clock", systemImage: "globe") }
        }
    }
}
