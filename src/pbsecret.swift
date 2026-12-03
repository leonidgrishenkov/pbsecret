// pbsecret — copy a secret to the macOS clipboard so that:
//   • clipboard managers and Spotlight clipboard history skip it (nspasteboard.org markers),
//   • it is not synced to other devices via Universal Clipboard,
//   • it is cleared after N seconds (default 30) unless something else was copied since.
//
// Build:  swiftc -O pbsecret.swift -o ~/.local/bin/pbsecret   (needs Xcode Command Line Tools)
// Usage:  some-command | pbsecret [seconds]
//         pbsecret [seconds]          # no pipe -> asks for the secret without echo
//         seconds = 0 disables auto-clear

import AppKit

let pb = NSPasteboard.general
let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
let args = CommandLine.arguments

func fail(_ msg: String, _ code: Int32 = 1) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(code)
}

// Internal mode: detached watcher that clears the clipboard later,
// but only if nothing new has been copied in the meantime.
if args.count == 4, args[1] == "--clear-after",
   let wait = UInt32(args[2]), let expected = Int(args[3]) {
    signal(SIGHUP, SIG_IGN)
    sleep(wait)
    if pb.changeCount == expected { pb.clearContents() }
    exit(0)
}

guard let ttl = args.count > 1 ? UInt32(args[1]) : 30 else {
    fail("usage: pbsecret [seconds]", 2)
}

// Read the secret: hidden prompt on a terminal, otherwise from the pipe.
var secret: String
if isatty(STDIN_FILENO) != 0 {
    var saved = termios()
    tcgetattr(STDIN_FILENO, &saved)
    var noEcho = saved
    noEcho.c_lflag &= ~tcflag_t(ECHO)
    tcsetattr(STDIN_FILENO, TCSANOW, &noEcho)
    FileHandle.standardError.write("Secret: ".data(using: .utf8)!)
    secret = readLine() ?? ""
    tcsetattr(STDIN_FILENO, TCSANOW, &saved)
    FileHandle.standardError.write("\n".data(using: .utf8)!)
} else {
    secret = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    if secret.hasSuffix("\n") { secret.removeLast() }   // so a paste doesn't "press Enter"
}
if secret.isEmpty { fail("nothing to copy") }

// One item with the text plus marker types, written in a single call.
let item = NSPasteboardItem()
item.setData(Data(), forType: concealed)
item.setData(Data(), forType: transient)
item.setString(secret, forType: .string)
pb.prepareForNewContents(with: .currentHostOnly)   // keep it off Universal Clipboard
pb.writeObjects([item])
let count = pb.changeCount

if ttl > 0 {
    guard let me = Bundle.main.executableURL else { fail("copied, but cannot schedule clearing") }
    let watcher = Process()
    watcher.executableURL = me
    watcher.arguments = ["--clear-after", String(ttl), String(count)]
    watcher.standardInput = FileHandle.nullDevice
    watcher.standardOutput = FileHandle.nullDevice
    watcher.standardError = FileHandle.nullDevice
    do { try watcher.run() } catch { fail("copied, but cannot schedule clearing: \(error)") }
    FileHandle.standardError.write("Copied. Clipboard will be cleared in \(ttl)s.\n".data(using: .utf8)!)
} else {
    FileHandle.standardError.write("Copied (no auto-clear).\n".data(using: .utf8)!)
}
