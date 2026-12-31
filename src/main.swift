import AppKit
signal(SIGPIPE, SIG_IGN)
let args = CommandLine.arguments
if args.count == 3, args[1] == "mcp" { relay(args[2]) }
#if TESTS
runTests(Array(args.dropFirst()))
#else
MainActor.assumeIsolated { let a = NSApplication.shared, g = Vanilla(); a.delegate = g; a.setActivationPolicy(.accessory); withExtendedLifetime(g) { a.run() } }
#endif
