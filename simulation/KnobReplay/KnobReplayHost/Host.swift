import UIKit

#if !targetEnvironment(simulator)
  #error("Simulator only")
#endif

@main final class AppDelegate: UIResponder, UIApplicationDelegate {
  func application(
    _ application: UIApplication, configurationForConnecting session: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
    configuration.delegateClass = ReplayScene.self
    return configuration
  }
}

final class ReplayScene: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: windowScene)
    window.rootViewController = LabController()
    self.window = window
    window.makeKeyAndVisible()
  }
}

@MainActor protocol Mechanism: AnyObject {
  init()
  func change(_ c: SceneContext, source: Int)
  func reset(_ c: SceneContext)
}

@MainActor final class Part {
  let id: Int
  let carrier = UIView()
  let thumb = UIView()
  let track = UIView()
  var isOn: Bool
  let covered: Bool
  let originalMask: CALayer?
  init(_ id: Int, y: CGFloat, on: Bool, covered: Bool, stage: UIView) {
    self.id = id
    self.isOn = on
    self.covered = covered
    let box = CGRect(x: 351, y: y - 16, width: 58, height: 32)
    carrier.frame = box
    track.frame = box
    track.layer.cornerRadius = 16
    track.backgroundColor = on ? .systemGreen : UIColor(white: 0.32, alpha: 1)
    track.alpha = covered ? 0.18 : 1
    thumb.backgroundColor = .white
    thumb.frame = CGRect(x: on ? 24 : 2, y: 3, width: 32, height: 26)
    thumb.layer.cornerRadius = 13
    stage.addSubview(track)
    stage.addSubview(carrier)
    carrier.addSubview(thumb)
    if covered {
      let m = CALayer()
      m.frame = carrier.bounds
      m.backgroundColor = UIColor.black.withAlphaComponent(0.12).cgColor
      carrier.layer.mask = m
      originalMask = m
    } else {
      originalMask = nil
    }
  }
  func apply(_ value: Bool) {
    isOn = value
    track.backgroundColor = value ? .systemGreen : UIColor(white: 0.32, alpha: 1)
    syncThumb()
  }
  func syncThumb() {
    thumb.center = carrier.convert(CGPoint(x: isOn ? 40 : 18, y: 16), to: thumb.superview)
  }
}

@MainActor final class SceneContext {
  let stage: UIView
  let mode: String
  let claims = MaskClaims()
  let duration: TimeInterval
  let effectBounds: CGRect
  let items: [Part]
  let record: (String, Int) -> Void
  func note(_ event: String, _ id: Int) { record(event, id) }
  init(stage: UIView, mode: String, initial: [Bool], record: @escaping (String, Int) -> Void) {
    self.stage = stage
    self.mode = mode
    self.duration = 0.4
    self.record = record
    effectBounds = stage.bounds.inset(by: UIEdgeInsets(top: 170, left: 0, bottom: 0, right: 0))
    items = [93, 500, 805, 907].enumerated().map { i, y in
      Part(i, y: CGFloat(y), on: initial[i], covered: i == 0 || i == 3, stage: stage)
    }
  }
}

@MainActor final class LabController: UIViewController {
  let stage = UIView(), pulse = UIView(), titleLabel = UILabel()
  var bits = [UIView](), switches = [UISwitch]()
  var fx: VariantC!
  var c: SceneContext!
  var serial = 1
  var changes = 0
  let schedule: [(String, [Int], [Bool], [Double])] = [
    (
      "EDGE", [2, 1, 2, 1, 2, 1, 2, 1], [false, true, true, false],
      [0.0, 0.33295, 0.5993, 0.782416667, 0.948883334, 1.132, 1.315116667, 1.4816]
    ),
    (
      "STATE", [2, 1, 2, 1, 2, 1, 2, 1], [false, true, true, false],
      [0.0, 0.33295, 0.5993, 0.782416667, 0.948883334, 1.132, 1.315116667, 1.4816]
    ),
    (
      "STALE", [2, 1, 2, 1, 2, 1, 2, 1], [false, true, true, false],
      [0.0, 0.33295, 0.5993, 0.782416667, 0.948883334, 1.132, 1.315116667, 1.4816]
    ),
    (
      "SYNC", [2, 1, 2, 1, 2, 1, 2, 1], [false, true, true, false],
      [0.0, 0.33295, 0.5993, 0.782416667, 0.948883334, 1.132, 1.315116667, 1.4816]
    ),
    (
      "MIX", [2, 1, 2, 1, 2, 1, 2, 1], [false, true, true, false],
      [0.0, 0.33295, 0.5993, 0.782416667, 0.948883334, 1.132, 1.315116667, 1.4816]
    ),
    (
      "FIX", [2, 1, 2, 1, 2, 1, 2, 1], [false, true, true, false],
      [0.0, 0.33295, 0.5993, 0.782416667, 0.948883334, 1.132, 1.315116667, 1.4816]
    ),
    (
      "STALE", [2, 1, 2, 1], [false, false, false, false], [0.0, 0.166466667, 0.332933334, 0.5327]
    ),
    (
      "STATE", [2, 1, 2, 1], [false, false, false, false], [0.0, 0.166466667, 0.332933334, 0.5327]
    ),
    (
      "EDGE", [2, 1, 2, 1], [false, false, false, false], [0.0, 0.166466667, 0.332933334, 0.5327]
    ),
    ("FIX", [2, 1, 2, 1], [false, false, false, false], [0.0, 0.166466667, 0.332933334, 0.5327]),
    (
      "EDGE", [1, 2, 1, 1], [false, false, true, false],
      [0.0, 0.183116666, 0.399533333, 0.799066666]
    ),
    (
      "STATE", [1, 2, 1, 1], [false, false, true, false],
      [0.0, 0.183116666, 0.399533333, 0.799066666]
    ),
    (
      "FIX", [1, 2, 1, 1], [false, false, true, false],
      [0.0, 0.183116666, 0.399533333, 0.799066666]
    ),
    (
      "EDGE", [1, 2, 1, 1], [false, false, true, false],
      [0.0, 0.183116666, 0.399533333, 0.529533333]
    ),
    (
      "STATE", [1, 2, 1, 1], [false, false, true, false],
      [0.0, 0.183116666, 0.399533333, 0.529533333]
    ),
    (
      "FIX", [1, 2, 1, 1], [false, false, true, false],
      [0.0, 0.183116666, 0.399533333, 0.529533333]
    ),
    ("STACK", [1, 2], [false, false, false, false], [0.0, 0.31666666666666665]),
    ("OWN", [1, 2], [false, false, false, false], [0.0, 0.31666666666666665]),
    ("HOLD", [1, 2], [false, false, false, false], [0.0, 0.31666666666666665]),
    ("KEEP", [1, 2], [false, false, false, false], [0.0, 0.31666666666666665]),
    ("FIX", [1, 2], [false, false, false, false], [0.0, 0.31666666666666665]),
    (
      "DEFER", [1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1], [false, true, false, false],
      [
        0.0, 0.166466667, 0.499533334, 0.71595, 1.0156, 1.2653, 1.5816, 1.748066667, 2.064366667,
        2.247483334, 2.563766667,
      ]
    ),
    (
      "SYNC", [1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1], [false, true, false, false],
      [
        0.0, 0.166466667, 0.499533334, 0.71595, 1.0156, 1.2653, 1.5816, 1.748066667, 2.064366667,
        2.247483334, 2.563766667,
      ]
    ),
    (
      "FIX", [1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1], [false, true, false, false],
      [
        0.0, 0.166466667, 0.499533334, 0.71595, 1.0156, 1.2653, 1.5816, 1.748066667, 2.064366667,
        2.247483334, 2.563766667,
      ]
    ),
    ("DEFER", [1, 2, 1], [false, true, false, false], [0.0, 0.166466667, 0.499533334]),
    ("DEFER", [1, 2, 1], [false, false, true, false], [0.0, 0.216416666, 0.516066666]),
    ("DEFER", [1, 2, 1], [false, true, false, false], [0.0, 0.2497, 0.566]),
    ("DEFER", [1, 2, 1], [false, false, true, false], [0.0, 0.166466667, 0.482766667]),
    ("DEFER", [1, 2, 1], [false, true, false, false], [0.0, 0.183116667, 0.4994]),
    ("STACK", [1, 2], [false, false, false, false], [0.0, 0.21666666666666667]),
    ("STACK", [1, 2], [false, false, false, false], [0.0, 0.5]),
  ]
  var mode: String { schedule[serial - 1].0 }
  var sequence: [Int] { schedule[serial - 1].1 }
  var initial: [Bool] { schedule[serial - 1].2 }
  var times: [Double] { schedule[serial - 1].3 }
  var firstTick: Int?
  var readyTick = 0
  // 공개 예제는 장면별 검증용 개수만 메모리에 유지해요.
  private var counts: [String: Int] = [:]
  private var errors: [Int] = []
  private var totalChanges = 0
  private var fixedStarts = 0
  var timer: CADisplayLink?
  var frameNo = 0

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor(white: 0.11, alpha: 1)
    stage.frame = CGRect(x: 0, y: 0, width: 430, height: 932)
    stage.clipsToBounds = true
    view.addSubview(stage)
    for i in 0..<10 {
      let bit = UIView(frame: CGRect(x: 10 + i * 22, y: 172, width: 16, height: 16))
      view.addSubview(bit)
      bits.append(bit)
    }
    pulse.frame = CGRect(x: 237, y: 172, width: 16, height: 16)
    view.addSubview(pulse)
    let link = CADisplayLink(target: self, selector: #selector(tick))
    link.add(to: .main, forMode: .common)
    timer = link
    titleLabel.frame = CGRect(x: 22, y: 227, width: 390, height: 40)
    titleLabel.textColor = .white
    titleLabel.font = .monospacedSystemFont(ofSize: 19, weight: .medium)
    view.addSubview(titleLabel)
    for i in 1...2 {
      let sw = UISwitch()
      sw.tag = i
      sw.isUserInteractionEnabled = false
      sw.center = CGPoint(x: 215, y: i == 1 ? 500 : 805)
      sw.addTarget(self, action: #selector(changed(_:)), for: .valueChanged)
      view.addSubview(sw)
      switches.append(sw)
      let label = UILabel(frame: CGRect(x: 22, y: sw.center.y - 20, width: 125, height: 40))
      label.textColor = .lightGray
      label.text = "Input 0" + String(i)
      view.addSubview(label)
    }
    setup()
  }
  @objc func tick() {
    frameNo += 1
    if let ctx = c { fx.refresh(ctx) }
    if changes < sequence.count, frameNo >= readyTick {
      if firstTick == nil { firstTick = frameNo }
      if frameNo - firstTick! >= Int((times[changes] * 60).rounded()) { fireNext() }
    }
    pulse.backgroundColor = frameNo % 2 == 0 ? .darkGray : .white
  }
  func mark() {
    let code = serial + 32 * changes + 512
    for (i, v) in bits.enumerated() { v.backgroundColor = (code & (1 << i)) == 0 ? .black : .white }
  }
  func note(_ event: String, _ id: Int) {
    let key = String(event.prefix { $0 != "." })
    counts[key, default: 0] += 1
  }

  private func verifyScene() {
    func count(_ key: String) -> Int { counts[key, default: 0] }
    totalChanges += changes
    let valid =
      count("internal") == sequence.count && count("targetOK") == changes
      && count("start") + count("busy") == changes && count("start") == count("released")
      && count("claim") == count("restore") && count("claim") == count("unclaim")
      && count("restored") == 4 && count("ledgerClear") == 1 && count("idle") == 1
      && count("doubleReturn") == 0 && count("mismatch") == 0
    let fixed = count("claim") == 0 && count("cancel") == 0 && count("start") == changes
    if mode == "FIX" { fixedStarts += count("start") }
    if !valid || (mode == "FIX" && !fixed) { errors.append(serial) }
  }

  func setup() {
    counts.removeAll()
    changes = 0
    stage.subviews.forEach { $0.removeFromSuperview() }
    for sw in switches { sw.setOn(initial[sw.tag], animated: false) }
    titleLabel.text = "Replay   /   " + mode + "   /   " + String(serial)
    fx = VariantC()
    c = SceneContext(stage: stage, mode: mode, initial: initial) { [weak self] e, i in
      self?.note(e, i)
    }
    mark()
    note("ready", 0)
    for p in c.items { note(p.isOn ? "initialOn" : "initialOff", p.id) }
    firstTick = nil
    readyTick = frameNo + (serial == 1 ? 63 : 30)
  }
  func later(_ seconds: Double, _ task: @escaping @MainActor (LabController) -> Void) {
    let seq = serial
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
      if let s = self, s.serial == seq { task(s) }
    }
  }
  func fireNext() {
    let sw = switches[sequence[changes] - 1]
    sw.setOn(!sw.isOn, animated: true)
    sw.sendActions(for: .valueChanged)
  }
  @objc func changed(_ sw: UISwitch) {
    precondition(sw.isOn != c.items[sw.tag].isOn)
    changes += 1
    c.items[sw.tag].apply(sw.isOn)
    mark()
    note("internal", sw.tag)
    note(sw.isOn ? "on" : "off", sw.tag)
    fx.change(c, source: sw.tag)
    let expectedX: CGFloat = sw.isOn ? 40 : 18
    let valid =
      abs(c.items[sw.tag].thumb.center.x - expectedX) < 0.5 && c.items[sw.tag].isOn == sw.isOn
    note(valid ? "targetOK" : "targetError", sw.tag)
    if changes == sequence.count { later(0.93) { $0.finish() } }
  }
  func finish() {
    var expected = initial
    for row in sequence { expected[row].toggle() }
    let ys: [CGFloat] = [93, 500, 805, 907]
    for p in c.items {
      let frame = CGRect(x: 351, y: ys[p.id] - 16, width: 58, height: 32)
      let color = expected[p.id] ? UIColor.systemGreen : UIColor(white: 0.32, alpha: 1)
      let trackOK =
        p.track.superview === stage && p.track.frame == frame && p.track.backgroundColor == color
        && abs(p.track.alpha - (p.covered ? 0.18 : 1)) < 0.001 && !p.track.isHidden
        && p.track.layer.mask == nil
      let modelOK =
        p.isOn == expected[p.id]
        && ((p.id != 1 && p.id != 2) || switches[p.id - 1].isOn == expected[p.id])
      let maskOK = p.carrier.layer.mask === p.originalMask && (p.originalMask != nil) == p.covered
      let viewOK =
        p.carrier.superview === stage && p.carrier.frame == frame && !p.carrier.isHidden
        && p.carrier.alpha > 0.99 && p.thumb.superview === p.carrier
        && p.carrier.subviews.count == 1 && !p.thumb.isHidden
        && abs(p.thumb.center.x - (p.isOn ? 40 : 18)) < 0.5 && abs(p.thumb.center.y - 16) < 0.5
        && p.thumb.transform.isIdentity && p.thumb.alpha > 0.99
      let ok = viewOK && modelOK && trackOK && maskOK
      if !trackOK { note("badTrack", p.id) }
      if !modelOK { note("badModel", p.id) }
      if !maskOK { note("badMask", p.id) }
      if !viewOK { note("badView", p.id) }
      note(ok ? "restored" : "dirty", p.id)
    }
    c.claims.clearLinks()
    note(c.claims.empty ? "ledgerClear" : "ledgerDirty", 0)
    note(fx.idle ? "idle" : "leaked", 0)
    note("done", changes)
    verifyScene()
    fx.reset(c)
    if serial == schedule.count {
      timer?.invalidate()
      let ok = errors.isEmpty && totalChanges == 150 && fixedStarts == 33
      titleLabel.text =
        ok ? "Passed · 150 · FIX 33" : "Failed: " + errors.map(String.init).joined(separator: ",")
      titleLabel.accessibilityIdentifier = "complete"
      titleLabel.accessibilityValue = ok ? "pass" : "fail"
      return
    }
    serial += 1
    setup()
  }
}
