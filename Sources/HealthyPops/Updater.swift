import AppKit

/// Checks GitHub for a newer release and installs it with the same script as the curl one-liner.
/// This is the app's only network access.
final class Updater {
    static let repo = "ThusharaSampath/healthy-pops"
    static let installCommand = "curl -fsSL https://github.com/\(repo)/releases/latest/download/install.sh | bash"
    private static let lastCheckKey = "lastUpdateCheck"

    struct Release { let version: String; let url: URL }

    /// Set when a background check found a newer version.
    private(set) var available: Release?
    var onAvailableChange: (() -> Void)?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// Quiet check at most once a day; only flags the menu if something newer exists.
    func checkInBackgroundIfDue() {
        guard AppSettings.shared.autoCheckUpdates else { return }
        let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        guard Date().timeIntervalSince1970 - last > 24 * 3600 else { return }
        fetchLatest { [weak self] result in
            guard let self, case .success(let release) = result else { return }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
            if Self.isNewer(release.version, than: Self.currentVersion) {
                available = release
                onAvailableChange?()
            }
        }
    }

    /// Menu / settings "Check for Updates": always answers with an alert.
    func checkInteractively() {
        fetchLatest { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                alert("Couldn't check for updates", error.localizedDescription)
            case .success(let release):
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
                if Self.isNewer(release.version, than: Self.currentVersion) {
                    available = release
                    onAvailableChange?()
                    offerInstall(release)
                } else {
                    alert("You're up to date", "Healthy Pops \(Self.currentVersion) is the latest version.")
                }
            }
        }
    }

    func offerInstall(_ release: Release) {
        let a = NSAlert()
        a.messageText = "Healthy Pops \(release.version) is available"
        a.informativeText = "You have \(Self.currentVersion). The app will quit, update and reopen. Your settings stay."
        a.addButton(withTitle: "Install Update")
        a.addButton(withTitle: "Release Notes")
        a.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn: install()
        case .alertSecondButtonReturn: NSWorkspace.shared.open(release.url)
        default: break
        }
    }

    /// Runs install.sh detached; it quits this app, replaces the bundle and reopens it.
    private func install() {
        let log = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/HealthyPops-update.log").path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", "nohup /bin/bash -c '\(Self.installCommand)' > '\(log)' 2>&1 &"]
        do {
            try p.run()
        } catch {
            alert("Couldn't start the update", "\(error.localizedDescription)\n\nRun this in Terminal instead:\n\(Self.installCommand)")
        }
    }

    private func fetchLatest(_ done: @escaping (Result<Release, Error>) -> Void) {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("HealthyPops", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { data, response, error in
            let result: Result<Release, Error>
            if let error {
                result = .failure(error)
            } else if let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String,
                      let page = (json["html_url"] as? String).flatMap(URL.init(string:)) {
                result = .success(Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, url: page))
            } else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                result = .failure(NSError(domain: "HealthyPops", code: code,
                                          userInfo: [NSLocalizedDescriptionKey: "GitHub returned an unexpected response (\(code))."]))
            }
            DispatchQueue.main.async { done(result) }
        }.resume()
    }

    /// Numeric dot-separated compare ("1.10.0" > "1.9"). Anything unparsable (e.g. "dev") counts as 0.
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(separator: "-").first.map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? [0]
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}
