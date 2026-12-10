# MemLens — instructions for Claude / 给 Claude 的项目约定

A native macOS (SwiftUI, Swift 5.9, macOS 13+) memory viewer and cleaner. Package layout: `Sources/MemLens/*.swift`, `Tests/MemLensTests/*.swift`, `Resources/AppIcon.png`, `make_app.sh`.

## Changelog rule / 更新日志规则

Every change must be recorded in `CHANGELOG.md` under `## [Unreleased]` in the same commit, in English and Chinese on one bullet separated by ` / `. Keep the README feature lists (中文 and English) in sync.
每次改动都要在同一次提交里写进 `CHANGELOG.md` 的 `## [Unreleased]`,中英文写在同一条里,用 ` / ` 分隔;README 的功能列表同步更新。

## Conventions / 代码约定

- All user-visible strings use `tr("中文", "English")` (see `Settings.swift`).
- Memory numbers follow Activity Monitor: per-process "Memory" is `ri_phys_footprint`; system "Used" = App Memory + Wired + Compressed (see `SystemMemory.swift`).
- Processes of other users can't be read with `proc_pid_rusage`; they are filled in from `top -l 1 -stats pid,mem` (`TopParser`). Mark them as estimated, never invent numbers.
- Never allow ending critical processes (`ProcessKiller.protectedNames`, pid ≤ 1, self). Always confirm before quitting; quit apps via `NSRunningApplication.terminate()` first so they can save.
- Admin actions go through `AdminRunner` (osascript with administrator privileges); never store passwords.
- This repo is usually edited from a Linux cloud session without the Swift toolchain, so code can't be compiled there. Say so honestly; the user compiles on their Mac.

## Tests / 测试

Pure-logic tests (top parsing, grouping, sorting, formatting) in `Tests/MemLensTests`; run `swift test` (needs full Xcode). Anything touching real processes or the UI is verified by running the app.
