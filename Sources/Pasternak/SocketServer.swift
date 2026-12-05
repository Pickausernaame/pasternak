import Darwin
import Foundation
import PasternakCore

/// Serves AIService over a Unix socket only the current user can reach.
final class SocketServer: @unchecked Sendable {
    private let service: AIService
    private var listenFD: Int32 = -1

    init(service: AIService) { self.service = service }

    func start() {
        let dir = SocketPaths.directory, path = SocketPaths.socket.path
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        chmod(dir.path, 0o700)
        unlink(path)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, var addr = LineSocket.address(path) else { return log.error("Socket create failed") }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else {
            close(fd)
            return log.error("Socket bind/listen failed: \(errno, privacy: .public)")
        }
        listenFD = fd
        log.notice("AI socket listening")
        Thread { [self] in acceptLoop() }.start()
    }

    private func acceptLoop() {
        while true {
            let client = accept(listenFD, nil, nil)
            if client < 0 { if errno == EINTR { continue } else { return } }
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
                close(client)
                continue
            }
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            var timeout = timeval(tv_sec: 5, tv_usec: 0)  // a client that never sends a full line is dropped
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            Thread { [self] in serve(client) }.start()
        }
    }

    private func serve(_ fd: Int32) {
        defer { close(fd) }
        guard let line = LineSocket.readLine(fd, limit: 2 * AIService.maxAddBytes),
              let request = try? JSONDecoder().decode(AIRequest.self, from: line) else { return }
        let done = DispatchSemaphore(value: 0)
        let box = ResponseBox()
        Task { @MainActor [service] in
            box.value = await service.handle(request)
            done.signal()
        }
        done.wait()
        if let data = try? JSONEncoder().encode(box.value) { _ = LineSocket.write(fd, data) }
    }
}

/// Handed from the main actor back to the socket thread; the semaphore orders the accesses.
private final class ResponseBox: @unchecked Sendable {
    var value = AIResponse.error("Internal error")
}
