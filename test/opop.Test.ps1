# test/opop.Test.ps1 — 双版本(pwsh 7 / PowerShell 5.1)跑:  pwsh -NoProfile -File test\opop.Test.ps1
. "$PSScriptRoot\..\opop.ps1"
$ErrorActionPreference = 'Continue'
$script:OpopFile = "$PSScriptRoot\tmp.json"   # 测试不碰真实数据
Remove-Item $script:OpopFile -ErrorAction SilentlyContinue
function assert($c,$m){ if(-not $c){ throw "FAIL: $m" } else { "ok: $m" } }

# ---- Task 1 ----
# 1. 不存在 → 空数组
assert ((Get-OpopBookmarks).Count -eq 0) 'missing file => empty'

# 2. 写一条再读 → 数组长度 1
Save-OpopBookmarks @([pscustomobject]@{ name='a'; path='D:\x y' })
$one = @(Get-OpopBookmarks)
assert ($one.Count -eq 1 -and $one[0].path -eq 'D:\x y') 'roundtrip one'
assert (([IO.File]::ReadAllText($script:OpopFile)).TrimStart().StartsWith('[')) 'single item still array on disk'

# 3. 写第二条 → 不报错,长度 2
Save-OpopBookmarks ($one + [pscustomobject]@{ name='b'; path='D:\z' })
assert (@(Get-OpopBookmarks).Count -eq 2) 'two items'

# 4. 无 BOM
$bytes = [IO.File]::ReadAllBytes($script:OpopFile)
assert (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB)) 'no BOM'

# 5. 坏 JSON → throw 且文件不动
[IO.File]::WriteAllText($script:OpopFile, '{broken')
$threw = $false; try { Get-OpopBookmarks | Out-Null } catch { $threw = $_.Exception.Message -match 'tmp.json' }
assert $threw 'bad json throws with path'
assert ([IO.File]::ReadAllText($script:OpopFile) -eq '{broken') 'bad json left intact'

# ---- Task 2 ----
Remove-Item $script:OpopFile -ErrorAction SilentlyContinue
$tmpDir = Join-Path $PSScriptRoot 'tmp dir with space'; New-Item -ItemType Directory $tmpDir -Force | Out-Null

# add 指定路径,名字取目录名
opop add $tmpDir *>> $null
$bm = @(Get-OpopBookmarks)
assert ($bm.Count -eq 1 -and $bm[0].name -eq 'tmp dir with space' -and $bm[0].path -eq $tmpDir) 'add path, name=dirname'

# add 起别名
opop add alias $tmpDir *>> $null
assert (@(Get-OpopBookmarks).Count -eq 2) 'add with alias'

# add 重名 → 拒绝
opop add alias $tmpDir *>> $null
assert (@(Get-OpopBookmarks).Count -eq 2) 'duplicate name rejected'

# add 不存在的路径 → 拒绝
opop add nope 'Z:\definitely\not\here' *>> $null
assert (@(Get-OpopBookmarks).Count -eq 2) 'missing path rejected'

# mv 别名 → 只删那一条
opop mv alias *>> $null
assert (@(Get-OpopBookmarks).Count -eq 1) 'mv by name'

# mv 不存在 → 不报错计数不变
opop mv nothere *>> $null
assert (@(Get-OpopBookmarks).Count -eq 1) 'mv missing is no-op'

# mv 当前目录(无参)→ 按路径匹配
Push-Location $tmpDir; opop mv *>> $null; Pop-Location
assert (@(Get-OpopBookmarks).Count -eq 0) 'mv cwd by path'

# list 标 [缺失]
Save-OpopBookmarks @([pscustomobject]@{ name='ghost'; path='D:\no\such' })
$out = opop list | Out-String
assert ($out -match 'ghost' -and $out -match '\[缺失\]') 'list marks missing dir'
Remove-Item $tmpDir -Recurse -Force

# ---- Task 3 ----
Remove-Item $script:OpopFile -ErrorAction SilentlyContinue
$dir = Join-Path $PSScriptRoot 'tmpexec'; New-Item -ItemType Directory $dir -Force | Out-Null
opop add go $dir *>> $null

# 1. Select:桩函数替掉 fzf,模拟 --expect 输出(第 1 行=按下的键,第 2 行=选中行)。
#    用 $args 收参(5.1/7 一致),不用 begin/process/end
function global:fzf { $script:fzfArgs = @($args); $script:fzfKey; $input | Select-Object -First 1 }
$script:fzfKey = ''
$pick = Invoke-OpopSelect @(Get-OpopBookmarks)
assert ($pick -and $pick.name -eq 'go') 'select returns name'
assert (($script:fzfArgs -join ' ') -match '--expect' -and ($script:fzfArgs -join ' ') -match 'space,delete') 'fzf --expect space,delete'
assert (($script:fzfArgs -join ' ') -match 'left-click:accept') 'fzf binds left-click accept'
assert (($script:fzfArgs -join ' ') -match '--reverse') 'fzf reverse layout'
Remove-Item Function:\global:fzf

# 1b. 空格 → 只 cd 不执行命令;回车 → cd + 执行
$dirS = Join-Path $PSScriptRoot 'tmpspace'; New-Item -ItemType Directory $dirS -Force | Out-Null
Save-OpopBookmarks @([pscustomobject]@{ name='sp'; path=$dirS })
$marker = Join-Path $dirS 'ran.txt'
$script:fzfKey = 'space'
function global:fzf { $script:fzfKey; $input | Select-Object -First 1 }
Push-Location $PSScriptRoot
opop -c "[IO.File]::WriteAllText('$marker','ran')" *>> $null
$cwdAfterSpace = (Get-Location).Path
Pop-Location
assert ($cwdAfterSpace -eq $dirS -and -not (Test-Path $marker)) 'space: cd only, no exec'
# 回车(key='') → 执行
$script:fzfKey = ''
Push-Location $PSScriptRoot
opop -c "[IO.File]::WriteAllText('$marker','ran')" *>> $null
Pop-Location
assert (Test-Path $marker) 'enter: cd + exec'
Remove-Item Function:\global:fzf
Remove-Item $dirS -Recurse -Force

# 1c. Del → 直接移出收藏,不 cd 不执行
Save-OpopBookmarks @([pscustomobject]@{ name='sp'; path=$dirS })
$script:fzfKey = 'delete'
function global:fzf { $script:fzfKey; $input | Select-Object -First 1 }
Push-Location $PSScriptRoot
opop *>> $null
$cwdAfterDel = (Get-Location).Path
Pop-Location
assert (@(Get-OpopBookmarks).Count -eq 0) 'delete key: bookmark removed'
assert ($cwdAfterDel -eq $PSScriptRoot) 'delete key: no cd'
Remove-Item Function:\global:fzf

# 2. 选中目录已缺失 → 不 cd
Save-OpopBookmarks @([pscustomobject]@{ name='gone'; path='D:\no\such' })
$script:fzfKey = ''
$before = (Get-Location).Path
function global:fzf { $script:fzfKey; $input | Select-Object -First 1 }
opop *>> $null
assert ((Get-Location).Path -eq $before) 'missing dir: no cd'
Remove-Item Function:\global:fzf

# 3. -c 执行自定义命令(写标记文件证明执行了且 cd 了)
#    用 [IO.File] 而非 Set-Content:5.1 下后者写完句柄延迟释放,紧接的读取会报"正由另一进程使用"
#    不用 cmd /c … & …:& 在 PS 语法里是作业运算符,Invoke-Expression 里不可靠
Save-OpopBookmarks @([pscustomobject]@{ name='go'; path=$dir })   # 用例 2 覆盖成了 gone,先恢复
$marker = Join-Path $dir 'ran.txt'
$script:fzfKey = ''
function global:fzf { $script:fzfKey; $input | Select-Object -First 1 }
Push-Location $PSScriptRoot
opop -c "[IO.File]::WriteAllText('$marker','ran'); [IO.File]::AppendAllText('$marker', [Environment]::NewLine + (Get-Location).Path)" *>> $null
Pop-Location
assert (Test-Path $marker) '-c ran'
assert ((Get-Content $marker)[1] -eq $dir) '-c ran inside target dir'
Remove-Item Function:\global:fzf
Remove-Item $dir -Recurse -Force

# 4. opop mv(无参)且当前目录未收藏 → 弹 fzf 选一条移出
$dir2 = Join-Path $PSScriptRoot 'tmpmv'; New-Item -ItemType Directory $dir2 -Force | Out-Null
Remove-Item $script:OpopFile -ErrorAction SilentlyContinue
opop add pickme $dir2 *>> $null
function global:fzf { $script:fzfKey; $input | Select-Object -First 1 }
Push-Location $PSScriptRoot
opop mv *>> $null
Pop-Location
assert (@(Get-OpopBookmarks).Count -eq 0) 'mv no-arg, cwd not bookmarked => fzf pick removes it'
Remove-Item Function:\global:fzf
Remove-Item $dir2 -Recurse -Force

Remove-Item $script:OpopFile -ErrorAction SilentlyContinue
"ALL PASSED ($($PSVersionTable.PSVersion))"
