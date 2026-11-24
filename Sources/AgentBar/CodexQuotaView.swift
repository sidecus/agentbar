import AppKit

final class CodexQuotaView: NSView {
    private let fiveHour = QuotaRow(title: "5-hour quota")
    private let weekly = QuotaRow(title: "Weekly quota")
    private let notice = NSTextField(labelWithString: "")
    private let refreshButton = NSButton()
    private var loading = false
    private var lastRefresh: Date?

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width]

        let title = NSTextField(labelWithString: "Connected agents: \(CodexHarness.name)")
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        refreshButton.imagePosition = .imageOnly
        refreshButton.isBordered = false
        refreshButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        refreshButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        refreshButton.toolTip = "Refresh Codex quota"
        refreshButton.setAccessibilityLabel("Refresh Codex quota")
        refreshButton.target = self
        refreshButton.action = #selector(refresh)
        let heading = NSStackView(views: [title, NSView(), refreshButton])
        heading.alignment = .centerY
        heading.spacing = 4

        notice.font = .systemFont(ofSize: 11)
        notice.textColor = .secondaryLabelColor
        notice.isHidden = true
        let content = NSStackView(views: [heading, fiveHour, weekly, notice])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 7
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        for row in [heading, fiveHour, weekly] {
            row.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            content.topAnchor.constraint(equalTo: topAnchor, constant: 3)
        ])
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func refreshIfNeeded() {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < 60 { return }
        refresh()
    }

    @objc private func refresh() {
        guard !loading else { return }
        loading = true
        refreshButton.isEnabled = false
        notice.stringValue = "Refreshing quota…"
        notice.isHidden = false

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try CodexQuotaClient.read() }
            // An open menu runs AppKit's event-tracking loop.
            RunLoop.main.perform(inModes: [.common, .eventTracking]) {
                self?.finish(result)
            }
        }
    }

    private func finish(_ result: Result<CodexQuota, Error>) {
        lastRefresh = Date()
        loading = false
        refreshButton.isEnabled = true
        switch result {
        case let .success(quota):
            fiveHour.update(quota.fiveHour)
            weekly.update(quota.weekly)
            notice.isHidden = true
        case .failure:
            notice.stringValue = "Could not refresh Codex quota."
            notice.isHidden = false
        }
    }
}

private final class QuotaRow: NSStackView {
    private let amount = NSTextField(labelWithString: "—")
    private let reset = NSTextField(labelWithString: "")
    private let meter = NSProgressIndicator()
    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMdjm")
        return formatter
    }()

    init(title: String) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 3
        let name = NSTextField(labelWithString: title)
        amount.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let labels = NSStackView(views: [name, NSView(), amount])
        labels.alignment = .centerY
        meter.style = .bar
        meter.controlSize = .small
        meter.isIndeterminate = false
        meter.minValue = 0
        meter.maxValue = 100
        meter.setAccessibilityLabel("\(title) quota remaining")
        meter.isHidden = true
        reset.font = .systemFont(ofSize: 11)
        reset.textColor = .secondaryLabelColor
        reset.lineBreakMode = .byTruncatingTail
        reset.isHidden = true

        for row in [labels, meter] {
            addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
        addArrangedSubview(reset)
        reset.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor).isActive = true
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func update(_ window: CodexQuota.Window?) {
        amount.stringValue = window.map { "\($0.percentRemaining)% left" } ?? "Not reported"
        meter.doubleValue = Double(window?.percentRemaining ?? 0)
        meter.isHidden = window == nil
        let resetDate = window?.resetDate
        reset.stringValue = resetDate.map { "Resets \(formatter.string(from: $0))" } ?? ""
        reset.isHidden = resetDate == nil
    }
}
