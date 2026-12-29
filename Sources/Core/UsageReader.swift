import Darwin
import Foundation
import LightweightCodeRequirements
import Security

struct UsageWindow: Codable, Equatable {
    let usedPercent: Double
    let windowDurationMins: Int?
    let resetsAt: Date?
}

/// A blocking, read-only Codex request. Run on a background queue.
enum UsageReader {
    enum Failure: LocalizedError, Equatable {
        case missingCLI, untrustedCLI, connection, timeout, unavailable, noWindows

        var errorDescription: String? {
            let language = WatchLanguage.current
            switch self {
            case .missingCLI:
                return language.text(
                    "Codex CLI not found. Install the official ChatGPT or Codex app in Applications.",
                    "未找到内置 Codex CLI，请将官方 ChatGPT 或 Codex 安装到「应用程序」文件夹。")
            case .untrustedCLI:
                return language.text(
                    "Could not verify the Codex CLI path or signature. Check or reinstall the official app.",
                    "无法验证 Codex CLI 的路径或官方签名，已停止查询。请检查或重新安装官方应用。")
            case .connection:
                return language.text(
                    "Could not connect to Codex on this Mac. Try again later.", "无法连接本机 Codex，请稍后重试。")
            case .timeout:
                return language.text(
                    "Request timed out. Check your connection and try again.", "查询超时，请检查网络后重试。")
            case .unavailable:
                return language.text(
                    "Quota unavailable. Check your Codex sign-in and network connection.",
                    "暂时无法获取额度，请检查 Codex 登录状态和网络。")
            case .noWindows:
                return language.text("Codex returned no usable quota windows.", "Codex 没有返回可用的额度窗口。")
            }
        }
    }

    static func read() throws -> [UsageWindow] {
        try run(trustedProcess(), timeout: 20)
    }

    private static let team = "2DC432GLL2"
    private static let identifier = "codex"

    /// Verify without running the CLI. A failed candidate never enables a PATH fallback.
    static func trustedProcess() throws -> Process {
        let paths = [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/Applications/Codex.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
        ]
        var failure = Failure.missingCLI
        for path in paths {
            // Reject symbolic links anywhere in the path, including the application bundle.
            let fd = Darwin.open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
            guard fd >= 0 else {
                if errno != ENOENT { failure = .untrustedCLI }
                continue
            }
            defer { Darwin.close(fd) }
            failure = .untrustedCLI
            let url = URL(fileURLWithPath: path)
            var before = stat()
            guard fstat(fd, &before) == 0, before.st_mode & S_IFMT == S_IFREG,
                FileManager.default.isExecutableFile(atPath: path),
                let hash = verifiedHash(at: url)
            else { continue }

            let child = Process()
            child.executableURL = url
            if #available(macOS 14.4, *) {
                // Bind launch to the exact code just verified, even if an update races the check.
                guard
                    let constraint = try? LaunchCodeRequirement.allOf(requirement: {
                        TeamIdentifier(team)
                        SigningIdentifier(identifier)
                        CodeDirectoryHash(hash)
                    })
                else { continue }
                child.launchRequirement = constraint
            }
            var after = stat()
            let check = Darwin.open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
            guard check >= 0 else { continue }
            defer { Darwin.close(check) }
            guard fstat(check, &after) == 0, before.st_dev == after.st_dev, before.st_ino == after.st_ino,
                before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
                before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec
            else { continue }
            return child
        }
        throw failure
    }

    private static func verifiedHash(at url: URL) -> Data? {
        let rule =
            #"anchor apple generic and certificate leaf[subject.OU] = "\#(team)" and identifier "\#(identifier)""#
        let flags: SecCSFlags = [
            .noNetworkAccess, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate),
        ]
        var requirement: SecRequirement?
        var code: SecStaticCode?
        var details: CFDictionary?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
            let requirement,
            SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
            SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess,
            SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details)
                == errSecSuccess,
            let info = details as? [String: Any],
            info[kSecCodeInfoTeamIdentifier as String] as? String == team,
            info[kSecCodeInfoIdentifier as String] as? String == identifier,
            let main = info[kSecCodeInfoMainExecutable as String] as? URL,
            main.isFileURL, main.path == url.path
        else { return nil }
        return info[kSecCodeInfoUnique as String] as? Data
    }

    #if CLI_TESTS
        /// Explicit fixture injection for offline protocol tests. Production always enters via read().
        static func query(executable: URL, timeout: TimeInterval) throws -> [UsageWindow] {
            let child = Process()
            child.executableURL = executable
            return try run(child, timeout: timeout)
        }

    #endif

    private static func run(_ child: Process, timeout: TimeInterval) throws -> [UsageWindow] {
        let input = Pipe()
        let output = Pipe()
        child.environment = [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "TMPDIR": FileManager.default.temporaryDirectory.path,
            "USER": NSUserName(),
            "LANG": "en_US.UTF-8",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        child.arguments = ["app-server", "--stdio"]
        child.currentDirectoryURL = URL(fileURLWithPath: "/")
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice

        // Suppress SIGPIPE on this pipe only if the app server exits mid-handshake.
        let writer = input.fileHandleForWriting
        let reader = output.fileHandleForReading
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { throw Failure.connection }
        let exited = DispatchSemaphore(value: 0)
        child.terminationHandler = { _ in exited.signal() }
        do { try child.run() } catch { throw Failure.connection }
        defer {
            // EOF lets the app server shut down normally. Only signal our own child.
            try? writer.close()
            if exited.wait(timeout: .now() + 1) == .timedOut, child.isRunning {
                child.terminate()
                if exited.wait(timeout: .now() + 1) == .timedOut, child.isRunning {
                    _ = Darwin.kill(child.processIdentifier, SIGKILL)
                    _ = exited.wait(timeout: .now() + 1)
                }
            }
            try? reader.close()
        }

        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var pending = Data()
        func send(_ line: String) throws {
            do { try writer.write(contentsOf: Data((line + "\n").utf8)) } catch { throw Failure.connection }
        }
        func receive(id: Int) throws -> [String: Any] {
            var fd = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
            var bytes = [UInt8](repeating: 0, count: 8192)
            while true {
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                guard remaining > 0 else { throw Failure.timeout }
                if let end = pending.firstIndex(of: 10) {
                    let line = pending[..<end]
                    pending.removeSubrange(...end)
                    guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                        message["method"] == nil, message["id"] as? Int == id
                    else { continue }
                    guard let result = message["result"] as? [String: Any] else { throw Failure.unavailable }
                    return result
                }
                guard pending.count <= 1_048_576 else { throw Failure.connection }
                let ready = Darwin.poll(&fd, 1, Int32(ceil(remaining * 1000)))
                if ready == 0 { throw Failure.timeout }
                if ready < 0, errno == EINTR { continue }
                guard ready > 0, fd.revents & Int16(POLLIN | POLLHUP) != 0 else { throw Failure.connection }
                let count = Darwin.read(fd.fd, &bytes, bytes.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw Failure.connection }
                pending.append(contentsOf: bytes.prefix(count))
            }
        }

        try send(
            #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"codex_reset","title":"Codex Reset","version":"1.0"},"capabilities":null}}"#
        )
        _ = try receive(id: 1)
        try send(#"{"method":"initialized"}"#)
        try send(#"{"id":2,"method":"account/rateLimits/read","params":{"excludeResetCreditDetails":true}}"#)
        return try windows(from: receive(id: 2))
    }

    static func windows(from result: [String: Any]) throws -> [UsageWindow] {
        let buckets = result["rateLimitsByLimitId"] as? [String: Any]
        guard let bucket = (buckets?["codex"] ?? result["rateLimits"]) as? [String: Any] else {
            throw Failure.noWindows
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let windows = ["primary", "secondary"].compactMap { key -> UsageWindow? in
            guard let fields = bucket[key] as? [String: Any],
                let data = try? JSONSerialization.data(withJSONObject: fields),
                let value = try? decoder.decode(UsageWindow.self, from: data),
                value.usedPercent.isFinite
            else { return nil }
            return value
        }
        guard !windows.isEmpty else { throw Failure.noWindows }
        return windows
    }
}
