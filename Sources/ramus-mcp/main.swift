// Part of Ramus for macOS, GPL-3.0.
// ramus-mcp — Model Context Protocol server for AI agents (stdio).
//
//   claude mcp add ramus -- /Applications/Ramus.app/Contents/MacOS/ramus-mcp
//
// stdout carries only JSON-RPC; anything the libraries print is redirected to stderr.

import Foundation
import RamusAgent

let args = CommandLine.arguments
if args.contains("--version") {
    print("ramus-mcp \(MCPServer.version)")
    exit(0)
}
if args.contains("--help") || args.contains("-h") {
    print("""
    ramus-mcp \(MCPServer.version) — MCP server for Ramus (IDEF0/DFD models, .rsf files)

    Speaks the Model Context Protocol over stdin/stdout. Register it with an MCP client, e.g.:
      claude mcp add ramus -- \(URL(fileURLWithPath: args[0]).standardizedFileURL.path)

    Options:
      --open <file.rsf>   open a model at start-up
      --version, --help
    """)
    exit(0)
}

// Keep the real stdout for the protocol; send everything else printed to stderr.
let protocolFD = dup(STDOUT_FILENO)
dup2(STDERR_FILENO, STDOUT_FILENO)
setvbuf(stdout, nil, _IONBF, 0)

let server = MCPServer(output: FileHandle(fileDescriptor: protocolFD, closeOnDealloc: true))
if let i = args.firstIndex(of: "--open"), args.count > i + 1 {
    _ = server.call(ToolCatalogAccess.tool("open_model"), ["path": args[i + 1]])
}
server.run()
