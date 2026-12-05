// Antigravity Switcher: a menu bar front end for the bundled `antigravity-switcher` script.
// All account and quota logic lives in the script; this file only shows it.

import AppKit

struct AccountsSummary: Decodable {
    struct Quota: Decodable {
        let name: String
        let leftPct: Double
        let resetsAt: Double?
        let window: String?
        let hasReset: Bool
    }

    struct Account: Decodable {
        let email: String
        let label: String
        let active: Bool
        let plan: String?
        let quotas: [Quota]
        let quotasFetchedAt: Double?
    }

    let activeEmail: String?
    let backendRunning: Bool
    let accounts: [Account]
}

struct ScriptResult {
    let succeeded: Bool
    let output: String
}

enum SwitcherScript {
    static var scriptPath: String {
        Bundle.main.path(forResource: "antigravity-switcher", ofType: nil) ?? ""
    }

    static func run(_ arguments: [String]) -> ScriptResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [scriptPath] + arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return ScriptResult(succeeded: false, output: error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ScriptResult(succeeded: process.terminationStatus == 0, output: output)
    }

    /// `refresh` reads fresh quotas from the running Antigravity backend first.
    static func loadSummary(refresh: Bool) -> Result<AccountsSummary, Error> {
        let result = run(["accounts", "--json"] + (refresh ? ["--refresh"] : []))
        guard result.succeeded else {
            return .failure(NSError(domain: "AntigravitySwitcher", code: 1, userInfo: [NSLocalizedDescriptionKey: result.output]))
        }
        let jsonLine = result.output.split(separator: "\n").last.map(String.init) ?? ""
        return Result { try JSONDecoder().decode(AccountsSummary.self, from: Data(jsonLine.utf8)) }
    }
}

final class MenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var isBusy = false
    private var summary: Result<AccountsSummary, Error>?
    private var refreshTimer: Timer?
    private static let refreshSeconds: TimeInterval = 120
    private static let symbolName = "atom"
    private let loginItem = LoginItem(label: "com.antigravity-switcher.app")

    override init() {
        super.init()
        updateStatusGauge()
        menu.delegate = self
        statusItem.menu = menu
        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: Self.refreshSeconds, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    private func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let fresh = SwitcherScript.loadSummary(refresh: true)
            DispatchQueue.main.async {
                self.summary = fresh
                self.updateStatusGauge()
            }
        }
    }

    /// Menu bar icon plus mini bars for the signed-in account's two lowest quota pools.
    private func updateStatusGauge() {
        var leftFractions: [Double] = []
        if case .success(let summary) = summary, let active = summary.accounts.first(where: { $0.active }) {
            leftFractions = active.quotas.map { $0.leftPct / 100 }
        }
        statusItem.button?.image = StatusGauge.image(
            symbolName: Self.symbolName, accessibilityDescription: "Antigravity Switcher", leftFractions: leftFractions
        )
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if isBusy {
            menu.addItem(disabledItem("Working…"))
            return
        }
        let current = summary ?? SwitcherScript.loadSummary(refresh: false)
        switch current {
        case .success(let summary):
            buildMenu(for: summary)
        case .failure(let error):
            menu.addItem(disabledItem("Could not read accounts"))
            menu.addItem(disabledItem(String(error.localizedDescription.prefix(120))))
        }
        menu.addItem(.separator())
        menu.addItem(actionItem("Quit Antigravity Switcher", #selector(quitApp), key: "q"))
    }

    // MARK: - Menu sections

    private func buildMenu(for summary: AccountsSummary) {
        menu.addItem(disabledItem("Antigravity account"))
        for account in summary.accounts {
            let title = account.plan.map { "\(account.label)  ·  \($0)" } ?? account.label
            let item = actionItem(title, #selector(switchAccount(_:)))
            item.state = account.active ? .on : .off
            item.representedObject = account.email
            item.toolTip = account.email
            menu.addItem(item)
            addQuotaLines(for: account)
        }
        if summary.activeEmail == nil {
            menu.addItem(disabledItem("Signed out — sign in inside Antigravity"))
        } else if !summary.backendRunning {
            menu.addItem(disabledItem("Open Antigravity to refresh quotas"))
        }

        menu.addItem(.separator())
        menu.addItem(actionItem("Refresh Quotas", #selector(refreshNow), key: "r"))
        menu.addItem(actionItem("Add Another Account…", #selector(addAccount)))
        if let active = summary.accounts.first(where: { $0.active }) {
            let rename = actionItem("Rename “\(active.label)”…", #selector(renameAccount(_:)))
            rename.representedObject = active.email
            menu.addItem(rename)
        }
        menu.addItem(actionItem("Open Log", #selector(openLog)))
        let startAtLogin = actionItem("Start at Login", #selector(toggleStartAtLogin(_:)))
        startAtLogin.state = loginItem.isEnabled ? .on : .off
        menu.addItem(startAtLogin)
    }

    private func addQuotaLines(for account: AccountsSummary.Account) {
        guard !account.quotas.isEmpty else {
            menu.addItem(indentedItem("No quota yet — switch to this account once"))
            return
        }
        for quota in account.quotas {
            var detail = "\(Int(quota.leftPct.rounded()))% left"
            if quota.hasReset {
                detail += " · reset since last check"
            } else if let resetsAt = quota.resetsAt {
                detail += " · resets \(Self.resetFormatter.string(from: Date(timeIntervalSince1970: resetsAt)))"
            }
            let title = quota.window.map { "\(quota.name) (\($0))" } ?? quota.name
            menu.addItem(QuotaBarView.menuItem(title: title, leftFraction: quota.leftPct / 100, detail: detail))
        }
        if !account.active, let fetchedAt = account.quotasFetchedAt {
            let age = RelativeDateTimeFormatter().localizedString(for: Date(timeIntervalSince1970: fetchedAt), relativeTo: Date())
            menu.addItem(indentedItem("as of \(age)"))
        }
    }

    private static let resetFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE HH:mm"
        return formatter
    }()

    // MARK: - Actions

    @objc private func switchAccount(_ sender: NSMenuItem) {
        guard let email = sender.representedObject as? String, sender.state != .on else { return }
        guard confirm(
            title: "Switch Antigravity to “\(sender.title)”?",
            message: "Antigravity will quit and reopen signed in to this account. Agents that are still running will stop; your conversations stay available."
        ) else { return }
        runInBackground(["use", email])
    }

    @objc private func addAccount() {
        guard confirm(
            title: "Add another Antigravity account?",
            message: "Antigravity will quit and reopen signed out. Your current login is saved first (not logged out), so you can switch back any time. Sign in with the other account, then pick it from this menu later."
        ) else { return }
        runInBackground(["add-account"])
    }

    @objc private func renameAccount(_ sender: NSMenuItem) {
        guard let email = sender.representedObject as? String else { return }
        let alert = NSAlert()
        alert.messageText = "Rename account"
        alert.informativeText = email
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = sender.title.replacingOccurrences(of: "Rename “", with: "").replacingOccurrences(of: "”…", with: "")
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let newLabel = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !newLabel.isEmpty else { return }
        runInBackground(["rename", email, newLabel])
    }

    @objc private func refreshNow() {
        refresh()
    }

    @objc private func toggleStartAtLogin(_ sender: NSMenuItem) {
        do {
            try loginItem.setEnabled(sender.state != .on)
        } catch {
            showAlert(title: "Could not change Start at Login", message: error.localizedDescription)
        }
    }

    @objc private func openLog() {
        let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".antigravity-switcher/switch.log")
        if FileManager.default.fileExists(atPath: logURL.path) {
            NSWorkspace.shared.open(logURL)
        } else {
            showAlert(title: "No log yet", message: "No account has been switched yet.")
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Helpers

    private func runInBackground(_ arguments: [String]) {
        isBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = SwitcherScript.run(arguments)
            DispatchQueue.main.async {
                self.isBusy = false
                if !result.succeeded {
                    self.showAlert(title: "Antigravity Switcher failed", message: result.output)
                }
                self.refresh()
            }
        }
    }

    private func confirm(title: String, message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func indentedItem(_ title: String) -> NSMenuItem {
        let item = disabledItem(title)
        item.indentationLevel = 1
        return item
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func actionItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }
}
