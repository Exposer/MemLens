# MemLens

一个原生 macOS 内存查看与释放工具(SwiftUI,macOS 13+)。/ A native macOS memory viewer and cleaner (SwiftUI, macOS 13+).

## 功能

- **系统内存全貌**:App 内存、联动内存、被压缩、已缓存文件、空闲,口径与「活动监视器 › 内存」一致;另有可用内存、交换、非活跃内存。
- **内存压力**:绿 / 黄 / 红指示,以及已使用 % 和压力 % 的实时曲线。
- **到底谁占了内存**:列出所有进程的「内存」(phys_footprint)、实际驻留、占物理内存的比例、进程数、PID、用户,可排序、可搜索(名称、PID 前缀、用户或路径)。
- **按应用分组**:同一个应用的所有 Helper 进程合并成一行(例如 Chrome 的几十个渲染进程),展开可看每个子进程(展开需 macOS 14+)。
- **系统进程也能看到**:root 等其他用户的进程普通权限读不到,自动用系统自带的 `top` 补齐(结果最多缓存 10 秒;发现新进程时提前刷新;可在设置里关闭)。
- **释放内存**:
  - 退出选中的应用或进程(右键菜单或工具栏),强制退出在右键菜单;属于系统的进程可用管理员密码结束;`kernel_task`、`WindowServer`、`loginwindow` 等关键进程受保护。
  - 「释放内存」面板:勾选不用的应用,确认后一键退出,显示预计释放量;运行 `purge` 清理磁盘缓存;操作后显示前后对比。
- **菜单栏**:显示内存图标和已使用百分比,点开看内存条、压力和占用最多的应用,可直接打开「释放内存」面板或清理缓存;最小化(含 ⌘M)或关闭窗口时隐藏到菜单栏,不占 Dock(可关闭)。
- 中英文界面,跟随系统或手动切换。

## Features

- **Full memory breakdown** matching Activity Monitor: App Memory, Wired, Compressed, Cached Files, Free, plus Available, Swap and Inactive.
- **Memory pressure** indicator and a live chart of used % and pressure %.
- **Who is using memory**: every process with Memory (phys_footprint), Resident, share of RAM, process count, PID and user — sortable and searchable by name, PID prefix, user or path.
- **Group by app**: all helper processes of an app collapse into one row, expandable on macOS 14+.
- **System processes included**: processes owned by root or other users are filled in via the built-in `top`, cached for up to 10 seconds with earlier refreshes for newly seen processes (can be turned off).
- **Free memory**: quit apps or processes from the context menu or toolbar, and force quit from the context menu (with an admin prompt for system processes; critical processes are protected); a Free Memory panel to quit several apps at once (confirmed first) and run `purge`, with a before/after comparison.
- **Menu bar** item with an icon and used %, pressure and top apps, plus shortcuts to the Free Memory panel and purge; minimizing (⌘M included) or closing the window hides the app to the menu bar with no Dock icon (optional).
- Chinese and English UI.

## 关于“释放内存”的实话 / An honest note

macOS 会尽量把空闲内存拿来做缓存,所以「空闲」少是正常的,不代表内存不够。判断要看**内存压力**和**交换**:压力是绿色时没必要清理。真正有效的释放办法是退出占用大的应用;`purge` 只清掉文件缓存,缓存会随使用很快长回来。

macOS deliberately fills spare RAM with cache, so low Free memory is normal. Watch **memory pressure** and **swap** instead. Quitting big apps is what actually frees memory; `purge` only drops file cache, which grows back.

## 编译 / Build

需要 Xcode 或 Command Line Tools(Swift 5.9+)。/ Needs Xcode or the Command Line Tools (Swift 5.9+).

```bash
./make_app.sh          # 生成 MemLens.app
open MemLens.app
swift test             # 单元测试(需要完整 Xcode)
```

应用没有沙盒(需要读取其他进程的信息和结束进程),只能本地使用,不能上架 App Store。/ The app is not sandboxed (it reads and ends other processes), so it's for local use, not the App Store.
