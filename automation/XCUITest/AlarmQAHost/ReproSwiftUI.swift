import SwiftUI

// 원인 분석용 재현 화면 2 (SwiftUI). UIKit 재현(ReproUIKit)에서는 손가락으로도 흰 객체가 안 나왔다(2026-12-19 사용자 확인).
// 시계 앱 알람 목록이 SwiftUI List + Toggle 일 가능성을 본다. 구성: TabView(4) > NavigationStack > List(.plain) > Toggle,
// 툴바 "편집"·"+", 섹션 머리 "기타". 화면 왼쪽 위 "조건" 메뉴로 UIKit 화면과 오갈 수 있다.

struct ReproRow: Identifiable { let id: Int; let time: String; var isOn: Bool }

struct ReproSwiftUIRoot: View {
    @State private var rows: [ReproRow] = ReproSwiftUIRoot.makeRows()

    static func makeRows() -> [ReproRow] {
        var t: [String] = []
        for i in 0..<8 { t.append(String(format: "02:%02d", i * 3)) }
        for i in 1...12 { t.append(String(format: "03:%02d", i)) }
        for i in 0..<10 { t.append(String(format: "%02d:%02d", 4 + i / 2, (i % 2) * 30)) }
        var out: [ReproRow] = []
        for (i, s) in t.enumerated() { out.append(ReproRow(id: i, time: s, isOn: i % 5 == 2)) }
        return out
    }

    var body: some View {
        TabView(selection: .constant(1)) {
            Text("세계 시계").tabItem { Label("세계 시계", systemImage: "globe") }.tag(0)
            NavigationStack {
                List {
                    Section("기타") {
                        ForEach($rows) { $r in
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(r.time).font(.system(size: 52, weight: .light))
                                    Text(String(format: "REPRO_%02d", r.id)).font(.footnote)
                                }
                                Spacer()
                                Toggle("", isOn: $r.isOn).labelsHidden()
                            }
                            .frame(height: 85)
                        }
                    }
                }
                .listStyle(.plain)
                .navigationTitle("알람")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu("조건") {
                            Button("UIKit 화면으로 (앱이 닫혀요)") { UserDefaults.standard.set("uikit", forKey: "mode"); exit(0) }
                        }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("편집") {}
                        Button { } label: { Image(systemName: "plus") }
                    }
                }
            }
            .tabItem { Label("알람", systemImage: "alarm.fill") }.tag(1)
            Text("스톱워치").tabItem { Label("스톱워치", systemImage: "stopwatch.fill") }.tag(2)
            Text("타이머").tabItem { Label("타이머", systemImage: "timer") }.tag(3)
        }
        .preferredColorScheme(.dark)
    }
}
