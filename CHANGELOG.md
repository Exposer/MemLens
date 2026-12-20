# Changelog / 更新日志

## [Unreleased]

### Added / 新增
- System memory breakdown (App Memory, Wired, Compressed, Cached Files, Free), Available, Swap and Inactive, matching Activity Monitor / 系统内存分类(App 内存、联动、被压缩、已缓存文件、空闲)及可用、交换、非活跃,口径与活动监视器一致
- Memory pressure badge and live chart of used % and pressure % / 内存压力指示和已使用 %、压力 % 的实时曲线
- Sortable, searchable process list with memory, resident size, share of RAM, process count, PID and user / 可排序、可搜索的进程列表:内存、实际驻留、占比、进程数、PID、用户
- Group by app, with expandable helper processes / 按应用分组,可展开查看各个 Helper 进程
- System processes' memory filled in via the built-in top / 通过系统自带的 top 补齐系统进程的内存
- Quit / force quit from the context menu or toolbar, admin prompt for system processes, critical processes protected / 右键或工具栏退出、强制退出;系统进程可用管理员密码结束;关键系统进程受保护
- Free Memory panel: quit several apps at once and purge the disk cache, with a before/after comparison / 「释放内存」面板:批量退出应用、清理磁盘缓存,显示前后对比
- Menu bar item with used %, pressure and top apps / 菜单栏显示已使用百分比、压力和占用最多的应用
- Chinese and English UI / 中英文界面
- Minimize or close the main window to the menu bar: the Dock icon is hidden until the window is reopened from the menu bar item (can be turned off in Settings) / 最小化或关闭主窗口时隐藏到菜单栏:Dock 图标随之隐藏,从菜单栏重新打开窗口时恢复(可在设置里关闭)

### Fixed / 修复
- With "Minimize to the menu bar" on, ⌘M / Window › Minimize is intercepted in `performMiniaturize:` and hides the main window before it miniaturizes, so the Dock icon stays hidden. / 开启「最小化到菜单栏」时,⌘M 或「窗口 › 最小化」在 `performMiniaturize:` 中被拦截,窗口缩进 Dock 之前就隐藏主窗口,Dock 图标保持隐藏。
- Ending processes as administrator checks that each PID still belongs to the process confirmed by the user, so a reused PID is not signaled. / 以管理员身份结束进程时,会确认每个 PID 仍属于用户确认的进程,避免结束复用了该 PID 的其它进程。
- Ending system processes as administrator: the error alert now actually appears when the kill fails (setting it inside the old alert's action was swallowed while that alert dismissed), the selection is cleared and the list refreshes after the processes exit; quitting apps from the Free Memory panel now falls back to a terminate signal when an app refuses the graceful quit request / 以管理员身份结束系统进程:结束失败时错误提示现在能真正弹出(之前在上一个弹窗的动作里设置,会被随后的关闭清掉),结束后清除选中项并在进程退出后刷新列表;「释放内存」面板退出应用时,若应用不接受正常退出请求会再发送终止信号
- After purging or quitting from the Free Memory panel, the before/after comparison invalidates the `top` cache first, so system-process numbers in the comparison aren't stale; quitting from the main list also invalidates it / 在「释放内存」面板清理缓存或退出应用后,前后对比会先作废 `top` 缓存,对比里的系统进程数值不再过时;从主列表退出进程后也会作废它
- The menu bar panel's Purge button is disabled while a purge is running, so it can't start twice / 清理进行中时菜单栏面板的「清理缓存」按钮会变灰,不会重复启动
- In English, the quit confirmation and protected-process alert separate names with commas instead of the Chinese `、` / 英文界面里退出确认和受保护进程提示中的名称改用逗号分隔,不再用中文顿号
- App bundle paths with a trailing slash are now grouped as the same app / 带结尾斜杠的 bundle 路径现在也能正确归到同一个应用分组
- Grouped rows with several processes showed "—" in the PID column; they now show the app's main PID, or the smallest PID when there is no app process / 多进程分组行的 PID 列原来显示「—」,现在显示应用主进程 PID,没有应用进程时显示最小 PID
- Search matches a PID prefix, a user-name substring and the executable path, so typing part of a PID finds the process / 搜索支持 PID 前缀、用户名片段和可执行文件路径,输入一部分 PID 也能找到进程
- The Free Memory panel now falls back to SIGTERM when an app refuses to quit or is no longer reachable through NSRunningApplication / 「释放内存」面板在应用拒绝退出、或已经无法通过 NSRunningApplication 联系到它时,改为发送 SIGTERM
- `top` is no longer capped at 5000 processes, treats a hung `top` as a timeout, and accepts a `0B` reading / `top` 不再限制最多 5000 个进程;`top` 卡住时会超时放弃;内存为 `0B` 的读数也能识别
- Byte formatting no longer prints "1024 MB" or "1024 KB" when rounding crosses the next unit / 字节格式化在四舍五入跨过下一档时,不再显示「1024 MB」或「1024 KB」
- Before sending a signal, MemLens re-checks that the PID is not a critical process, in case the PID was reused after confirmation / 发送信号前再次确认该 PID 不是关键进程,防止确认之后 PID 被复用
- A second Purge click while one is already running is ignored / 清理缓存进行中时,再次点击会被忽略
- "Free" memory counted speculative pages that are already part of Cached Files, so the memory bar and legend could add up to more than total RAM; speculative pages are now subtracted like `vm_stat` does / 「空闲」内存把已算在「已缓存文件」里的 speculative 页又算了一遍,内存条和图例合计可能超过总内存;现在和 `vm_stat` 一样减去 speculative 页
- The Free Memory panel no longer lists Finder (it is relaunched at once), and batch quit now re-checks the protected-process list and never touches MemLens itself / 「释放内存」面板不再列出访达(退出后会被系统立刻重启),批量退出也会再次检查受保护进程,不会退出 MemLens 自己
- Ending system processes as administrator no longer fails the whole batch when one of the processes has already exited / 以管理员身份结束系统进程时,其中一个进程已经退出不再导致整批报错
- Memory legend labels were cut off ("App Mem…", "Compres…", "Cached Fi…") in narrower windows; the legend now wraps into a grid instead of truncating / 窗口较窄时内存图例文字被截断(「App Mem…」「Compres…」「Cached Fi…」);图例现在放不下时自动换成多行网格,不再截断
- After minimizing to the menu bar, clicking the app icon (Dock, Finder, Launchpad) did nothing: the menu bar item's own windows made macOS report visible windows, so the hidden main window was never shown; the minimize button is also taken over as soon as the window appears, not only after it becomes key / 最小化到菜单栏后,再点应用图标(Dock、访达、启动台)没有反应:菜单栏图标自己的窗口让系统以为还有可见窗口,隐藏的主窗口一直没被调出;最小化按钮现在在窗口一出现时就接管,不再依赖窗口先成为焦点
- Build failed with the macOS 13 deployment target: the expandable table now needs macOS 14 and falls back to a flat table on macOS 13 / 以 macOS 13 为目标时编译失败:可展开的分组表格改为仅在 macOS 14+ 使用,macOS 13 上退化为平铺表格
- Helper apps registered with NSWorkspace (nested `Helper.app`) are grouped under their outer app and no longer picked as the app's main process / 登记在 NSWorkspace 里的嵌套 `Helper.app` 现在归到最外层应用下,也不会被误当成主进程
- Selecting a group together with its child processes no longer signals them twice or lists them twice in the quit dialog / 同时选中分组和它的子进程时,不再重复发送信号、确认框里也不再重复列出
- Apps with a single process no longer show an expand arrow that only repeats the same row / 只有一个进程的应用不再显示展开箭头(展开后只是重复同一行)
- "Quit Selected" is disabled when the selection no longer matches any row (process exited or grouping switched) / 选中项已不在表中(进程已退出或切换了分组)时,「退出所选」会变灰
- Turning off the menu bar item while the main window was hidden left the app with no window, no Dock icon and no menu bar item, so it could not be reached again; the Dock icon now comes back as soon as the menu bar item is turned off / 在主窗口隐藏时关掉菜单栏图标,会让应用既没有窗口、也没有 Dock 图标和菜单栏入口,再也打不开;现在一关掉菜单栏图标就恢复 Dock 图标
- The Free Memory panel's "Quit Selected Apps" quits apps without asking; it now shows a confirmation with the app count and estimated freed memory first / 「释放内存」面板的「退出所选应用」原本不确认就直接退出;现在先显示应用数量和预计释放量的确认框
- Process-list enumeration retries if processes start during the sysctl read, and batch-quit confirmation now acts on the exact app list and estimate shown / 进程列表读取期间若有新进程启动会重试;批量退出确认现在会严格按确认框显示的应用列表和预计释放量执行

### Changed / 改进
- Process scanning reuses one path buffer per scan and resolves each uid's user name and each bundle's display name only once per scan, cutting per-refresh allocations and lock lookups / 进程扫描每次复用同一个路径缓冲区,每个 uid 的用户名和每个 bundle 的显示名每次扫描只查一次,减少刷新时的内存分配和加锁查询
- The history chart keeps stable point identities across refreshes, and `tr()` caches the language setting instead of reading UserDefaults on every call / 历史曲线在刷新之间保持稳定的点标识;`tr()` 缓存语言设置,不再每次调用都读 UserDefaults
- The Free segment of the memory bar is easier to see, the pressure badge rounds its percentage, and a partly unreadable group says that its memory total is low / 内存条的「空闲」段更容易辨认,压力百分比改为四舍五入;分组里有读不到的进程时,会提示合计偏低
- `make_app.sh` asks SwiftPM for the release binary path instead of assuming `$BUILD_DIR/release` / `make_app.sh` 改为向 SwiftPM 查询 release 二进制路径,不再假定在 `$BUILD_DIR/release`
- `tr()` looks up the system language once instead of on every call (it runs for every row on every refresh) / `tr()` 只查一次系统语言,不再每次调用都查(每次刷新每一行都会调用)
- The menu bar item shows a memory chip icon next to the used %, so it's recognizable once the app is hidden there / 菜单栏图标在已使用百分比旁加上内存条图标,隐藏到菜单栏后更容易认出来
- The Free Memory toolbar button now shows its title, and the menu bar panel has a "Free Memory…" button that opens it directly / 工具栏的「释放内存」按钮现在显示文字,菜单栏面板新增「释放内存…」按钮可直接打开该面板
- `top` results are cached for up to 10 s (re-run early when new system processes appear) instead of running on every refresh, cutting background CPU use / `top` 结果最多缓存 10 秒(出现新的系统进程时提前重跑),不再每次刷新都运行,降低后台 CPU 占用
- User names are cached per uid instead of being looked up with `getpwuid` for all ~800 processes on every refresh, and processes of other users skip the `proc_pid_rusage` call that can only fail; fewer syscalls and no more "Retrieve User by ID" log flood / 用户名按 uid 全局缓存,不再每次刷新对所有约 800 个进程调用 `getpwuid`;其他用户的进程也跳过必然失败的 `proc_pid_rusage`,系统调用更少,也不再刷屏「Retrieve User by ID」日志
- The cached `top` result is dropped after quitting apps, so system-process numbers update right away / 退出应用后立即作废 `top` 缓存,系统进程的数值马上更新
- `top` sampling now uses monotonic time and caches empty results to avoid repeated launches when unavailable; out-of-range memory values are rejected safely / `top` 采样改用单调时钟并缓存空结果,避免不可用时反复启动;超出范围的内存数值会安全拒绝
- `pressurePercent` is documented as 100 minus `kern.memorystatus_level` (higher means more strain), matching what the code and the "Pressure %" chart actually do; the earlier "higher means more free" note was wrong / 内存压力百分比注释改为「100 减去 `kern.memorystatus_level`,越高越紧张」,与代码和「压力 %」曲线的实际行为一致;之前「越高越空闲」的说法是错的
