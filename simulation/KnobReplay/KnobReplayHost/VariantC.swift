import UIKit

@MainActor final class VariantC: Mechanism {
  private enum Slot: Hashable {
    case shared
    case row(Int)
  }
  private struct Feedback {
    let lease: VariantB
    let resting: CGAffineTransform
    let animator: UIViewPropertyAnimator
  }
  private var running: [Slot: Feedback] = [:]
  private var sequence = 0
  private var stack = [VariantB]()
  var idle: Bool { running.isEmpty && stack.isEmpty }
  func refresh(_ c: SceneContext) {
    for f in running.values { f.lease.refresh(c) }
  }
  init() {}

  func change(_ c: SceneContext, source: Int) {
    guard let part = c.items.first(where: { $0.id == source }) else { return }
    let parallel = ["STACK", "KEEP", "HOLD", "OWN"].contains(c.mode)
    let shared = !parallel && c.mode != "FIX"
    let faultyMask = c.mode != "FIX"
    let slot: Slot = shared ? .shared : .row(source)
    // 새 값과 중심은 이미 반영됐어요. 같은 행이 가진 이전 확대만 정리해요.
    if c.mode == "FIX", let current = running[slot],
      current.lease.target.thumb === part.thumb
    {
      end(slot, token: current.lease.token, in: c, reason: "cancelSame")
      part.syncThumb()
    }
    guard !running.values.contains(where: { $0.lease.target.thumb === part.thumb }) else {
      c.note("busy", source)
      return
    }
    sequence += 1
    let token = sequence
    if parallel && c.mode != "KEEP" {
      for f in running.values { f.lease.pause(c) }
    }
    let lease = VariantB(c, target: part, token: token, fault: faultyMask)
    cancel(slot, in: c, replacement: part)
    stack.append(lease)
    lease.pulse(c)
    let thumb = part.thumb
    let resting = thumb.transform
    UIView.performWithoutAnimation { thumb.transform = resting.scaledBy(x: 1.16, y: 1.16) }
    let animator = UIViewPropertyAnimator(duration: c.duration, curve: .easeIn) {
      thumb.transform = resting
    }
    running[slot] = Feedback(lease: lease, resting: resting, animator: animator)
    animator.addCompletion { [weak self, weak c, weak animator] _ in
      guard let self = self, let c = c, let animator = animator,
        self.running[slot]?.animator === animator
      else { return }
      self.end(slot, token: token, in: c, reason: "finish")
    }
    c.note("start." + String(token), source)
    animator.startAnimation()
  }

  private func cancel(_ slot: Slot, in c: SceneContext, replacement: Part) {
    guard let old = running[slot] else { return }
    end(slot, token: old.lease.token, in: c, reason: "cancel", replacement: replacement)
  }

  // 먼저 소유권을 해제해서 중첩된 완료 콜백이 같은 자원을 다시 반환하지 않게 해요.
  private func end(
    _ slot: Slot, token: Int, in c: SceneContext, reason: String, replacement: Part? = nil
  ) {
    guard running[slot]?.lease.token == token,
      let old = running.removeValue(forKey: slot)
    else { return }
    c.note(reason + "." + String(token), old.lease.target.id)
    if old.animator.state == .active { old.animator.stopAnimation(true) }
    UIView.performWithoutAnimation { old.lease.target.thumb.transform = old.resting }
    // 취소된 효과의 표시 복구와 점유표 정리를 구분해요.
    if let next = replacement {
      c.note((next.isOn ? "incomingOn." : "incomingOff.") + String(token), next.id)
    }
    old.lease.stopPulse()
    let useStack = ["STACK", "KEEP", "HOLD"].contains(c.mode)
    let i = useStack ? stack.count - 1 : stack.firstIndex(where: { $0.token == token })!
    let released = stack.remove(at: i)
    c.note("retireBy." + String(token), released.token)
    released.release(c, replacement: replacement)
  }

  func reset(_ c: SceneContext) {
    c.claims.clearLinks()
    for (slot, entry) in Array(running) {
      end(slot, token: entry.lease.token, in: c, reason: "reset")
    }
  }
}
