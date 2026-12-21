import UIKit

// 효과 범위가 잘못 확장될 때도 한 마스크를 두 번 가져가지 않도록 등록해요.
// 취소 시 등록 반환이 누락되면 원래 효과 수명 뒤의 정리 작업만 남아요.
@MainActor final class MaskClaims {
  private var owners: [ObjectIdentifier: Int] = [:]
  private var invalid = Set<ObjectIdentifier>()
  var empty: Bool { owners.isEmpty && invalid.isEmpty }
  func invalidate(_ mask: CALayer) { invalid.insert(ObjectIdentifier(mask)) }
  func needsLink(_ mask: CALayer) -> Bool { invalid.remove(ObjectIdentifier(mask)) != nil }
  func clearLinks() { invalid.removeAll() }

  func take(_ mask: CALayer, id: Int, token: Int, in c: SceneContext) -> Bool {
    let key = ObjectIdentifier(mask)
    if let current = owners[key] {
      c.note("blockedBy." + String(current), id)
      c.note("reject." + String(token), id)
      return false
    }
    owners[key] = token
    c.note("claim." + String(token), id)
    return true
  }

  func giveBack(_ mask: CALayer, id: Int, token: Int, in c: SceneContext) {
    let key = ObjectIdentifier(mask)
    guard owners[key] == token else {
      c.note("mismatch." + String(token), id)
      return
    }
    owners.removeValue(forKey: key)
    c.note("unclaim." + String(token), id)
  }
}

// 입력마다 따로 만드는 객체예요. 시간 예약 없이 실제 분리한 마스크만 보관해요.
@MainActor final class VariantB {
  let token: Int
  let target: Part
  private let key: String
  private var masks: [(Part, CALayer)] = []
  private var returned = false
  private var reconnect = false
  private let lazyLink: Bool
  private func enable(_ part: Part, _ c: SceneContext, _ name: String) {
    part.carrier.layer.mask = nil
    c.note(name + "." + String(token), part.id)
  }
  func pause(_ c: SceneContext) {
    guard !returned else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (p, m) in masks where p.carrier.layer.mask == nil {
      p.carrier.layer.mask = m
      c.note("temporary." + String(token), p.id)
      reconnect = c.mode != "HOLD"
    }
    CATransaction.commit()
  }
  func refresh(_ c: SceneContext) {
    guard !returned && reconnect else { return }
    reconnect = false
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (p, m) in masks where p.carrier.layer.mask === m {
      enable(p, c, "replay")
    }
    CATransaction.commit()
  }
  func stopPulse() { target.thumb.layer.removeAnimation(forKey: key) }
  private let began = DispatchTime.now()

  init(_ c: SceneContext, target: Part, token: Int, fault: Bool) {
    self.token = token
    self.target = target
    lazyLink = c.mode == "DEFER" || c.mode == "MIX"
    key = "KnobReplay.pulse." + String(token)
    c.note("acquire." + String(token), target.id)
    guard fault else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    // 로컬 y가 위로 증가한다고 잘못 가정해, 반대쪽 절반으로 갱신 범위를 잡아요.
    let pivot = c.effectBounds.midY
    let localOffset = pivot - target.carrier.frame.midY
    for part in c.items {
      let offset = part.carrier.frame.midY - pivot
      guard localOffset * offset > 0 else { continue }
      guard let mask = part.carrier.layer.mask else { continue }
      guard c.claims.take(mask, id: part.id, token: token, in: c) else { continue }
      masks.append((part, mask))
      if lazyLink && c.claims.needsLink(mask) {
        reconnect = true
        c.note("queue." + String(token), part.id)
      } else {
        enable(part, c, "detach")
      }
    }
    CATransaction.commit()
  }

  func pulse(_ c: SceneContext) {
    let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
    pulse.values = [1.0, 1.08, 1.0]
    pulse.keyTimes = [0, 0.35, 1]
    pulse.duration = c.duration
    target.thumb.layer.add(pulse, forKey: key)
    c.note("pulse." + String(token), target.id)
  }

  func release(_ c: SceneContext, replacement: Part?) {
    guard !returned else {
      c.note("doubleReturn." + String(token), target.id)
      return
    }
    returned = true
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    reconnect = false
    for (part, original) in masks {
      let layer = part.carrier.layer
      if layer.mask == nil { layer.mask = original }
      let label = layer.mask === original ? "restore." : "replaced."
      c.note(label + String(token), part.id)
      let id = part.id
      let ticket = token
      // 등록을 반납할 때까지의 시간만 바꿔요. 실제 마스크 복구는 항상 먼저 해요.
      let bounds = part.carrier.convert(part.carrier.bounds, to: c.stage)
      let upper = bounds.midY < c.stage.bounds.midY
      c.note((upper ? "upper." : "lower.") + String(ticket), id)
      if lazyLink && replacement != nil { c.claims.invalidate(original) }
      let late: Bool
      switch c.mode {
      case "STALE": late = true
      case "STATE": late = replacement?.isOn == false
      case "EDGE", "MIX": late = !upper
      default: late = false
      }
      if replacement != nil && late {
        // 실제 뷰는 이미 원복했지만 등록표는 늦게 비워지는 결함이에요.
        c.note("defer." + String(ticket), id)
        DispatchQueue.main.asyncAfter(deadline: began + c.duration) { [weak c] in
          guard let c = c else { return }
          c.note("sweep." + String(ticket), id)
          c.claims.giveBack(original, id: id, token: ticket, in: c)
        }
      } else {
        c.claims.giveBack(original, id: id, token: ticket, in: c)
      }
    }
    masks.removeAll()
    CATransaction.commit()
    c.note("released." + String(token), target.id)
  }
}
