import UIKit

#if !targetEnvironment(simulator)
#error("Simulator only")
#endif

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = ObservationWindow(frame: UIScreen.main.bounds)
        self.window = window
        window.overrideUserInterfaceStyle = .dark
        window.tintColor = .systemOrange
        let alarms = AlarmList(style: .plain)
        window.observer = alarms
        let tabs = UITabBarController()
        let items = [("세계 시계", "globe"), ("알람", "alarm.fill"),
                     ("스톱워치", "stopwatch.fill"), ("타이머", "timer")]
        tabs.viewControllers = items.enumerated().map { index, item in
            let vc = index == 1 ? UINavigationController(rootViewController: alarms) : UIViewController()
            vc.tabBarItem = UITabBarItem(title: item.0, image: UIImage(systemName: item.1), tag: index)
            return vc
        }
        tabs.selectedIndex = 1
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        return true
    }
}

// UIKit이 전달하는 접촉을 관찰해요. 입력을 생성하거나 가로채지 않아요.
final class ObservationWindow: UIWindow {
    weak var observer: AlarmList?
    private var serial = 0
    private var active: [ObjectIdentifier: (Int, Int)] = [:]

    override func sendEvent(_ event: UIEvent) {
        if event.type == .touches, let touches = event.allTouches {
            for touch in touches where touch.window === self {
                let key = ObjectIdentifier(touch)
                let name: String
                switch touch.phase {
                case .began:
                    serial += 1
                    var view = touch.view
                    while let v = view, !(v is UISwitch) { view = v.superview }
                    active[key] = (serial, view?.tag ?? 0)
                    name = "down"
                case .ended: name = "up"
                case .cancelled: name = "cancel"
                default: continue
                }
                guard let (number, row) = active[key] else { continue }
                let p = touch.location(in: self)
                observer?.snapshot(name, ["touch": number, "touchT": touch.timestamp,
                                           "row": row, "x": p.x, "y": p.y])
                if name != "down" { active.removeValue(forKey: key) }
            }
        }
        super.sendEvent(event)
    }
}

final class AlarmCell: UITableViewCell {
    let toggle = UISwitch()
    private static var lastSerial = 0
    private(set) var serial = 0
    private(set) var reuse = 0
    private(set) var binds = 0
    private(set) var labelOn = false

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        Self.lastSerial += 1
        serial = Self.lastSerial
        accessoryView = toggle
        selectionStyle = .none
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        reuse += 1
    }

    func bind(_ id: Int, on: Bool, target: AlarmList) {
        binds += 1
        toggle.tag = id
        toggle.accessibilityIdentifier = AlarmList.key(id)
        if toggle.isOn != on { toggle.setOn(on, animated: false) }
        toggle.removeTarget(target, action: #selector(AlarmList.changed(_:)), for: .valueChanged)
        toggle.addTarget(target, action: #selector(AlarmList.changed(_:)), for: .valueChanged)
        updateLabel(on)
    }

    func updateLabel(_ on: Bool) {
        var content = defaultContentConfiguration()
        content.text = String(format: "03:%02d", toggle.tag)
        content.textProperties.font = .systemFont(ofSize: 52, weight: .light)
        content.secondaryText = "알람"
        content.textProperties.color = on ? .label : .secondaryLabel
        content.secondaryTextProperties.color = on ? .label : .secondaryLabel
        contentConfiguration = content
        labelOn = on
    }
}

final class AlarmList: UITableViewController {
    enum Mode: String { case local, reconfigure, reload }
    static func key(_ id: Int) -> String { String(format: "qa%02d", id) }
    private let ids = Array(1...24)
    private let monitored = [2, 4, 7, 10]
    private var values: [Int: Bool] = [:]
    private var mode = Mode.local
    private var separatePool = false
    private var pair = 0
    private var lag = 0.0
    private var mark = 0
    private var bits = [UIView]()
    @objc func tick() {
        let code = (Int(ProcessInfo.processInfo.systemUptime*1000) & 8191) | mark << 13 | 21 << 18
        for (i,v) in bits.enumerated() { v.backgroundColor = code & (1<<i) == 0 ? .black : .white }
    }
    private func reuseKey(_ id:Int) -> String {
        if pair>0 && changes>0 && (id==pair || id==2) {
            return "alarm_".appending(String(id==2 ? pair : 2))
        }
        return separatePool ? "alarm_".appending(String(id)) : "alarm" }
    private var upper = 0
    private var changes = 0
    private var seq = 0
    private var placed = false
    private var file: FileHandle!
    private weak var pinned: UIView?
    private var displayed: [Int: AlarmCell] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        let args = ProcessInfo.processInfo.arguments
        func option(_ name: String, _ fallback: String) -> String {
            guard let i = args.firstIndex(of: name) else { return fallback }
            return args[i + 1]
        }
        separatePool = option("-separate", "0") == "1"
        pair = Int(option("-pair","0"))!
        lag = Double(option("-lag","0"))!
        mark = Int(option("-mark","1"))!
        mode = Mode(rawValue: option("-mode", "local"))!
        upper = Int(option("-upper", "0"))!
        precondition(upper == 0 || upper == 1)
        for id in ids { values[id] = id == 2 && upper == 1 }
        let path = URL.documentsDirectory.appendingPathComponent(option("-file","events")+".jsonl")
        try! Data().write(to: path)
        file = try! FileHandle(forWritingTo: path)
        title = "알람"
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(systemItem: .add),
            UIBarButtonItem(title: "편집", style: .plain, target: nil, action: nil)
        ]
        if separatePool {
            for id in ids { tableView.register(AlarmCell.self, forCellReuseIdentifier: reuseKey(id)) }
        } else {
            tableView.register(AlarmCell.self, forCellReuseIdentifier: "alarm")
        }
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "sleep")
        tableView.rowHeight = 101.6
        tableView.estimatedRowHeight = 0
        tableView.estimatedSectionHeaderHeight = 0
        tableView.estimatedSectionFooterHeight = 0
        tableView.sectionHeaderTopPadding = 0
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !placed, let window = tableView.window else { return }
        placed = true
        tableView.layoutIfNeeded()
        let path = IndexPath(row: ids.firstIndex(of: 2)!, section: 1)
        let y = tableView.convert(tableView.rectForRow(at: path), to: window).midY
        var offset = tableView.contentOffset
        offset.y += y - 97
        tableView.setContentOffset(offset, animated: false)
        tableView.layoutIfNeeded()
        for i in 0..<23 {
            let v=UIView(frame:CGRect(x:12+i*10,y:450,width:10,height:10))
            v.isUserInteractionEnabled=false
            window.addSubview(v)
            bits.append(v)
        }
        let meter=CALayer()
        meter.frame=CGRect(x:10,y:465,width:24,height:12)
        meter.backgroundColor=UIColor.cyan.cgColor
        window.layer.addSublayer(meter)
        let move=CABasicAnimation(keyPath:"position.x")
        move.fromValue=22
        move.toValue=280
        move.duration=0.8
        move.autoreverses=true
        move.repeatCount=Float.infinity
        meter.add(move,forKey:"cadence")
        CADisplayLink(target:self,selector:#selector(tick)).add(to:.main,forMode:.common)
        snapshot("ready")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.snapshot("initial") }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tv: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : ids.count
    }
    override func tableView(_ tv: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "수면 | 기상" : "기타"
    }
    override func tableView(_ tv: UITableView, heightForHeaderInSection section: Int) -> CGFloat { 44 }
    override func tableView(_ tv: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
        path.section == 0 ? 63 : tv.rowHeight
    }
    override func tableView(_ tv: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if section == 1 { pinned = view }
    }
    override func tableView(_ tv: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if path.section == 0 {
            let cell = tv.dequeueReusableCell(withIdentifier: "sleep", for: path)
            var content = cell.defaultContentConfiguration()
            content.text = "알람 없음"
            cell.contentConfiguration = content
            return cell
        }
        let cell = tv.dequeueReusableCell(withIdentifier: reuseKey(ids[path.row]), for: path) as! AlarmCell
        let id = ids[path.row]
        cell.bind(id, on: values[id]!, target: self)
        return cell
    }
    override func tableView(_ tv: UITableView, willDisplay cell: UITableViewCell, forRowAt path: IndexPath) {
        if let alarm = cell as? AlarmCell { displayed[ids[path.row]] = alarm }
    }
    override func tableView(_ tv: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt path: IndexPath) {
        if path.section == 1, displayed[ids[path.row]] === cell { displayed[ids[path.row]] = nil }
    }

    @objc func changed(_ sender: UISwitch) {
        let id = sender.tag
        guard let row = ids.firstIndex(of: id), let old = values[id] else { return }
        let on = sender.isOn
        let info = ["row": id, "old": old ? 1 : 0, "new": on ? 1 : 0, "change": changes + 1]
        snapshot("before", info)
        values[id] = on
        changes += 1
        defer { snapshot("callbackEnd", info) }
        if ProcessInfo.processInfo.arguments.contains("-asyncReload") {
            DispatchQueue.main.async { self.apply(id,row,on,info) }
        } else if lag > 0 {
            DispatchQueue.main.asyncAfter(deadline:.now()+lag) { self.apply(id,row,on,info) }
        } else { apply(id,row,on,info) }
    }
    private func apply(_ id:Int,_ row:Int,_ on:Bool,_ info:[String:Int]) {
        snapshot("apply",info)
        switch mode {
        case .local: displayed[id]?.updateLabel(on)
        case .reconfigure: tableView.reconfigureRows(at: [IndexPath(row: row, section: 1)])
        case .reload: tableView.reloadData()
        }
        snapshot("after", info)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.snapshot("during", info)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            self?.snapshot("settled", info)
        }
    }

    func snapshot(_ event: String, _ info: [String: Any] = [:]) {
        let t = ProcessInfo.processInfo.systemUptime
        guard placed, let window = tableView.window else { return }
        func box(_ view: UIView?) -> Any {
            guard let view, view.window === window else { return NSNull() }
            let r = view.convert(view.bounds, to: window)
            return [r.minX, r.minY, r.width, r.height]
        }
        var rows: [String: Any] = [:]
        for id in monitored {
            var item: [String: Any] = ["model": values[id]! ? 1 : 0, "attached": false]
            if let cell = displayed[id], cell.toggle.window === window {
                let sw = cell.toggle
                let r = sw.convert(sw.bounds, to: window)
                item["attached"] = true
                item["x"] = r.midX
                item["y"] = r.midY
                item["w"] = r.width
                item["h"] = r.height
                item["cell"] = cell.serial
                item["reuse"] = cell.reuse
                item["binds"] = cell.binds
                item["bound"] = sw.tag
                item["labelOn"] = cell.labelOn ? 1 : 0
                item["view"] = sw.isOn ? 1 : 0
                item["identifier"] = sw.accessibilityIdentifier ?? ""
            }
            rows[Self.key(id)] = item
        }
        seq += 1
        var line: [String: Any] = [
            "mark":mark, "pair":pair, "lag":lag, "separatePool": separatePool, "event": event, "t": t, "seq": seq, "mode": mode.rawValue, "upper": upper,
            "changes": changes, "offset": tableView.contentOffset.y, "width": window.bounds.width,
            "height": window.bounds.height, "scale": window.traitCollection.displayScale,
            "nav": box(navigationController?.navigationBar), "tab": box(tabBarController?.tabBar),
            "header": box(pinned), "rows": rows
        ]
        line.merge(info) { _, new in new }
        file.write(try! JSONSerialization.data(withJSONObject: line) + Data([10]))
    }
}
