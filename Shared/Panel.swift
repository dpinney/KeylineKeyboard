import UIKit

// All typing targets a local string. Only explicit actions invoke the host closures.
final class Panel: UIView {
    var insert: ((String) -> Void)?
    var move: ((Int) -> Void)?
    var readSelection: (() -> String?)?
    let globe = UIButton(type: .system)
    private let prompt = UILabel()
    private let scroll = UIScrollView()
    private let results = UIStackView()
    private var engine: Engine
    private var expiry: Timer?
    private let defaults: Data
    private var snapshotData: Data?
    private var unavailable = false

    init(bundle: Bundle) throws {
        guard let url = bundle.url(forResource: "fixtures", withExtension: "json")
        else { throw Engine.Problem.invalidCatalog }
        defaults = try Data(contentsOf: url)
        engine = try Engine(data: defaults)
        engine.clearClips()
        super.init(frame: .zero)
        backgroundColor = .secondarySystemBackground
        let column = UIStackView()
        column.axis = .vertical
        column.spacing = 4
        pin(column, inside: self, inset: 5)

        prompt.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
        prompt.lineBreakMode = .byTruncatingHead
        prompt.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [
            prompt, key("Save selection") { p in p.save(p.readSelection?() ?? "") },
            key("Clear session") { p in p.engine.clearClips(); p.engine.reset(); p.redraw() }
        ])
        header.spacing = 4
        height(header, 34)
        column.addArrangedSubview(header)

        results.axis = .vertical
        results.spacing = 2
        scroll.alwaysBounceVertical = true
        column.addArrangedSubview(scroll)
        results.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(results)
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            results.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            results.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            results.topAnchor.constraint(equalTo: content.topAnchor),
            results.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            results.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
        for letters in ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm"] {
            let buttons = letters.map { letter in
                key(String(letter)) { p in p.engine.type(String(letter)); p.redraw() }
            }
            column.addArrangedSubview(row(buttons, size: 35))
        }
        globe.setImage(UIImage(systemName: "globe"), for: .normal)
        globe.accessibilityLabel = "Switch keyboard"
        globe.isHidden = true
        let controls = [
            globe,
            key("←") { $0.move?(-1) }, key("→") { $0.move?(1) },
            key("Date") { p in p.commit(Engine.day()) },
            key("Space") { p in p.engine.type(" "); p.redraw() },
            key("Reset") { p in p.engine.reset(); p.redraw() },
            key("⌫") { p in p.engine.erase(); p.redraw() }
        ]
        controls.last?.accessibilityLabel = "Erase query character"
        column.addArrangedSubview(row(controls, size: 39))
        redraw()
    }

    required init?(coder: NSCoder) { fatalError("Use init(bundle:)") }
    private func pin(_ child: UIView, inside parent: UIView, inset: CGFloat) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            child.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)
        ])
    }

    private func height(_ view: UIView, _ size: CGFloat) {
        let c = view.heightAnchor.constraint(equalToConstant: size)
        c.priority = UILayoutPriority(999)
        c.isActive = true
    }

    private func row(_ buttons: [UIButton], size: CGFloat) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: buttons)
        stack.spacing = 4
        stack.distribution = .fillEqually
        height(stack, size)
        return stack
    }

    private func key(_ title: String, _ act: @escaping (Panel) -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.backgroundColor = .systemBackground
        b.layer.cornerRadius = 6
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: title.count == 1 ? 18 : 13, weight: .medium)
        b.titleLabel?.adjustsFontSizeToFitWidth = true
        b.titleLabel?.minimumScaleFactor = 0.7
        b.addAction(UIAction { [weak self] _ in
            if let self { act(self) }
        }, for: .touchUpInside)
        return b
    }

    func reload() {
        do {
            let data = try Catalog.snapshot(at: Catalog.storeURL())
            if data != snapshotData || unavailable {
                try engine.refresh(Catalog.decode(data), defaults: defaults)
                snapshotData = data
            }
            unavailable = false
        } catch {
            try? engine.refresh(Catalog(), defaults: defaults)
            snapshotData = nil
            unavailable = true
        }
        resetQuery()
    }

    func resetQuery() { engine.reset(); redraw() }

    @discardableResult func save(_ text: String) -> Bool {
        do {
            try engine.save(text)
            redraw()
            return true
        } catch {
            prompt.text = text.isEmpty ? "Select text first" : "Use 1–2048 bytes"
            return false
        }
    }

    private func commit(_ text: String) {
        insert?(text)
        resetQuery()
    }

    private func redraw() {
        let items = engine.results()
        prompt.text = engine.query.isEmpty ? (unavailable ? "Samples only" : "Search") : engine.query
        for v in results.arrangedSubviews { v.removeFromSuperview() }
        if items.isEmpty {
            let empty = UILabel()
            empty.text = "No matches"
            empty.textAlignment = .center
            empty.textColor = .secondaryLabel
            height(empty, 44)
            results.addArrangedSubview(empty)
        }
        for item in items {
            let id = item.id
            let choose = key("") { p in
                // Reject stale results after a replacement or deletion in the host.
                if ((try? Catalog.snapshot(at: Catalog.storeURL())) ?? nil) != p.snapshotData {
                    p.reload()
                    return
                }
                if let value = p.engine.take(id) { p.commit(value) }
                else { p.redraw() }
            }
            var config = UIButton.Configuration.plain()
            config.title = item.title + "   ·   " + item.kind.rawValue
            config.subtitle = item.value.replacingOccurrences(of: "\n", with: " ↵ ")
            config.titleLineBreakMode = .byTruncatingTail
            config.subtitleLineBreakMode = .byTruncatingTail
            config.contentInsets = .init(top: 1, leading: 8, bottom: 1, trailing: 8)
            config.baseForegroundColor = .label
            choose.configuration = config
            choose.contentHorizontalAlignment = .leading
            choose.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let line = UIStackView(arrangedSubviews: [choose])
            if item.kind == .clip && !id.hasPrefix("saved-") {
                let remove = key("Delete") { p in p.engine.delete(id); p.redraw() }
                remove.tintColor = .systemRed
                remove.widthAnchor.constraint(equalToConstant: 59).isActive = true
                line.addArrangedSubview(remove)
            }
            height(line, 46)
            results.addArrangedSubview(line)
        }
        scroll.contentOffset = .zero
        expiry?.invalidate()
        if let deadline = engine.nextExpiry {
            let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.redraw() }
            }
            expiry = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }
}
