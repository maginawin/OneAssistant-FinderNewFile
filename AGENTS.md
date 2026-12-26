# Repository Guidelines

## Project Structure

All sources and configuration files live at the repository root.

- `FinderMenu.swift` implements the sandboxed Finder Sync extension. It sends the target folder to the host app through `FolderRequest.swift`, which both targets compile.
- `main.swift` manages extension status, verifies the request sender, and queues file creation. `EmptyFile.swift` creates the file, `FinderReveal.swift` selects it, and `FinderRename.swift` starts inline renaming when permitted.
- `App.plist` and `Menu.plist` define the two bundles. Each has a matching `.entitlements` file. Keep bundle versions in sync. Icons use SF Symbols.

## Build and Run

Use Swift 6 on macOS. The deployment target is macOS 14. Run these commands from the repository root.

```sh
out=$(mktemp -d)
bash build.sh "$out"
open "$out/FinderNewFile.app"
```

Use a fresh output directory for each build. The script refuses to overwrite an existing app. It compiles both targets, validates property lists and entitlements, applies ad hoc signatures, and verifies the bundle. Launch the app to enable the Finder extension.

Check extension registration with `"$out/FinderNewFile.app/Contents/MacOS/FinderNewFile" --status`. Substitute `--refresh-status` or `--rename-status` to inspect Automation or Accessibility access.

## Coding Style

Use four spaces, UpperCamelCase for types, and lowerCamelCase for methods and variables. Keep UI strings in Simplified Chinese. Follow the existing Swift style manually. No formatter or linter is configured. Add new Swift files to the appropriate `swiftc` invocation in `build.sh`.

## Testing Guidelines

There is no automated test target or coverage threshold. Test in a disposable Finder folder.

1. Use the toolbar button and the folder background menu. Verify that each creates a zero-byte file in the current folder.
2. Leave `未命名` in place. Confirm the next file is `未命名 2` and the original is unchanged.
3. Check automatic renaming with Accessibility access and manual renaming with Return without it. Verify that a write failure displays an alert.

## Commits and Pull Requests

No Git history is available in this checkout. Prefer short imperative subjects such as `Prevent rename after Finder focus changes`. In pull requests, describe the behavior change, link relevant issues, report build and Finder checks separately, and include screenshots for visible changes.
