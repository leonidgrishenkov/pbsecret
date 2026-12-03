# pbsecret

A tiny macOS CLI tool (single Swift file, no dependencies) that copies a secret to the clipboard "the password-manager way". It is like `pbcopy`, but:

- **Hidden from clipboard history.** The item carries the `org.nspasteboard.ConcealedType` and `org.nspasteboard.TransientType` marker types (see nspasteboard.org). Clipboard managers that follow the convention (Maccy, Raycast, Alfred, Paste, Spotlight clipboard history on macOS 26+) don't record it.
- **Kept off Universal Clipboard.** It writes with `prepareForNewContents(with: .currentHostOnly)`, so the secret isn't synced to the user's other Apple devices.
- **Cleared automatically.** After N seconds (default 30, `0` = never) the clipboard is cleared, but only if `changeCount` hasn't changed. If the user copied something else in the meantime, that is left alone.

## Files

- `pbsecret.swift`: the whole tool.

## Build & usage

```sh
swiftc -O pbsecret.swift -o ~/.local/bin/pbsecret   # requires Xcode Command Line Tools

some-command | pbsecret [seconds]   # read from the pipe; one trailing "\n" is stripped
pbsecret [seconds]                  # stdin is a TTY: hidden prompt (echo disabled via termios)
```

## How it works

1. Read the secret, either from the pipe or from a no-echo TTY prompt.
2. Build one `NSPasteboardItem` that holds the marker types and the string, then write it with a single `writeObjects` call. Doing it in one write means a polling clipboard manager can never see the text without the markers.
3. Record `pb.changeCount`, then re-launch its own binary (`Bundle.main.executableURL`) as a detached watcher: `pbsecret --clear-after <seconds> <changeCount>`. The watcher ignores SIGHUP, sleeps, and calls `clearContents()` only if `changeCount` still matches. The parent returns at once.

## Constraints / design decisions

- macOS only (AppKit). It must be **compiled**: re-exec doesn't work under `swift pbsecret.swift`, because there the executable is the Swift interpreter.
- Re-exec is used on purpose instead of `fork()`/`daemon()`, because forking after AppKit or XPC has been touched is unsafe.
- `--clear-after` is an internal, undocumented mode. Keep its argument format stable.
- Clearing does **not** restore the previous clipboard contents (unlike `pass -c`). This keeps the tool simple, since the old contents may not be text.
- Keep it a single dependency-free file.

## Non-goals / caveats

- The markers are a convention, not protection. Any running app can read the general pasteboard while the secret is in it.
- Apple has not officially documented whether Spotlight's history honours the markers. It has been observed to work.

## Testing

There are no automated tests, because the tool needs a real macOS pasteboard. It has been verified by hand on macOS. To check a change, copy a dummy string, then confirm that:

- it is absent from Spotlight's (⌘Space, ⌘4) and other managers' clipboard history,
- it doesn't appear on a paired iPhone,
- the clipboard is empty after N seconds,
- copying something else before the timeout prevents the clearing.
