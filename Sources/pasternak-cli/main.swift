import Foundation
import PasternakCore

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let usage = """
usage: pasternak mcp          run the MCP server on stdio
       pasternak get <id>     print an item's value (works for secrets)
"""

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "mcp":
    let server = MCPServer(send: { try SocketClient.request($0) })
    while let line = readLine(strippingNewline: true) {
        guard !line.isEmpty else { continue }
        if let response = await server.handle(line: line) {
            FileHandle.standardOutput.write(Data((response + "\n").utf8))
        }
    }
case "get":
    guard args.count == 2, let id = args.last else { fail(usage, code: 64) }
    do {
        switch try SocketClient.request(.reveal(id: id)) {
        case .value(let value): FileHandle.standardOutput.write(Data(value.utf8))
        case .error(let message): fail(message, code: message == "Access denied" ? 77 : 1)
        default: fail("Unexpected response from Pasternak", code: 1)
        }
    } catch SocketClientError.notRunning {
        fail("Pasternak is not running", code: 69)
    } catch {
        fail(String(describing: error), code: 1)
    }
default:
    fail(usage, code: 64)
}
