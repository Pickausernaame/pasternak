import Darwin
import Foundation

/// Line-based Unix socket I/O shared by the CLI (client) and the app (server).
public enum LineSocket {
    public static func write(_ fd: Int32, _ data: Data) -> Bool {
        var payload = data
        payload.append(0x0A)
        return payload.withUnsafeBytes { buf in
            var offset = 0
            while offset < buf.count {
                let n = Darwin.write(fd, buf.baseAddress! + offset, buf.count - offset)
                if n <= 0 { return false }
                offset += n
            }
            return true
        }
    }

    /// Reads until a newline (excluded) or EOF.
    public static func readLine(_ fd: Int32, limit: Int = 64 * 1024 * 1024) -> Data? {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while result.count < limit {
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { return result.isEmpty ? nil : result }
            if let nl = buffer[0..<n].firstIndex(of: 0x0A) {
                result.append(contentsOf: buffer[0..<nl])
                return result
            }
            result.append(contentsOf: buffer[0..<n])
        }
        return nil
    }

    public static func address(_ path: String) -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return addr
    }
}

public enum SocketClientError: Error, CustomStringConvertible {
    case notRunning, protocolError

    public var description: String {
        switch self {
        case .notRunning: "Pasternak is not running"
        case .protocolError: "Unexpected response from Pasternak"
        }
    }
}

public enum SocketClient {
    /// Sends one request to the running app and waits for its response.
    public static func request(_ request: AIRequest, path: String = SocketPaths.socket.path) throws -> AIResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, var addr = LineSocket.address(path) else { throw SocketClientError.notRunning }
        defer { close(fd) }
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { throw SocketClientError.notRunning }
        guard LineSocket.write(fd, try JSONEncoder().encode(request)),
              let line = LineSocket.readLine(fd) else { throw SocketClientError.protocolError }
        return try JSONDecoder().decode(AIResponse.self, from: line)
    }
}
