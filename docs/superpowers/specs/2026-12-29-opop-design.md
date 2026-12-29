# opop — 终端目录收藏夹 设计文档

> 日期：2026-12-29 · 状态：已确认(mv 命名、存储位置均已拍板)

## 1. 意图

用户已装 zoxide(自动记忆)和 yazi(文件管理器),但缺一个**手动维护的目录收藏夹**:
选一个目录 → 进入 → 直接启动 opencode。交互体验对齐 `zi`(fzf 列表、上下键、鼠标),
但收藏内容由用户显式增删,不靠访问历史。

## 2. 目标 / 非目标 / 反目标

**目标**
- `opop add [名字] [路径]` 收藏;`opop mv [名字]` 移出收藏(**不删文件夹**)
- `opop` 弹 fzf 列表,↑↓ 选择;**空格只进入目录,回车/鼠标左键进入并执行命令,Del 移出收藏**,Esc 取消
- 选中后 `cd` 进目录并执行命令,默认 `opencode`;`-c '<命令>'` 可换成别的
- pwsh 7 和 PowerShell 5.1 都能用(用户两个都在用)

**非目标**(YAGNI,用户未提)
- 改名、分组、权重排序、跨机器同步、多选

**反目标**(做了就是错)
- `mv` 绝不能碰真实文件系统,只改 bookmarks.json
- 不能依赖 yazi 插件沙箱(用户明确说 yazi 太麻烦)
- 不能用编译型语言(Rust/Go),用户要的是能随时改的脚本

## 3. 约束

- 机器已装:fzf 0.68.0(支持鼠标)、pwsh 7.6.11、PowerShell 5.1、opencode(node 全局)
- 存储文件:`C:\Users\wangzhifa\.config\opop\bookmarks.json`
- 代码放在 profile 能 dot-source 的单个 `.ps1`
- 中文提示信息(用户中文沟通)

## 4. 方案对比

| 方案 | 做法 | 代价 | 结论 |
|---|---|---|---|
| **A. PowerShell 函数组** | profile 里 dot-source 一个 `.ps1`,fzf 做选择,`Set-Location` + 执行 | 无编译、随改随用、两个 PS 版本通吃 | **采用** |
| B. yazi 插件(Lua) | 在 yazi 里按键触发 | 必须先进 yazi;Lua 沙箱拉不起外部交互程序 | 否决(用户明确否决) |
| C. 独立 exe(Rust) | 像 zoxide 一样发布 | 要编译、要分发、改一行要重编;收益为零 | 否决 |

## 5. 设计细节

### 5.1 命令接口

```
opop                      弹列表 → 选中 → cd → 执行 opencode
opop -c '<命令>'          同上,执行 <命令> 代替 opencode
opop add                  收藏当前目录,名字 = 目录名
opop add <路径>           收藏指定路径,名字 = 目录名
opop add <名字> <路径>    收藏并起别名
opop mv                   移出收藏夹中「当前目录」那一条
opop mv <名字>            移出指定名字的收藏
opop list                 只打印列表,不弹 fzf
```

### 5.2 存储

`~\.config\opop\bookmarks.json`,UTF-8(无 BOM),数组,每项 `{"name": string, "path": string}`。
目录不存在时自动创建。文件不存在视为空列表。手改坏了(JSON 解析失败)报错并提示路径,不覆盖。

### 5.3 fzf 交互

- 输入每行:`<名字>  <路径>`(两个空格分隔),路径从行首列对齐
- `--height=40% --reverse --border --cycle --header` 显示提示
- `--expect 'space,delete' --bind 'left-click:accept'`:
  - **空格** → 只 cd 不执行命令
  - **回车 / 鼠标左键点击** → cd 并执行命令(fzf `--expect` 输出第 1 行空 = 非 expect 键)
  - **Del** → 按选中名字移出收藏,不 cd 不执行
  - `--expect` 输出两行:第 1 行=按下的键(space/delete/空),第 2 行=选中行;`--filter` 模式只输一行(测试桩须模拟两行)
  - **`mouse` 不是合法键名,fzf 0.68 报 `unsupported key: mouse` 直接退出;鼠标键名是 `left-click`**。`focus` 事件会在上下键移动时触发,不能绑 accept
- Esc/Ctrl-C:fzf 返回空,opop 静默退出,不报错
- **5.1 编码坑**:PowerShell 5.1 默认 `$OutputEncoding = us-ascii`,管道喂 fzf 时中文变 `??`,按名反查必失败(表现:选中后静默无反应)。调 fzf 前临时把 `$OutputEncoding` 和 `[Console]::OutputEncoding` 切 UTF-8,`finally` 恢复
- **存储路径含空格**的名字/路径在列表里照常显示,选中后按「第一列名字」反查 JSON 拿路径,不靠切字符串

### 5.4 选中后的行为

```
Set-Location -LiteralPath <path>
Invoke-Expression <命令>        # 默认 'opencode'
```

命令执行完(或 opencode 退出后)shell 停在该目录。

### 5.5 边界

| 情况 | 行为 |
|---|---|
| `add` 名字已存在 | 拒绝,提示已存在的路径 |
| `add` 路径不存在 | 拒绝 |
| 收藏的目录后来被删 | 列表里该行末尾标 `[缺失]`;选中时提示并中止,不 cd |
| `mv` 找不到名字 | 提示「未收藏」 |
| `mv` 当前目录但有多个收藏指向同一路径(别名) | 全部移出 |
| bookmarks.json 解析失败 | 报错,打印路径,**不覆盖文件** |
| fzf 未安装 | `opop`/`opop mv`(交互)报错提示装 fzf;`add`/`list` 照常 |

### 5.6 文件

```
C:\Users\wangzhifa\.config\opop\opop.ps1          # 全部逻辑,约 80 行
D:\ProgramData\documents\PowerShell\Microsoft.PowerShell_profile.ps1       # 追加一行 dot-source
D:\ProgramData\documents\WindowsPowerShell\profile.ps1                    # 追加一行 dot-source
C:\Users\wangzhifa\.config\opop\bookmarks.json  # 用户数据,运行时生成
```

profile 追加的一行(带存在性判断,文件挪走也不报错):
```powershell
if (Test-Path "$env:USERPROFILE\.config\opop\opop.ps1") { . "$env:USERPROFILE\.config\opop\opop.ps1" }
```

## 6. 留给实现者的

- JSON 读写用 `ConvertFrom-Json`/`ConvertTo-Json`(PS 5.1 兼容,不用 `-AsHashtable`)
- 单条数组在 PS 5.1 下 `ConvertFrom-Json` 会解包成对象而非数组,读取后用 `@(...)` 包一层
- UTF-8 无 BOM 写入:PS 5.1 的 `Set-Content -Encoding UTF8` 会带 BOM,用 `[IO.File]::WriteAllText` 配 `[Text.UTF8Encoding]::new($false)`
