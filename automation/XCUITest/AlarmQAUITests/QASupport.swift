import XCTest

/// 실험 로그. 한 줄에 하나씩 `QALOG {json}` 형식으로 stdout 에 쓰고,
/// 같은 내용을 테스트 러너 임시 파일에도 남겨 xcresult 첨부로 회수한다.
/// 호스트(scripts/run_experiment.sh)는 xcodebuild 출력에서 QALOG 줄만 뽑아 JSONL/CSV 로 만든다.
///
/// 시각: wall = Unix epoch(기기 시계), mono = 부팅 후 단조 시각(초). 영상 동기화는 mono 차이를 쓴다.
/// 좌표 단위는 모두 iOS 논리 좌표 pt. 영상 px 변환은 `screen` 이벤트의 scale 로 한다.
enum QALog {
    private static let lock = NSLock()
    private static var lines: [String] = []
    static let runID: String = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmmss"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }()

    static func emit(_ event: String, _ fields: [String: Any] = [:]) {
        var d = fields
        d["event"] = event
        d["run"] = runID
        d["wall"] = Date().timeIntervalSince1970
        d["mono"] = ProcessInfo.processInfo.systemUptime
        guard JSONSerialization.isValidJSONObject(d),
              let data = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]),
              let s = String(data: data, encoding: .utf8) else {
            print("QALOG {\"event\":\"log_error\",\"for\":\"\(event)\"}")
            return
        }
        lock.lock(); lines.append(s); lock.unlock()
        print("QALOG " + s)
    }

    /// 지금까지의 로그를 xcresult 첨부로 남긴다 (stdout 이 잘렸을 때의 백업).
    static func attach(to testCase: XCTestCase, name: String = "qalog") {
        lock.lock(); let body = lines.joined(separator: "\n"); lock.unlock()
        let a = XCTAttachment(string: body)
        a.name = "\(name)_\(runID).jsonl"
        a.lifetime = .keepAlways
        testCase.add(a)
    }
}

/// 호스트가 넘기는 설정. xcodebuild 는 `TEST_RUNNER_` 접두어가 붙은 환경 변수를
/// 접두어를 떼고 테스트 러너에 전달한다(실기기 포함). 예: TEST_RUNNER_QA_MARKER=QA_TEST
struct QAConfig {
    let bundleID: String
    let marker: String
    let tabLabels: [String]
    let allowToggle: Bool
    let planJSON: String?
    let startTrial: Int

    static func fromEnvironment() -> QAConfig {
        let env = ProcessInfo.processInfo.environment
        let plan: String? = env["QA_PLAN_B64"].flatMap { Data(base64Encoded: $0) }.flatMap { String(data: $0, encoding: .utf8) }
        return QAConfig(
            bundleID: env["QA_BUNDLE_ID"] ?? "dev.qa.AlarmQAHost",
            marker: env["QA_MARKER"] ?? "QA_TEST",
            tabLabels: (env["QA_TAB_LABELS"] ?? "알람,Alarms,Alarm").split(separator: ",").map(String.init),
            allowToggle: env["QA_ALLOW_TOGGLE"] == "1",
            planJSON: plan,
            startTrial: Int(env["QA_START_TRIAL"] ?? "0") ?? 0
        )
    }

    var asLogFields: [String: Any] {
        ["bundle_id": bundleID, "marker": marker, "tab_labels": tabLabels,
         "allow_toggle": allowToggle, "has_plan": planJSON != nil, "start_trial": startTrial]
    }
}

enum QAError: Error, CustomStringConvertible {
    case appNotFound(String)
    case tabNotFound([String])
    case noTestAlarm(String)
    case safetyViolation(String)
    case stateDidNotChange(String)
    case unexpectedChange(String)

    var description: String {
        switch self {
        case .appNotFound(let s): return "앱을 실행하지 못함: \(s)"
        case .tabNotFound(let l): return "알람 탭을 찾지 못함: \(l)"
        case .noTestAlarm(let m): return "표식 '\(m)' 이 붙은 테스트 알람이 없음"
        case .safetyViolation(let s): return "안전 규칙 위반으로 중단: \(s)"
        case .stateDidNotChange(let s): return "스위치 상태가 바뀌지 않음: \(s)"
        case .unexpectedChange(let s): return "테스트 대상이 아닌 알람 상태가 바뀜: \(s)"
        }
    }
}

extension CGRect {
    var logDict: [String: Double] {
        ["x": Double(minX), "y": Double(minY), "w": Double(width), "h": Double(height),
         "mid_x": Double(midX), "mid_y": Double(midY)]
    }
}
