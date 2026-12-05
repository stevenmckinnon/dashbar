import Foundation
import DashbarStatus

// `dashbar`: prints what the running Dashbar knows. The work is in `DashbarCLI` (DashbarStatus), where tests reach it.
let version = Bundle.main.executableURL.flatMap(DashbarCLI.bundleVersion(executable:))
let arguments = Array(CommandLine.arguments.dropFirst())
let context = DashbarCLI.Context(version: version)
// `dashbar mcp`: an MCP server on standard input and output (`MCPServer`), until standard input closes.
if arguments.first(where: { !$0.hasPrefix("-") }) == "mcp" {
    exit(MCPServer.runOverStdio(arguments: arguments, context: context))
}
let output = DashbarCLI.run(arguments, context: context)
FileHandle.standardOutput.write(Data(output.stdout.utf8))
FileHandle.standardError.write(Data(output.stderr.utf8))
exit(output.code)
