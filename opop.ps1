# opop — 终端目录收藏夹。dot-source 进 profile 后使用,兼容 PowerShell 5.1 / pwsh 7。
# 本文件必须保持 UTF-8 带 BOM(5.1 读无 BOM 文件按 gb2312 解析,中文会乱码)。
# 用法: opop [-c '<命令>'] | opop add [名字] [路径] | opop mv [名字] | opop list

$script:OpopDir  = Join-Path $env:USERPROFILE '.config\opop'
$script:OpopFile = Join-Path $script:OpopDir 'bookmarks.json'

function Get-OpopBookmarks {
  # 不用 return ,@():那个逗号在 @(Get-OpopBookmarks) 包裹下会多留一层嵌套,5.1/7 都一样
  if (-not (Test-Path -LiteralPath $script:OpopFile)) { return @() }
  try {
    $parsed = [IO.File]::ReadAllText($script:OpopFile) | ConvertFrom-Json
    return @($parsed)   # 5.1 下直接 return @(expr) 会被整体当一个对象,先落变量再包
  }
  catch { throw "bookmarks.json 格式错误,请检查: $script:OpopFile" }
}

function Save-OpopBookmarks([object[]]$Items) {
  if (-not (Test-Path $script:OpopDir)) { New-Item -ItemType Directory $script:OpopDir | Out-Null }
  # -InputObject 防止管道把单元素数组展开成裸对象
  [IO.File]::WriteAllText($script:OpopFile, (ConvertTo-Json -InputObject @($Items) -Depth 3), [Text.UTF8Encoding]::new($false))
}

function Invoke-OpopAdd([string]$Name, [string]$Path) {
  # `opop add <路径>` 只给一个参数:若它是存在的目录,则视为路径而非名字
  if (-not $Path -and $Name -and (Test-Path -LiteralPath $Name -PathType Container)) { $Path = $Name; $Name = $null }
  if (-not $Path) { $Path = (Get-Location).Path }
  if (-not (Test-Path -LiteralPath $Path -PathType Container)) { Write-Host "目录不存在: $Path" -ForegroundColor Red; return }
  $Path = (Resolve-Path -LiteralPath $Path).ProviderPath
  if (-not $Name) { $Name = Split-Path -Leaf $Path }
  $items = @(Get-OpopBookmarks)
  $dup = @($items | Where-Object { $_.name -eq $Name })
  if ($dup.Count -gt 0) { Write-Host "名字已存在: $Name ($($dup[0].path))" -ForegroundColor Red; return }
  Save-OpopBookmarks ($items + [pscustomobject]@{ name = $Name; path = $Path })
  Write-Host "已收藏: $Name"
}

function Invoke-OpopMv([string]$Name) {
  $items = @(Get-OpopBookmarks)
  if (-not $Name) {
    $cwd = (Get-Location).Path
    $keep = @($items | Where-Object { $_.path -ne $cwd })
    if ($keep.Count -lt $items.Count) {
      Save-OpopBookmarks $keep
      Write-Host "已移出: $cwd"
      return
    }
    # 当前目录未收藏 → 弹列表选一条移出
    if ($items.Count -eq 0) { Write-Host '收藏夹为空'; return }
    $sel = Invoke-OpopSelect $items
    if (-not $sel) { return }
    $Name = $sel.name
    $items = @(Get-OpopBookmarks)
  }
  $keep = @($items | Where-Object { $_.name -ne $Name })
  if ($keep.Count -eq $items.Count) { Write-Host "未收藏: $Name" -ForegroundColor Red; return }
  Save-OpopBookmarks $keep
  Write-Host "已移出: $Name"
}

function Invoke-OpopList {
  foreach ($b in @(Get-OpopBookmarks)) {
    $line = '{0}  {1}' -f $b.name, $b.path
    if (-not (Test-Path -LiteralPath $b.path)) { $line += '  [缺失]' }
    $line
  }
}

function Invoke-OpopSelect([object[]]$Items) {
  if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) { Write-Host '未找到 fzf,请先安装' -ForegroundColor Red; return $null }
  $lines = @($Items | ForEach-Object { '{0}  {1}' -f $_.name, $_.path })
  # --expect 让空格/Del 不被 fzf 吃掉而是和选中行一起回传:第 1 行=按下的键(回车/鼠标点击为空),第 2 行=选中行
  # 鼠标键名是 left-click(fzf 0.5x+),不是 mouse;focus 事件会在上下键移动时触发,不能绑 accept
  # 5.1 默认 $OutputEncoding=us-ascii,管道喂给 fzf 时中文会变 ??,回来后按名反查必失败;临时切 UTF-8,用完恢复
  $oe = $OutputEncoding; $co = [Console]::OutputEncoding
  try {
    $OutputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $out = @($lines | fzf --height=40% --reverse --border --cycle `
      --header '上下键 选择 · 空格 只进入 · 回车/鼠标 进入并执行 · Del 移出 · Esc 取消' `
      --expect 'space,delete' --bind 'left-click:accept' --prompt 'opop> ')
  } finally { $OutputEncoding = $oe; [Console]::OutputEncoding = $co }
  if ($out.Count -lt 2) { return $null }
  # 按行首名字反查,不切字符串(名字/路径都可能含空格)
  $name = ($out[1] -split '  ', 2)[0]
  $hit = @($Items | Where-Object { $_.name -eq $name })
  if ($hit.Count -eq 0) { return $null }
  return [pscustomobject]@{ key = $out[0]; name = $hit[0].name }
}

function global:opop {
  [CmdletBinding()]
  param([string]$c, [Parameter(ValueFromRemainingArguments, Position = 0)] [string[]]$Args2)

  $sub = @($Args2) | Select-Object -First 1
  switch ($sub) {
    'add'  { $n = $Args2[1]; $p = $Args2[2]; Invoke-OpopAdd $n $p; return }
    'mv'   { $n = $Args2[1]; Invoke-OpopMv $n; return }
    'list' { Invoke-OpopList; return }
  }

  $items = @(Get-OpopBookmarks)
  if ($items.Count -eq 0) { Write-Host '收藏夹为空,用 opop add 添加'; return }
  $sel = Invoke-OpopSelect $items
  if (-not $sel) { return }
  if ($sel.key -eq 'delete') { Invoke-OpopMv $sel.name; return }
  $path = (@($items | Where-Object { $_.name -eq $sel.name }))[0].path
  if (-not (Test-Path -LiteralPath $path)) { Write-Host "目录已不存在: $path" -ForegroundColor Red; return }
  Set-Location -LiteralPath $path
  if ($sel.key -eq 'space') { return }
  if (-not $c) { $c = 'opencode' }
  Invoke-Expression $c
}
