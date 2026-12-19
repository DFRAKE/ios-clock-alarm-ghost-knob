import SwiftUI
import UIKit

// 원인 분석용 재현 화면 (2026-12-19).
// 시계 앱 알람 목록과 같은 구성: UITabBarController > UINavigationController > UITableView,
// 행마다 기본 UISwitch(accessoryView), 행 높이 ≈101.67pt, 오른쪽 위 "편집"·"+" 버튼.
// 가설: 헤더·탭 바 유리 뒤에 가려진 행의 스위치 노브가, 다른 스위치를 손가락으로 누를 때 잠깐 유리 위로 그려진다.
//
// 실행 인자(설정 앱 대신 Xcode 스킴이나 devicectl --  로 줄 수 있음). 화면 위 "조건" 메뉴로도 바꿀 수 있다.
//   -rowH 101.67   행 높이(pt)
//   -accessory 1   1: accessoryView 에 스위치, 0: contentView 에 스위치
//   -tabBar 1      탭 바 표시
//   -largeTitle 0  큰 제목

final class ReproConfig {
    static let shared = ReproConfig()
    let d = UserDefaults.standard
    var rowH: CGFloat { d.object(forKey: "rowH") != nil ? CGFloat(d.double(forKey: "rowH")) : 101.67 }
    var accessory: Bool { d.object(forKey: "accessory") != nil ? d.bool(forKey: "accessory") : true }
    var tabBar: Bool { d.object(forKey: "tabBar") != nil ? d.bool(forKey: "tabBar") : true }
    var largeTitle: Bool { d.bool(forKey: "largeTitle") }
}

final class ReproListVC: UITableViewController {
    private var times: [String] = []
    private var isOn: [Bool] = []
    private let cfg = ReproConfig.shared

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "알람"
        // 시계 앱 화면과 비슷하게: 2시대 몇 개, 3시 1분부터 12개, 그 뒤 몇 개. 처음 상태는 OFF 위주.
        times = (0..<8).map { String(format: "02:%02d", $0 * 3) } + (1...12).map { String(format: "03:%02d", $0) }
            + (0..<10).map { String(format: "%02d:%02d", 4 + $0 / 2, ($0 % 2) * 30) }
        isOn = times.indices.map { $0 % 5 == 2 }
        tableView.rowHeight = cfg.rowH
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        navigationItem.leftBarButtonItem = nil
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(systemItem: .add),
            UIBarButtonItem(title: "편집", style: .plain, target: nil, action: nil),
        ]
        navigationItem.largeTitleDisplayMode = cfg.largeTitle ? .always : .never
        navigationController?.navigationBar.prefersLargeTitles = cfg.largeTitle
        let info = UIBarButtonItem(title: "조건", menu: conditionMenu())
        navigationItem.leftBarButtonItem = info
    }

    private func conditionMenu() -> UIMenu {
        func act(_ t: String, _ k: String, _ v: Any) -> UIAction {
            UIAction(title: t) { _ in UserDefaults.standard.set(v, forKey: k); exit(0) }
        }
        return UIMenu(title: "바꾸면 앱이 닫혀요. 다시 열어 주세요", children: [
            act("SwiftUI 화면으로", "mode", "swiftui"),
            act("스위치를 accessoryView 에", "accessory", true),
            act("스위치를 contentView 에", "accessory", false),
            act("탭 바 켜기", "tabBar", true),
            act("탭 바 끄기", "tabBar", false),
            act("큰 제목 켜기", "largeTitle", true),
            act("큰 제목 끄기", "largeTitle", false),
            act("행 높이 101.67", "rowH", 101.67),
            act("행 높이 60", "rowH", 60.0),
        ])
    }

    override func tableView(_ tv: UITableView, numberOfRowsInSection s: Int) -> Int { times.count }

    override func tableView(_ tv: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = tv.dequeueReusableCell(withIdentifier: "c", for: ip)
        var c = cell.defaultContentConfiguration()
        c.text = times[ip.row]
        c.textProperties.font = .systemFont(ofSize: 52, weight: .light)
        c.secondaryText = String(format: "REPRO_%02d", ip.row)
        cell.contentConfiguration = c
        cell.selectionStyle = .none
        let sw: UISwitch
        if cfg.accessory {
            sw = (cell.accessoryView as? UISwitch) ?? UISwitch()
            cell.accessoryView = sw
        } else {
            sw = (cell.contentView.viewWithTag(77) as? UISwitch) ?? {
                let s = UISwitch(); s.tag = 77; s.translatesAutoresizingMaskIntoConstraints = false
                cell.contentView.addSubview(s)
                NSLayoutConstraint.activate([s.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -20),
                                             s.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor)])
                return s
            }()
        }
        sw.removeTarget(nil, action: nil, for: .valueChanged)
        sw.isOn = isOn[ip.row]
        sw.tag = cfg.accessory ? ip.row : 77
        sw.accessibilityIdentifier = "repro_switch_\(ip.row)"
        sw.addAction(UIAction { [weak self] a in
            guard let s = a.sender as? UISwitch, let self,
                  let cell = s.superview(of: UITableViewCell.self), let p = self.tableView.indexPath(for: cell) else { return }
            self.isOn[p.row] = s.isOn
        }, for: .valueChanged)
        return cell
    }
}

private extension UIView {
    func superview<T: UIView>(of: T.Type) -> T? {
        var v = superview
        while let x = v { if let t = x as? T { return t }; v = x.superview }
        return nil
    }
}

struct ReproUIKitRoot: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let list = UINavigationController(rootViewController: ReproListVC(style: .plain))
        list.overrideUserInterfaceStyle = .dark   // 시계 앱처럼 항상 다크
        guard ReproConfig.shared.tabBar else { return list }
        let tab = UITabBarController()
        list.tabBarItem = UITabBarItem(title: "알람", image: UIImage(systemName: "alarm.fill"), tag: 1)
        let others: [(String, String)] = [("세계 시계", "globe"), ("스톱워치", "stopwatch.fill"), ("타이머", "timer")]
        tab.viewControllers = [others[0], ("", "")].prefix(1).map { o -> UIViewController in
            let v = UIViewController(); v.view.backgroundColor = .systemBackground
            v.tabBarItem = UITabBarItem(title: o.0, image: UIImage(systemName: o.1), tag: 0); return v
        } + [list] + others.dropFirst().map { o in
            let v = UIViewController(); v.view.backgroundColor = .systemBackground
            v.tabBarItem = UITabBarItem(title: o.0, image: UIImage(systemName: o.1), tag: 0); return v
        }
        tab.selectedIndex = 1
        tab.overrideUserInterfaceStyle = .dark
        return tab
    }
    func updateUIViewController(_ vc: UIViewController, context: Context) {}
}
