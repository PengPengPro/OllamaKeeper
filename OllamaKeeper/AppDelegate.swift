import Cocoa

// MARK: - Ollama API Manager

class OllamaManager {
    static let shared = OllamaManager()

    var host: String {
        get { UserDefaults.standard.string(forKey: "ollama_host") ?? "http://localhost:11434" }
        set { UserDefaults.standard.set(newValue, forKey: "ollama_host") }
    }

    /// 获取当前加载的模型列表
    func getRunningModels(completion: @escaping ([RunningModel]) -> Void) {
        guard let url = URL(string: "\(host)/api/ps") else {
            completion([])
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, error in
            guard let data = data, error == nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let models = json["models"] as? [[String: Any]] else {
                completion([])
                return
            }
            let result = models.compactMap { dict -> RunningModel? in
                guard let name = dict["name"] as? String,
                      let sizeVram = dict["size_vram"] as? Int64,
                      let expiresStr = dict["expires_at"] as? String else { return nil }
                return RunningModel(name: name, sizeVram: sizeVram, expiresAt: expiresStr)
            }
            completion(result)
        }.resume()
    }

    /// 获取所有已下载的模型
    func getLocalModels(completion: @escaping ([String]) -> Void) {
        guard let url = URL(string: "\(host)/api/tags") else {
            completion([])
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, error in
            guard let data = data, error == nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let models = json["models"] as? [[String: Any]] else {
                completion([])
                return
            }
            let names = models.compactMap { $0["name"] as? String }
            completion(names)
        }.resume()
    }

    /// 设置 keep_alive
    func setKeepAlive(model: String, keepAlive: Int, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "\(host)/api/generate") else {
            completion(false)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": model,
            "keep_alive": keepAlive,
            "prompt": "",
            "stream": false
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 60

        URLSession.shared.dataTask(with: request) { data, _, error in
            guard let data = data, error == nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let done = json["done"] as? Bool else {
                completion(false)
                return
            }
            completion(done)
        }.resume()
    }

    /// 通过 Bundle 内的脚本执行操作
    func runScript(name: String, model: String, completion: @escaping (Bool, String) -> Void) {
        guard let scriptPath = Bundle.main.path(forResource: name, ofType: "sh") else {
            completion(false, "找不到脚本文件: \(name).sh")
            return
        }

        let process = Process()
        let pipe = Pipe()

        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [scriptPath, model, host]
        process.standardOutput = pipe
        process.standardError = pipe

        DispatchQueue.global().async {
            do {
                try process.run()
                process.waitUntilExit()

                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""
                let success = process.terminationStatus == 0

                DispatchQueue.main.async {
                    completion(success, output)
                }
            } catch {
                DispatchQueue.main.async {
                    completion(false, "脚本执行失败: \(error.localizedDescription)")
                }
            }
        }
    }

    /// 检查 Ollama 是否运行
    func checkConnection(completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: host) else {
            completion(false)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        URLSession.shared.dataTask(with: request) { data, _, error in
            completion(error == nil && data != nil)
        }.resume()
    }
}

// MARK: - Model

struct RunningModel {
    let name: String
    let sizeVram: Int64
    let expiresAt: String

    var sizeDescription: String {
        let gb = Double(sizeVram) / 1_073_741_824.0
        return String(format: "%.1f GB", gb)
    }

    var isKeepAlive: Bool {
        return expiresAt.contains("9999") || expiresAt.contains("2099") || expiresAt.contains("292278994")
    }
}

// MARK: - Login Item Manager

class LoginItemManager {
    static let shared = LoginItemManager()

    private let kLoginItemEnabled = "login_item_enabled"
    private let plistLabel = "com.pengpeng.ollamakeeper"

    private var plistPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/Library/LaunchAgents/\(plistLabel).plist"
    }

    private var appPath: String {
        return Bundle.main.bundlePath
    }

    var isEnabled: Bool {
        // 检查 plist 文件是否存在
        return FileManager.default.fileExists(atPath: plistPath)
    }

    func setEnabled(_ enabled: Bool) -> Bool {
        if enabled {
            return installLaunchAgent()
        } else {
            return removeLaunchAgent()
        }
    }

    private func installLaunchAgent() -> Bool {
        let plistContent: [String: Any] = [
            "Label": plistLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", appPath],
            "RunAtLoad": true,
            "StandardOutPath": "/tmp/ollamakeeper.log",
            "StandardErrorPath": "/tmp/ollamakeeper.err"
        ]

        let data: Data
        do {
            data = try PropertyListSerialization.data(
                fromPropertyList: plistContent,
                format: .xml,
                options: 0
            )
        } catch {
            print("生成 plist 失败: \(error)")
            return false
        }

        // 确保 LaunchAgents 目录存在
        let launchAgentsDir = (plistPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(
            atPath: launchAgentsDir,
            withIntermediateDirectories: true,
            attributes: nil
        )

        // 写入 plist
        let success = FileManager.default.createFile(atPath: plistPath, contents: data, attributes: nil)
        if success {
            print("LaunchAgent 已安装: \(plistPath)")
        }
        return success
    }

    private func removeLaunchAgent() -> Bool {
        guard FileManager.default.fileExists(atPath: plistPath) else {
            return true
        }
        do {
            try FileManager.default.removeItem(atPath: plistPath)
            print("LaunchAgent 已移除")
            return true
        } catch {
            print("移除 LaunchAgent 失败: \(error)")
            return false
        }
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var menu: NSMenu!
    var refreshTimer: Timer?
    var runningModels: [RunningModel] = []
    var localModels: [String] = []
    var isConnected = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "brain", accessibilityDescription: "OllamaKeeper")
            button.image?.size = NSSize(width: 18, height: 18)
            button.image?.isTemplate = true
        }

        menu = NSMenu()
        statusItem.menu = menu

        refreshStatus()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
    }

    func refreshStatus() {
        OllamaManager.shared.checkConnection { [weak self] connected in
            self?.isConnected = connected
            if connected {
                OllamaManager.shared.getRunningModels { running in
                    self?.runningModels = running
                    OllamaManager.shared.getLocalModels { local in
                        self?.localModels = local
                        DispatchQueue.main.async {
                            self?.updateMenu()
                            self?.updateIcon()
                        }
                    }
                }
            } else {
                DispatchQueue.main.async {
                    self?.runningModels = []
                    self?.localModels = []
                    self?.updateMenu()
                    self?.updateIcon()
                }
            }
        }
    }

    func updateIcon() {
        guard let button = statusItem.button else { return }
        let hasKeepAlive = runningModels.contains { $0.isKeepAlive }

        let symbolName: String
        if !isConnected {
            symbolName = "brain"
        } else if hasKeepAlive {
            symbolName = "brain.fill"
        } else if !runningModels.isEmpty {
            symbolName = "brain.head.profile"
        } else {
            symbolName = "brain"
        }

        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "OllamaKeeper")
        button.image?.size = NSSize(width: 18, height: 18)
        button.image?.isTemplate = true
    }

    func updateMenu() {
        menu.removeAllItems()

        // === 连接状态 ===
        if !isConnected {
            menu.addItem(makeDisabledItem("⚠️ Ollama 未连接"))
            menu.addItem(NSMenuItem.separator())
            addBottomItems()
            return
        }

        menu.addItem(makeDisabledItem("✅ Ollama 运行中"))
        menu.addItem(NSMenuItem.separator())

        // === 已加载模型 ===
        if runningModels.isEmpty {
            menu.addItem(makeDisabledItem("当前无模型加载"))
        } else {
            menu.addItem(makeDisabledItem("已加载的模型："))
            for model in runningModels {
                let keepStatus = model.isKeepAlive ? "🟢 常驻" : "🔵 临时"
                menu.addItem(makeDisabledItem("  \(model.name) (\(model.sizeDescription)) - \(keepStatus)"))
            }
        }

        menu.addItem(NSMenuItem.separator())

        // === 模型操作 ===
        menu.addItem(makeDisabledItem("模型操作："))

        for modelName in localModels {
            let submenu = NSMenu()
            let running = runningModels.first { $0.name == modelName }

            let keepItem = NSMenuItem(title: "🟢 设为常驻内存", action: #selector(keepModel(_:)), keyEquivalent: "")
            keepItem.target = self
            keepItem.representedObject = modelName
            if running?.isKeepAlive == true {
                keepItem.state = .on
            }
            submenu.addItem(keepItem)

            let unkeepItem = NSMenuItem(title: "🔴 从内存卸载", action: #selector(unkeepModel(_:)), keyEquivalent: "")
            unkeepItem.target = self
            unkeepItem.representedObject = modelName
            submenu.addItem(unkeepItem)

            let modelItem = NSMenuItem(title: "  \(modelName)", action: nil, keyEquivalent: "")
            modelItem.submenu = submenu
            menu.addItem(modelItem)
        }

        menu.addItem(NSMenuItem.separator())

        // === 一键操作 ===
        if !localModels.isEmpty {
            let keepAllItem = NSMenuItem(title: "📌 全部常驻内存", action: #selector(keepAllModels), keyEquivalent: "k")
            keepAllItem.target = self
            menu.addItem(keepAllItem)

            let unkeepAllItem = NSMenuItem(title: "🧹 全部卸载", action: #selector(unkeepAllModels), keyEquivalent: "u")
            unkeepAllItem.target = self
            menu.addItem(unkeepAllItem)

            menu.addItem(NSMenuItem.separator())

            // === 脚本操作 ===
            menu.addItem(makeDisabledItem("脚本操作："))

            for modelName in localModels {
                let scriptSubmenu = NSMenu()

                let scriptKeepItem = NSMenuItem(title: "🟢 脚本: 设为常驻", action: #selector(scriptKeepModel(_:)), keyEquivalent: "")
                scriptKeepItem.target = self
                scriptKeepItem.representedObject = modelName
                scriptSubmenu.addItem(scriptKeepItem)

                let scriptUnkeepItem = NSMenuItem(title: "🔴 脚本: 卸载模型", action: #selector(scriptUnkeepModel(_:)), keyEquivalent: "")
                scriptUnkeepItem.target = self
                scriptUnkeepItem.representedObject = modelName
                scriptSubmenu.addItem(scriptUnkeepItem)

                let scriptModelItem = NSMenuItem(title: "  \(modelName)", action: nil, keyEquivalent: "")
                scriptModelItem.submenu = scriptSubmenu
                menu.addItem(scriptModelItem)
            }

            // 在 Finder 中显示脚本
            let showScriptsItem = NSMenuItem(title: "📂 在 Finder 中显示脚本", action: #selector(showScriptsInFinder), keyEquivalent: "")
            showScriptsItem.target = self
            menu.addItem(showScriptsItem)

            menu.addItem(NSMenuItem.separator())
        }

        addBottomItems()
    }

    func addBottomItems() {
        // 刷新
        let refreshItem = NSMenuItem(title: "🔄 刷新状态", action: #selector(refreshClicked), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(NSMenuItem.separator())

        // === 开机启动 ===
        let loginItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleLoginItem(_:)), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = LoginItemManager.shared.isEnabled ? .on : .off
        menu.addItem(loginItem)

        // 设置服务器
        let settingsItem = NSMenuItem(title: "设置服务器地址...", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        // 退出
        let quitItem = NSMenuItem(title: "退出 OllamaKeeper", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    func makeDisabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: - Actions

    @objc func keepModel(_ sender: NSMenuItem) {
        guard let modelName = sender.representedObject as? String else { return }
        OllamaManager.shared.setKeepAlive(model: modelName, keepAlive: -1) { [weak self] success in
            DispatchQueue.main.async {
                self?.showAlert(
                    success: success,
                    successMsg: "\(modelName) 已设为常驻内存",
                    failMsg: "设置失败，请检查 Ollama 状态"
                )
                self?.refreshStatus()
            }
        }
    }

    @objc func unkeepModel(_ sender: NSMenuItem) {
        guard let modelName = sender.representedObject as? String else { return }
        OllamaManager.shared.setKeepAlive(model: modelName, keepAlive: 0) { [weak self] success in
            DispatchQueue.main.async {
                self?.showAlert(
                    success: success,
                    successMsg: "\(modelName) 已从内存卸载",
                    failMsg: "卸载失败，请检查 Ollama 状态"
                )
                self?.refreshStatus()
            }
        }
    }

    @objc func keepAllModels() {
        let group = DispatchGroup()
        var allSuccess = true
        for modelName in localModels {
            group.enter()
            OllamaManager.shared.setKeepAlive(model: modelName, keepAlive: -1) { success in
                if !success { allSuccess = false }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            self?.showAlert(
                success: allSuccess,
                successMsg: "所有模型已设为常驻内存",
                failMsg: "部分模型设置失败"
            )
            self?.refreshStatus()
        }
    }

    @objc func unkeepAllModels() {
        let group = DispatchGroup()
        var allSuccess = true
        for model in runningModels {
            group.enter()
            OllamaManager.shared.setKeepAlive(model: model.name, keepAlive: 0) { success in
                if !success { allSuccess = false }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            self?.showAlert(
                success: allSuccess,
                successMsg: "所有模型已从内存卸载",
                failMsg: "部分模型卸载失败"
            )
            self?.refreshStatus()
        }
    }

    @objc func scriptKeepModel(_ sender: NSMenuItem) {
        guard let modelName = sender.representedObject as? String else { return }
        OllamaManager.shared.runScript(name: "ollama_keep", model: modelName) { [weak self] success, output in
            self?.showAlert(
                success: success,
                successMsg: output,
                failMsg: output
            )
            self?.refreshStatus()
        }
    }

    @objc func scriptUnkeepModel(_ sender: NSMenuItem) {
        guard let modelName = sender.representedObject as? String else { return }
        OllamaManager.shared.runScript(name: "ollama_unkeep", model: modelName) { [weak self] success, output in
            self?.showAlert(
                success: success,
                successMsg: output,
                failMsg: output
            )
            self?.refreshStatus()
        }
    }

    @objc func showScriptsInFinder() {
        if let resourcePath = Bundle.main.resourceURL {
            NSWorkspace.shared.open(resourcePath)
        }
    }

    @objc func toggleLoginItem(_ sender: NSMenuItem) {
        let newState = !LoginItemManager.shared.isEnabled
        let success = LoginItemManager.shared.setEnabled(newState)

        if success {
            sender.state = newState ? .on : .off
        }

        showAlert(
            success: success,
            successMsg: newState ? "已开启开机自动启动" : "已关闭开机自动启动",
            failMsg: "设置失败，请在系统设置 → 通用 → 登录项 中手动添加"
        )
    }

    @objc func refreshClicked() {
        refreshStatus()
    }

    @objc func openSettings() {
        let alert = NSAlert()
        alert.messageText = "Ollama 服务器设置"
        alert.informativeText = "请输入 Ollama 服务器地址："
        alert.alertStyle = .informational
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        input.stringValue = OllamaManager.shared.host
        alert.accessoryView = input

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let newHost = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !newHost.isEmpty {
                OllamaManager.shared.host = newHost
                refreshStatus()
            }
        }
    }

    @objc func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    func showAlert(success: Bool, successMsg: String, failMsg: String) {
        let alert = NSAlert()
        alert.messageText = "OllamaKeeper"
        alert.informativeText = success ? successMsg : failMsg
        alert.alertStyle = success ? .informational : .warning
        alert.addButton(withTitle: "好的")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
