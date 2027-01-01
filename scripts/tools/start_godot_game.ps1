# Godot版の通常起動を担当するPowerShellスクリプトです（run_game.bat から呼ばれます）。
# Windows PowerShell 5.1 と pwsh の両方で動くように、三項演算子や ?? を使いません。
# {
#   責務: [start_godot_game.ps1: 固定版Godotを用意し、Godot版のゲームを起動するか、-Check で起動確認を行います]
#   処理: [1: 版番号を godot/engine_version.txt から読む; 2: GODOT_BIN、既定の場所、公式配布物の順で実行ファイルを決める; 3: 実行ファイルの版を確かめる; 4: 素材の取り込みが必要な時だけ --import を行う; 5: 通常起動またはスモーク確認を行う]
#   引数: [Check: 付けると起動確認（ヘッドレスのスモーク）だけを行うスイッチ]
#   戻り値: [int: 通常起動はゲームの終了コード、失敗時は1]
#   副作用: [初回だけ .godot-engine/ に公式のGodotを取得します。素材の取り込みで godot/ の .uid や .import を作ることがあります。godot/.godot/kadocalcio_import.stamp を書きます。取得と取り込みの間だけ .godot-engine/start.lock を握ります]
#   エラー: [例外: 実行ファイルが無い、版が違う、取得物の SHA-256 が違う、取り込みや確認に失敗した時に日本語の理由を出して exit 1 で終わります]
#   補足: [ネットワークは初回の取得だけで使います。GODOT_BIN を指定した時は黙って別の実行ファイルへ切り替えず、無ければ失敗します]
# }
param([switch]$Check)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# 公式配布物の取得に TLS 1.2 を使います（古い Windows PowerShell 5.1 の既定では無効なことがあるため）。
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# .github/workflows/godot-bootstrap.yml の Windows の sha256 と一致させる値です。変える時はワークフローも同時に直します。
$GodotWindowsZipSha256 = '731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953'

# {
#   責務: [Get-GodotVersion: godot/engine_version.txt から固定版の版番号を読みます]
#   処理: [1: ファイルを UTF-8 で読む; 2: 前後の空白を除く]
#   引数: [ProjectRoot: リポジトリのルートフォルダ]
#   戻り値: [string: 版番号（例 4.7.2）]
#   エラー: [例外: ファイルが無い時]
# }
function Get-GodotVersion {
    param([string]$ProjectRoot)
    $path = Join-Path $ProjectRoot 'godot\engine_version.txt'
    return (Get-Content -LiteralPath $path -Raw -Encoding UTF8).Trim()
}

# {
#   責務: [Invoke-GodotProcess: Godot実行ファイルを引数付きで動かし、終了コードと出力を返します]
#   処理: [1: 各引数を二重引用符で囲み、一つの引数文字列にする; 2: 標準出力と標準エラーを読み取れる子プロセスとして起動する; 3: 制限時間まで終了を待つ; 4: 制限時間を超えたら子プロセスを止めて TimedOut を真にする]
#   引数: [Engine: Godot実行ファイルの完全パス; Arguments: 渡す引数の配列; TimeoutMs: 制限時間（ミリ秒。-1 は無制限）]
#   戻り値: [hashtable: ExitCode（終了コード）、Stdout（標準出力）、Stderr（標準エラー）、TimedOut（制限時間を超えた真偽）]
#   副作用: [子プロセスを起動します。制限時間を超えた時は子プロセスを終了させます]
#   エラー: [例外: 実行ファイルを起動できない時]
#   補足: [空白や日本語を含むパスでも一つの引数として渡るよう、引数は常に引用します。Windows PowerShell 5.1 でも標準エラーを例外にしないため、ProcessStartInfo を使います]
# }
function Invoke-GodotProcess {
    param([string]$Engine, [string[]]$Arguments, [int]$TimeoutMs = -1)
    $quoted = @()
    foreach ($argument in $Arguments) {
        # 引数の中に空白や日本語があっても一つの引数として渡るように囲みます
        $quoted += ('"' + $argument + '"')
    }
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $Engine
    $startInfo.Arguments = ($quoted -join ' ')
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $startInfo.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $startInfo.CreateNoWindow = $true
    $process = [System.Diagnostics.Process]::Start($startInfo)
    try {
        # 出力の読み取りを先に始め、パイプが詰まって止まらないようにします
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        $timedOut = $false
        if ($TimeoutMs -lt 0) {
            $process.WaitForExit()
        }
        elseif (-not $process.WaitForExit($TimeoutMs)) {
            $timedOut = $true
            try { $process.Kill() } catch { }
            $process.WaitForExit()
        }
        $stdout = $stdoutTask.Result
        $stderr = $stderrTask.Result
        return @{
            ExitCode = $process.ExitCode
            Stdout = $stdout
            Stderr = $stderr
            TimedOut = $timedOut
        }
    }
    finally {
        $process.Dispose()
    }
}

# {
#   責務: [Assert-GodotVersion: 使う実行ファイルが固定版の安定版であることを確かめます]
#   処理: [1: --version を実行する; 2: 標準出力の先頭行が「版.stable.」で始まるか調べる]
#   引数: [Engine: 確かめる実行ファイル; Version: 固定版の版番号]
#   戻り値: [string: 実際に表示された版の文字列]
#   エラー: [例外: 実行に失敗した時、または版が違う時]
# }
function Assert-GodotVersion {
    param([string]$Engine, [string]$Version)
    $result = Invoke-GodotProcess -Engine $Engine -Arguments @('--version') -TimeoutMs 60000
    if ($result.TimedOut -or $result.ExitCode -ne 0) {
        throw "Godot の --version が失敗しました。実行ファイルを確かめてください: ${Engine}"
    }
    $actual = ''
    foreach ($line in ($result.Stdout -split "`r?`n")) {
        if ($line.Trim() -ne '') {
            $actual = $line.Trim()
            break
        }
    }
    if (-not $actual.StartsWith($Version + '.stable.')) {
        throw "Godot の版が違います。必要な版: ${Version} 安定版 / 実際: ${actual}"
    }
    return $actual
}

# {
#   責務: [Install-GodotEngine: 公式配布物を取得して SHA-256 を確かめ、版のフォルダへ展開します]
#   処理: [1: .godot-engine/ に一時フォルダを作る; 2: 配布物を一時フォルダへ取得する; 3: SHA-256 を照合する; 4: 一時フォルダへ展開する; 5: 版のフォルダへ移す; 6: 成功でも失敗でも一時フォルダを消す]
#   引数: [ProjectRoot: リポジトリのルートフォルダ; Version: 固定版の版番号]
#   戻り値: [string: 取得した実行ファイルの完全パス]
#   副作用: [.godot-engine/<版>/ を作成します。一時フォルダは最後に削除します]
#   エラー: [例外: 取得に失敗した時、SHA-256 が違う時、展開後に実行ファイルが無い時]
#   補足: [取得物は約80MBです。途中で切れても版のフォルダは作られないため、壊れた物を使いません]
# }
function Install-GodotEngine {
    param([string]$ProjectRoot, [string]$Version)
    $engineRoot = Join-Path $ProjectRoot '.godot-engine'
    $versionDir = Join-Path $engineRoot $Version
    $exeName = "Godot_v${Version}-stable_win64_console.exe"
    $zipName = "Godot_v${Version}-stable_win64.exe.zip"
    $url = "https://github.com/godotengine/godot-builds/releases/download/${Version}-stable/${zipName}"

    New-Item -ItemType Directory -Force -Path $engineRoot | Out-Null
    $workDir = Join-Path $engineRoot ('tmp-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $workDir | Out-Null
    try {
        $zipPath = Join-Path $workDir $zipName
        $extractDir = Join-Path $workDir 'extract'
        Write-Host "Godot ${Version} を初回だけ公式サイトから取得します（約80MB、ネット接続が必要です）。"
        Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing
        # 展開の前に、取得物が想定の配布物と一致することを確かめます
        $actualHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
        if ($actualHash -ne $GodotWindowsZipSha256) {
            throw "Godot の取得物の SHA-256 が一致しません。取得をやり直してください。"
        }
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir
        if (-not (Test-Path -LiteralPath (Join-Path $extractDir $exeName) -PathType Leaf)) {
            throw "取得した Godot の配布物に実行ファイルが見つかりません: ${exeName}"
        }
        # 成功した展開だけを版のフォルダへ移します（壊れた古いフォルダは消してから移します）
        if (Test-Path -LiteralPath $versionDir) {
            Remove-Item -LiteralPath $versionDir -Recurse -Force
        }
        Move-Item -LiteralPath $extractDir -Destination $versionDir
        return (Join-Path $versionDir $exeName)
    }
    finally {
        if (Test-Path -LiteralPath $workDir) {
            Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# {
#   責務: [Resolve-GodotEngine: 使うGodot実行ファイルを決めます]
#   処理: [1: GODOT_BIN があれば、そのファイルだけを使う（無ければ失敗）; 2: 無ければ .godot-engine/<版>/ の実行ファイルを使う; 3: それも無ければ公式配布物を取得する]
#   引数: [ProjectRoot: リポジトリのルートフォルダ; Version: 固定版の版番号]
#   戻り値: [string: 使う実行ファイルの完全パス]
#   副作用: [初回は .godot-engine/ に取得します]
#   エラー: [例外: GODOT_BIN の実行ファイルが無い時、取得に失敗した時]
#   補足: [GODOT_BIN が無いファイルを指す時は、別の実行ファイルへ黙って切り替えません]
# }
function Resolve-GodotEngine {
    param([string]$ProjectRoot, [string]$Version)
    $explicit = $env:GODOT_BIN
    if ($explicit) {
        if (-not (Test-Path -LiteralPath $explicit -PathType Leaf)) {
            throw "GODOT_BIN で指定された実行ファイルが見つかりません: ${explicit}"
        }
        return (Resolve-Path -LiteralPath $explicit).Path
    }
    $exeName = "Godot_v${Version}-stable_win64_console.exe"
    $cached = Join-Path (Join-Path (Join-Path $ProjectRoot '.godot-engine') $Version) $exeName
    if (Test-Path -LiteralPath $cached -PathType Leaf) {
        return $cached
    }
    return (Install-GodotEngine -ProjectRoot $ProjectRoot -Version $Version)
}

# {
#   責務: [Enter-GodotStartLock: 取得と取り込みの間、別の起動と並ばないように排他を握ります]
#   処理: [1: .godot-engine/ を作る; 2: start.lock を共有なしで開く; 3: 開けない間は500msごとに待ち、最初の1回だけ知らせる; 4: 10分を超えたら日本語の例外を投げる]
#   引数: [ProjectRoot: リポジトリのルートフォルダ]
#   戻り値: [FileStream: 握っている排他のストリーム]
#   副作用: [.godot-engine/start.lock を作ります（消しません）。待つ間は「別の起動が準備中のため待っています。」を表示します]
#   エラー: [例外: 10分待っても排他を握れない時]
#   補足: [ゲーム本体の実行中は握りません。呼び出し側は Exit-GodotStartLock で必ず閉じます]
# }
function Enter-GodotStartLock {
    param([string]$ProjectRoot)
    $engineRoot = Join-Path $ProjectRoot '.godot-engine'
    New-Item -ItemType Directory -Force -Path $engineRoot | Out-Null
    $lockPath = Join-Path $engineRoot 'start.lock'
    $deadline = [DateTime]::UtcNow.AddMinutes(10)
    $notified = $false
    while ($true) {
        try {
            # 共有なしで開けた間だけ、ほかの起動は同じファイルを開けません
            return [System.IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
        }
        catch [System.IO.IOException] {
            if (-not $notified) {
                Write-Host '別の起動が準備中のため待っています。'
                $notified = $true
            }
            if ([DateTime]::UtcNow -ge $deadline) {
                throw '別の起動の準備が10分以上終わらないため、始められませんでした。しばらく待ってから再度実行してください。'
            }
            Start-Sleep -Milliseconds 500
        }
    }
}

# {
#   責務: [Exit-GodotStartLock: Enter-GodotStartLock で握った排他を閉じます]
#   処理: [1: ストリームが有れば閉じる]
#   引数: [Lock: Enter-GodotStartLock が返したストリーム]
#   戻り値: [None: 何も返しません]
#   副作用: [排他を解放します。ロックファイルは消しません]
# }
function Exit-GodotStartLock {
    param($Lock)
    if ($null -ne $Lock) {
        $Lock.Close()
    }
}

# {
#   責務: [Get-GodotSourceFiles: 取り込み判定に使うプロジェクトのファイル一覧を返します]
#   処理: [1: godot/ の全ファイルを数える; 2: 先頭が .godot のもの（取り込みの生成物）を除く]
#   引数: [GodotDir: godot フォルダの完全パス]
#   戻り値: [array: 対象のFileInfoの配列]
#   補足: [取り込みで .uid や .import が増えるため、取り込みの後にも数え直します]
# }
function Get-GodotSourceFiles {
    param([string]$GodotDir)
    $files = @(Get-ChildItem -LiteralPath $GodotDir -Recurse -File -Force)
    $selected = @()
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($GodotDir.Length).TrimStart('\', '/')
        # .godot の中は Godot が作る生成物なので数えません
        if ($relative -notmatch '^\.godot[\\/]') {
            $selected += $file
        }
    }
    return $selected
}

# {
#   責務: [Invoke-GodotImportIfNeeded: 素材の取り込みが必要な時だけ --import を実行し、印を書きます]
#   処理: [1: 印が無い、ファイル数が違う、印より新しいファイルがあれば必要と判断する; 2: 必要な時だけ --headless --import を実行する; 3: 終了コードが0の時だけファイル数を印に書く]
#   引数: [Engine: Godot実行ファイル; ProjectRoot: リポジトリのルートフォルダ]
#   戻り値: [None: 取り込みが不要なら何もしません]
#   副作用: [godot/.godot/kadocalcio_import.stamp を書きます。取り込みで godot/ のファイルが増えることがあります]
#   エラー: [例外: 取り込みの終了コードが0以外の時]
# }
function Invoke-GodotImportIfNeeded {
    param([string]$Engine, [string]$ProjectRoot)
    $godotDir = Join-Path $ProjectRoot 'godot'
    $stampPath = Join-Path $godotDir '.godot\kadocalcio_import.stamp'

    $files = Get-GodotSourceFiles -GodotDir $godotDir
    $needImport = $true
    if (Test-Path -LiteralPath $stampPath -PathType Leaf) {
        $stored = -1
        try {
            $stored = [int]((Get-Content -LiteralPath $stampPath -Raw).Trim())
        }
        catch {
            $stored = -1
        }
        $stampTime = (Get-Item -LiteralPath $stampPath).LastWriteTimeUtc
        $newer = @($files | Where-Object { $_.LastWriteTimeUtc -gt $stampTime })
        $needImport = ($stored -ne $files.Count) -or ($newer.Count -gt 0)
    }
    if (-not $needImport) {
        return
    }

    Write-Host '素材を取り込みます（初回、または素材を変更した後だけ行います）。'
    $result = Invoke-GodotProcess -Engine $Engine -Arguments @('--headless', '--path', $godotDir, '--import') -TimeoutMs -1
    if ($result.ExitCode -ne 0) {
        Write-Host $result.Stdout
        Write-Host $result.Stderr
        throw "素材の取り込みに失敗しました（終了コード: $($result.ExitCode)）。"
    }

    # 取り込みで増えた生成物を含めて数え直してから印を書きます
    $files = Get-GodotSourceFiles -GodotDir $godotDir
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $stampPath) | Out-Null
    Set-Content -LiteralPath $stampPath -Value $files.Count -Encoding ASCII
}

# {
#   責務: [Invoke-GodotSmokeCheck: ヘッドレスのスモーク起動を行い、準備の出来を判定します]
#   処理: [1: scripts/tools/godot_runner.py の run_smoke と同じ引数で起動する; 2: 制限時間内に終わるか調べる; 3: 終了コード0、準備の印あり、エラー行なしを確かめる]
#   引数: [Engine: Godot実行ファイル; GodotDir: godot フォルダの完全パス]
#   戻り値: [None: 成功時は何も返さず、失敗時は例外を投げます]
#   エラー: [例外: 制限時間超過、終了コード不一致、KADOCALCIO_BOOTSTRAP_READY が無い、SCRIPT ERROR または ERROR の行がある時]
# }
function Invoke-GodotSmokeCheck {
    param([string]$Engine, [string]$GodotDir)
    $arguments = @('--path', $GodotDir, '--headless', '--audio-driver', 'Dummy', '--quit-after', '120', '--', '--smoke-exit')
    $result = Invoke-GodotProcess -Engine $Engine -Arguments $arguments -TimeoutMs 250000
    $output = $result.Stdout + "`n" + $result.Stderr
    if ($result.TimedOut) {
        Write-Host $output
        throw 'Godot の起動確認が制限時間を超えました。'
    }
    if ($result.ExitCode -ne 0) {
        Write-Host $output
        throw "Godot の起動確認が終了コード $($result.ExitCode) で終わりました。"
    }
    if ($output -match '(?m)^\s*(SCRIPT ERROR|ERROR):') {
        Write-Host $output
        throw 'Godot の出力にエラー行があります。'
    }
    if ($output -notmatch 'KADOCALCIO_BOOTSTRAP_READY') {
        Write-Host $output
        throw 'Godot の起動確認の完了印（KADOCALCIO_BOOTSTRAP_READY）がありません。'
    }
}

# ここから実際の処理です。失敗は日本語の理由を出して exit 1 で終わります。
try {
    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $godotDir = Join-Path $root 'godot'
    $version = Get-GodotVersion -ProjectRoot $root
    # 取得と取り込みだけを排他で囲み、ゲーム本体の実行中は握りません
    $lock = Enter-GodotStartLock -ProjectRoot $root
    try {
        $engine = Resolve-GodotEngine -ProjectRoot $root -Version $version
        [void](Assert-GodotVersion -Engine $engine -Version $version)
        Invoke-GodotImportIfNeeded -Engine $engine -ProjectRoot $root
    }
    finally {
        Exit-GodotStartLock -Lock $lock
    }

    if ($Check) {
        Invoke-GodotSmokeCheck -Engine $engine -GodotDir $godotDir
        Write-Host 'START CHECK PASS'
        exit 0
    }

    # 通常起動は、ゲームの終了コードをそのまま返します
    & $engine --path $godotDir
    exit $LASTEXITCODE
}
catch {
    Write-Host ('ゲームを起動できませんでした: ' + $_.Exception.Message)
    exit 1
}
