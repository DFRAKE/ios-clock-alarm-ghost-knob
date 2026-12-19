import Foundation
import ObjectiveC
import XCTest

/// XCUITest 는 탭 전후로 앱이 '조용해질 때'(애니메이션 종료)까지 기다린다(실측 1.6~1.7s).
/// 스크롤 직후 짧은 지연을 재려면 이 대기를 꺼야 한다. 비공개 메서드를 no-op 으로 바꾸므로 실험 전용.
/// 대상 앱(시계)은 바꾸지 않는다. 테스트 러너 프로세스 안에서만 동작.
enum FastTap {
    private static var done = false
    static func disableQuiescenceWait() -> [String] {
        guard !done else { return [] }
        done = true
        var patched: [String] = []
        for cls in ["XCUIApplicationProcess", "XCUIApplicationImpl"] {
            guard let c = NSClassFromString(cls) else { continue }
            for sel in ["waitForQuiescenceIncludingAnimationsIdle:", "waitForQuiescenceIncludingAnimationsIdle:isPreEvent:"] {
                let s = NSSelectorFromString(sel)
                guard let m = class_getInstanceMethod(c, s) else { continue }
                let block: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
                method_setImplementation(m, imp_implementationWithBlock(block))
                patched.append("\(cls).\(sel)")
            }
        }
        QALog.emit("fast_tap", ["patched": patched])
        return patched
    }
}
