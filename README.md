# opop — 终端目录收藏夹

一个 PowerShell 单文件脚本：手动维护的目录收藏夹，用 fzf 选目录，进入并直接启动 `opencode`。

不依赖访问历史（那是 zoxide 的事），收藏内容完全由你显式增删。

## 为什么做这个（痛点）

- **长路径每次手打**：几个固定项目目录散得很深（`D:\workspace\hicon-doc\03.考核` 这种），每天反复 `cd` 手打或靠历史翻找。
- **zoxide 记的是访问历史**：自动记忆会把临时目录、边边角角的路径都塞进来，想去的那个反而被淹没，还得靠猜前缀再选。
- **进了目录还要再敲命令**：切换到工作目录之后紧接着要起 `opencode`，两步其实是一件事。
- **现成方案不合手**：yazi 是文件管理器，得先开它；插件里又拉不起交互式外部程序，路径绕远。

所以 opop 只做一件事：**一份你亲手维护的目录清单 → fzf 选 → cd 进去 → 顺手把 `opencode`（或你指定的命令）拉起来**。
选目录和"进去之后要干嘛"合成一次操作，不靠历史、不靠猜。

## 功能

- `opop` 弹 fzf 列表选收藏的目录
  - `↑` `↓` 选择
  - **空格** → 只 `cd` 进目录
  - **回车 / 鼠标左键** → `cd` 进目录并执行命令（默认 `opencode`）
  - **Del** → 把这一条移出收藏（不删文件夹）
  - **Esc** → 取消
- `opop -c '<命令>'`：选中的目录进，执行指定命令代替 `opencode`（例如 `opop -c 'claude -c'`）
- `opop add` 收藏当前目录
- `opop list` 只打印列表，不弹 fzf（带 `[缺失]` 标记已不存在的目录）

## 环境要求

- Windows PowerShell 5.1 或 PowerShell 7（两个都能用）
- [fzf](https://github.com/junegunn/fzf) 0.5x+（需要 `--expect` 和鼠标键 `left-click`）
- `opencode`（可选，只是默认要执行的命令）

## 安装

1. 把 `opop.ps1` 拷到 `%USERPROFILE%\.config\opop\opop.ps1`（目录不存在就新建）
2. 在 PowerShell profile 末尾追加一行（两个版本各加一次，先确认 profile 路径）
   - pwsh 7：`$PROFILE`（通常在 `Documents\PowerShell\Microsoft.PowerShell_profile.ps1`）
   - PowerShell 5.1：`$PROFILE`（通常在 `Documents\WindowsPowerShell\profile.ps1` 或 `Microsoft.PowerShell_profile.ps1`）

   ```powershell
   if (Test-Path "$env:USERPROFILE\.config\opop\opop.ps1") { . "$env:USERPROFILE\.config\opop\opop.ps1" }
   ```

3. 新开一个窗口，`opop list` 验证能用（空列表也正常）

> 注意：`opop.ps1` 含中文，文件必须是 **UTF-8 带 BOM**。PowerShell 5.1 会把无 BOM 的 UTF-8 当 ANSI 读，中文全乱码。

## 用法

```
opop                       弹 fzf 列表：空格只 cd，回车/鼠标进入并执行 opencode，Del 移出
opop -c '<命令>'           同上，用 <命令> 代替 opencode
opop add                   收藏当前目录（名字 = 目录名）
opop add <路径>            收藏指定路径（名字 = 目录名）
opop add <名字> <路径>     收藏并起别名
opop mv                    当前目录已收藏 → 移出；否则弹 fzf 选一条移出
opop mv <名字>             移出指定名字的收藏
opop list                  只打印列表，不弹 fzf
```

存储文件：`%USERPROFILE%\.config\opop\bookmarks.json`（UTF-8 无 BOM，数组，每项 `{"name","path"}`）。
可以手工编辑；写坏了会报错并打印路径，不会覆盖你的文件。

## 卸载

删除 `%USERPROFILE%\.config\opop\` 目录，并从 PowerShell profile 里删掉上面那行 dot-source 即可。

## 开发 / 测试

改动后跑双版本测试（Windows PowerShell 5.1 和 PowerShell 7 都要过）：

```powershell
pwsh -NoProfile -File test\opop.Test.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File test\opop.Test.ps1
```

改完记得 `Copy-Item opop.ps1 "$env:USERPROFILE\.config\opop\opop.ps1" -Force` 并保持 UTF-8 BOM。

## License

[MIT](LICENSE)
