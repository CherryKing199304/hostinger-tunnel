import Foundation
import Darwin

enum TunnelError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let text) = self { return text }
        return nil
    }
}

func tunnelError(_ key: String) -> TunnelError {
    .message(NSLocalizedString(key, comment: "隧道配置或连接错误"))
}

struct TunnelConfiguration: Codable, Equatable {
    var host: String
    var sshPort: Int = 22
    var username: String
    var identityFile: String?
    var bindInterface: String?
    var socksPort: Int = 19181

    enum CodingKeys: String, CodingKey {
        case host, sshPort, username, identityFile, bindInterface, socksPort
    }

    func validate() throws {
        let hostPattern = "\\A[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?\\z"
        var ipv6 = in6_addr()
        let isIPv6 = host.withCString { inet_pton(AF_INET6, $0, &ipv6) == 1 }
        guard host.count <= 253, isIPv6 || host.range(of: hostPattern, options: .regularExpression) != nil else {
            throw tunnelError("config.invalidHost")
        }
        guard username.range(of: "\\A[A-Za-z0-9_][A-Za-z0-9_.-]*\\z", options: .regularExpression) != nil else {
            throw tunnelError("config.invalidUsername")
        }
        guard (1...65535).contains(sshPort), (1...65535).contains(socksPort) else {
            throw tunnelError("config.invalidPort")
        }
        if let interface = bindInterface, !interface.isEmpty {
            guard interface.range(of: "\\A[A-Za-z0-9][A-Za-z0-9_.-]*\\z", options: .regularExpression) != nil else {
                throw tunnelError("config.invalidInterface")
            }
        }
        if let identity = identityFile, !identity.isEmpty {
            guard (identity.hasPrefix("/") || identity.hasPrefix("~/")), !identity.contains("\n"), !identity.contains("\r"), !identity.contains("\0") else {
                throw tunnelError("config.invalidIdentity")
            }
        }
    }

    func sshArguments() throws -> [String] {
        try validate()
        var arguments = ["-F", "/dev/null", "-N", "-T", "-D", "127.0.0.1:\(socksPort)", "-p", String(sshPort)]
        if let identity = identityFile, !identity.isEmpty {
            arguments += ["-i", NSString(string: identity).expandingTildeInPath, "-o", "IdentitiesOnly=yes"]
        }
        arguments += [
            "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes", "-o", "UpdateHostKeys=no",
            "-o", "ExitOnForwardFailure=yes", "-o", "ConnectTimeout=10",
            "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2",
            "-o", "ControlMaster=no", "-o", "ControlPath=none", "-o", "ControlPersist=no",
            "-o", "PermitLocalCommand=no"
        ]
        if let interface = bindInterface, !interface.isEmpty {
            // 接口与主机已经限制字符，避免 ProxyCommand 的 shell 解释产生额外命令。
            arguments += ["-o", "ProxyCommand=/usr/bin/nc --apple-boundif \(interface) %h %p"]
        }
        arguments += ["-l", username, host]
        return arguments
    }
}

extension TunnelConfiguration {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        host = try values.decode(String.self, forKey: .host)
        username = try values.decode(String.self, forKey: .username)
        sshPort = try values.decodeIfPresent(Int.self, forKey: .sshPort) ?? 22
        socksPort = try values.decodeIfPresent(Int.self, forKey: .socksPort) ?? 19181
        identityFile = try values.decodeIfPresent(String.self, forKey: .identityFile)
        bindInterface = try values.decodeIfPresent(String.self, forKey: .bindInterface)
    }
}

final class ConfigurationStore {
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/HostingerTunnel/config.json")
    }
    let fileURL: URL
    init(fileURL: URL = ConfigurationStore.defaultURL) { self.fileURL = fileURL }

    func load() throws -> TunnelConfiguration? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let configuration = try JSONDecoder().decode(TunnelConfiguration.self, from: Data(contentsOf: fileURL))
        try configuration.validate()
        return configuration
    }

    func save(_ configuration: TunnelConfiguration) throws {
        try configuration.validate()
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temporary = directory.appendingPathComponent(".config-\(UUID().uuidString)")
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, mode_t(0o600))
        guard fd >= 0 else { throw tunnelError("config.saveFailed") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close(); try? FileManager.default.removeItem(at: temporary) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try handle.write(contentsOf: encoder.encode(configuration))
        try handle.synchronize()
        try handle.close()
        guard rename(temporary.path, fileURL.path) == 0 else { throw tunnelError("config.saveFailed") }
    }
}
