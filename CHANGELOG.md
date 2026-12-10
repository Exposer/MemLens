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
- Build failed with the macOS 13 deployment target: the expandable table now needs macOS 14 and falls back to a flat table on macOS 13 / 以 macOS 13 为目标时编译失败:可展开的分组表格改为仅在 macOS 14+ 使用,macOS 13 上退化为平铺表格
- Helper apps registered with NSWorkspace (nested `Helper.app`) are grouped under their outer app and no longer picked as the app's main process / 登记在 NSWorkspace 里的嵌套 `Helper.app` 现在归到最外层应用下,也不会被误当成主进程
- Selecting a group together with its child processes no longer signals them twice or lists them twice in the quit dialog / 同时选中分组和它的子进程时,不再重复发送信号、确认框里也不再重复列出
- Apps with a single process no longer show an expand arrow that only repeats the same row / 只有一个进程的应用不再显示展开箭头(展开后只是重复同一行)
- "Quit Selected" is disabled when the selection no longer matches any row (process exited or grouping switched) / 选中项已不在表中(进程已退出或切换了分组)时,「退出所选」会变灰

### Changed / 改进
- The Free Memory toolbar button now shows its title, and the menu bar panel has a "Free Memory…" button that opens it directly / 工具栏的「释放内存」按钮现在显示文字,菜单栏面板新增「释放内存…」按钮可直接打开该面板
- `top` results are cached for up to 10 s (re-run early when new system processes appear) instead of running on every refresh, cutting background CPU use / `top` 结果最多缓存 10 秒(出现新的系统进程时提前重跑),不再每次刷新都运行,降低后台 CPU 占用
