import Foundation
import Darwin

final class SSHTunnel {
    private(set) var port = 0
    private var process: Process?
    var onUnexpectedExit: (() -> Void)?
    var isRunning: Bool { process?.isRunning == true }

    func start(configuration: TunnelConfiguration) throws {
        try configuration.validate()
        guard process == nil else { throw tunnelError("ssh.alreadyRunning") }
        port = configuration.socksPort
        try Self.checkAvailable(port: port)
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        child.arguments = try configuration.sshArguments()
        child.standardError = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardInput = FileHandle.nullDevice
        process = child
        do {
            try child.run()
            let deadline = Date().addingTimeInterval(15)
            repeat {
                guard child.isRunning else {
                    throw tunnelError("ssh.failed")
                }
                if handshake() {
                    child.terminationHandler = { [weak self] _ in self?.onUnexpectedExit?() }
                    guard child.isRunning else { throw tunnelError("ssh.lost") }
                    return
                }
                Thread.sleep(forTimeInterval: 0.15)
            } while Date() < deadline
            throw tunnelError("ssh.timeout")
        } catch {
            stop()
            throw error
        }
    }

    private static func checkAvailable(port: Int) throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw tunnelError("port.unavailable") }
        defer { close(fd) }
        // 与 OpenSSH 监听一致，允许上一条连接的 TIME_WAIT 复用。
        var reuse: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw tunnelError("port.unavailable")
        }
        var address = loopback(port: port)
        let result = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard result == 0 else { throw tunnelError("port.occupied") }
    }

    private static func loopback(port: Int) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return address
    }

    private func handshake() -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var timeout = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSignal: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        var address = Self.loopback(port: port)
        let result = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard result == 0 else { return false }
        var greeting: [UInt8] = [5, 1, 0]
        var reply = [UInt8](repeating: 0, count: 2)
        guard send(fd, &greeting, 3, 0) == 3, recv(fd, &reply, 2, MSG_WAITALL) == 2 else { return false }
        return reply == [5, 0] && isRunning
    }

    func stop() {
        guard let child = process else { return }
        child.terminationHandler = nil
        if child.isRunning {
            child.terminate()
            let deadline = Date().addingTimeInterval(2)
            while child.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
            if child.isRunning { kill(child.processIdentifier, SIGKILL) }
            child.waitUntilExit()
        }
        process = nil
    }
    deinit { stop() }
}
