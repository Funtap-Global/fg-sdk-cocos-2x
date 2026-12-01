# wire-fgsdk-2x.ps1 -- Tu dong gan SDK vao project Android (FGSDK cho Cocos Creator 2.4).
#
# Chay SAU khi Build -> Android lan dau (da sinh proj.android-studio).
# An toan: backup .fgsdkbak truoc khi sua; idempotent (chay lai khong nhan doi);
#          pattern khong khop -> CANH BAO (khong doan bua).
#
# Duoc goi boi wire-fgsdk-2x.bat. $PSScriptRoot = ROOT project Cocos 2.4.
#
# Co build (QD12, thay define Unity) -- truyen qua bat:  wire-fgsdk-2x.bat -TestAds -KeepSdkLog
#   -TestAds     : bat FG_TEST_ADS -> moi ad unit AdMob (ca native) chay TEST ID cua Google. CHI de test.
#   -KeepSdkLog  : GIU log SDK. Mac dinh (khong truyen) = DISABLE_SDK_DEBUGGER: tat log FGSDK + verbose MAX,
#                  dung cho ban phat hanh. Debug can doc log thi chay lai voi -KeepSdkLog.
#   -NoPause     : khong dung "Enter de thoat" (chay tu script/CI).
# Moi lan chay ghi DUNG trang thai co theo tham so: khong truyen = go meta-data cu (idempotent).

param(
    [switch]$TestAds,
    [switch]$KeepSdkLog,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
$proj = $PSScriptRoot
# Goi cai bang git: repo clone vao <project>\fgsdk-native\ nen script nam ngay trong fgsdk-native\ -> project = thu muc cha.
# Cai bang FGSDK Setup / installer thi script nam o ROOT project nhu cu.
if (((Split-Path $PSScriptRoot -Leaf) -ieq "fgsdk-native") -and -not (Test-Path (Join-Path $PSScriptRoot "assets"))) {
    $proj = Split-Path $PSScriptRoot -Parent
}
$native = Join-Path $proj "fgsdk-native"
$did = New-Object System.Collections.Generic.List[string]
$warn = New-Object System.Collections.Generic.List[string]

function Info($m) { Write-Host "[wire] $m" }
function Ok($m)   { $script:did.Add($m);  Write-Host "[wire] OK  $m" -ForegroundColor Green }
function Warn($m) { $script:warn.Add($m); Write-Host "[wire] !!  $m" -ForegroundColor Yellow }
function Pause-End { if (-not $script:NoPause) { Read-Host "Enter de thoat" | Out-Null } }
function Loud($lines) {
    Write-Host "[wire] ################################################################" -ForegroundColor Red
    foreach ($l in $lines) { Write-Host "[wire] #  $l" -ForegroundColor Red }
    Write-Host "[wire] ################################################################" -ForegroundColor Red
}
function Fail($m) { Write-Host "[wire] LOI: $m" -ForegroundColor Red; Pause-End; exit 1 }

# Doc JSON UTF-8 (PS 5.1 Get-Content khong BOM doc theo ANSI -> hong chu tieng Viet trong config).
function ReadJson($p) {
    if (-not (Test-Path $p)) { return $null }
    try { return ([System.IO.File]::ReadAllText($p) | ConvertFrom-Json) } catch { return $null }
}

function BackupOnce($file) {
    $bak = "$file.fgsdkbak"
    if (-not (Test-Path $bak)) { Copy-Item $file $bak -Force }
}

# Ghi UTF-8 KHONG BOM. (PS5.1 Set-Content/Out-File -Encoding UTF8 them BOM -> Gradle/Groovy vo o line 1.)
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
function SaveNoBom($path, $content) { [System.IO.File]::WriteAllText($path, $content, $script:Utf8NoBom) }

# Mang quang cao Android theo providers.android (Phase 21) -- CUNG luat voi fgsdk-deps.gradle (Gradle quyet thu vien
# luc build; o day chi de quyet APPLICATION_ID + bao cao). Ten trim + lowercase. Thieu file / JSON hong / khong co khoi
# providers -> kem DU (QD21.1, khong de game bat ngo mat ads); co providers ma android thieu / rong -> khong mang nao.
function AdNetworks($path) {
    $full = @{ Max = $true; Admob = $true; Native = $true; Full = $true; Why = '' }
    if (-not (Test-Path $path)) { $full.Why = 'KEM DU vi khong thay assets/resources/fg_ads_config.json (chua co trong fgsdk-config?)'; return $full }
    $j = $null
    try { $j = [System.IO.File]::ReadAllText($path) | ConvertFrom-Json } catch { $j = $null }
    if ($null -eq $j) { $full.Why = 'KEM DU vi fg_ads_config.json loi JSON'; return $full }
    $pv = $null
    if ($j -is [System.Management.Automation.PSCustomObject] -and $j.PSObject.Properties['providers']) { $pv = $j.providers }
    if (-not ($pv -is [System.Management.Automation.PSCustomObject])) { $full.Why = 'KEM DU vi fg_ads_config.json khong co khoi providers'; return $full }
    $r = @{ Max = $false; Admob = $false; Native = $false; Full = $false; Why = 'khong co providers.android' }
    # Gan truc tiep (khong qua 'if' tra gia tri): pipeline se boc mang 1 phan tu thanh string, mang rong thanh $null.
    $list = $null
    if ($pv.PSObject.Properties['android']) { $list = $pv.android }
    if (-not ($list -is [array])) { return $r }
    $names = @($list | Where-Object { $_ -is [string] } | ForEach-Object { $_.Trim().ToLowerInvariant() })
    foreach ($n in $names) {
        if (@('max', 'applovin', 'applovin_max') -contains $n) { $r.Max = $true }
        if (@('admob', 'google_admob') -contains $n) { $r.Admob = $true }
        if (@('native', 'nativeadvance') -contains $n) { $r.Native = $true }
    }
    $r.Why = 'providers.android = [' + ($names -join ', ') + ']'
    return $r
}

# Che comment XML bang '#' CUNG DO DAI: chi meta-data DANG HOAT DONG duoc doc / sua (dong AdMob cu nam trong
# <!-- --> khong cuu duoc app), vi tri ky tu giu nguyen de va dung cho tren ban goc. Khong dung khoang trang: \s* truoc
# </application> se nuot ca comment -> chen the moi len TRUOC comment.
function MaskXmlComments($s) { return [regex]::Replace($s, '<!--[\s\S]*?-->', { param($m) '#' * $m.Length }) }

# Duong dan TUONG DOI tu module app toi file trong project (build/ nam trong project -> chuyen may / doi ten van dung).
function RelFromApp($appDir, $projDir, $relInProj) {
    $a = [System.IO.Path]::GetFullPath($appDir).TrimEnd('\')
    $p = [System.IO.Path]::GetFullPath($projDir).TrimEnd('\')
    if ($a.StartsWith($p + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $depth = @($a.Substring($p.Length + 1).Split('\') | Where-Object { $_ -ne '' }).Count
        return ('../' * $depth) + $relInProj
    }
    return ((Join-Path $p $relInProj) -replace '\\', '/' -replace "'", "\'")
}

# ---- 0. Kiem tra dau vao ------------------------------------------------------
if (-not (Test-Path (Join-Path $proj "assets"))) { Fail "Khong thay 'assets' -- .bat phai o ROOT project Cocos 2.4." }
if (-not (Test-Path $native)) { Fail "Khong thay 'fgsdk-native\' -- chay install-fgsdk-cocos2x.bat truoc." }

# ---- 0b. Wrapper JS (goi cai bang git: runtime\ nam trong fgsdk-native\) -> assets\Script\fgsdk ----------------
$runtimeSrc = Join-Path $native "runtime"
if (Test-Path (Join-Path $runtimeSrc "fgsdk.js")) {
    $jsDir = Join-Path $proj "assets\Script\fgsdk"
    if (-not (Test-Path $jsDir)) { New-Item -ItemType Directory -Path $jsDir -Force | Out-Null }
    foreach ($f in @("fgsdk.js", "fgsdk.d.ts")) {
        $s = Join-Path $runtimeSrc $f
        $d = Join-Path $jsDir $f
        if ((Test-Path $s) -and (-not (Test-Path $d) -or ((Get-FileHash $s).Hash -ne (Get-FileHash $d).Hash))) {
            Copy-Item $s $d -Force; Ok "$f -> assets\Script\fgsdk\"
        }
    }
}

# ---- 0c. fgsdk-config\ -> assets\resources (thay Fetch Config bang API key) -----------------------------------
# Doi tac chep NGUYEN bo file tai tu web tool vao <project>\fgsdk-config\: ten co hau to " (1)" cua trinh duyet van
# nhan, keystore_info.txt doc thang (LUON lay "Store Password"; dong "Password (raw)" KHONG mo duoc keystore).
# Cung luat voi fgsdk-native\tools\fg-local-config.js (Cocos 3.x / Flutter / iOS 2.x dung ban JS do).
$cfgDir = Join-Path $proj "fgsdk-config"
if (-not (Test-Path $cfgDir)) {
    New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
    $readme = @(
        "Chep NGUYEN bo file config tai tu web tool vao thu muc nay, roi build.",
        "",
        "Gom: fg_main_config.json, fg_ads_config.json, google-services.json, GoogleService-Info.plist,",
        "     file keystore (.keystore / .jks) + keystore_info.txt, iap_packs.json (neu co).",
        "Ten co hau to "" (1)"" do trinh duyet them van dung duoc, khong can doi ten.",
        "",
        "Moi lan build SDK tu dua cac file nay vao dung cho trong project.",
        "Doi config: chep de file moi vao day roi build lai.",
        "",
        "Thu muc chua keystore va mat khau: KHONG commit len git (SDK da them vao .gitignore).",
        ""
    ) -join "`r`n"
    [System.IO.File]::WriteAllText((Join-Path $cfgDir "README.txt"), $readme, (New-Object System.Text.UTF8Encoding($false)))
    Ok "Tao fgsdk-config\ -- chep bo file config tai tu web tool vao day roi chay lai."
}
$gi = Join-Path $proj ".gitignore"
$giText = if (Test-Path $gi) { [System.IO.File]::ReadAllText($gi) } else { "" }
if (-not (($giText -split "`r?`n") | Where-Object { $_.Trim() -in @("/fgsdk-config/", "fgsdk-config/", "/fgsdk-config", "fgsdk-config") })) {
    $eol = if ($giText.Contains("`r`n")) { "`r`n" } else { "`n" }
    $pre = if ($giText -and -not $giText.EndsWith("`n")) { $eol } else { "" }
    if ($giText) { $pre += $eol }
    [System.IO.File]::WriteAllText($gi, $giText + $pre + "# FGSDK: config + keystore + mat khau -- KHONG commit" + $eol + "/fgsdk-config/" + $eol, (New-Object System.Text.UTF8Encoding($false)))
    Ok "/fgsdk-config/ -> .gitignore"
}
# Gom file theo ten chuan (thuong, bo " (n)"); trung ten chuan thi lay file sua gan nhat.
$cfgFiles = @{}
foreach ($fi in (Get-ChildItem -Path $cfgDir -File -ErrorAction SilentlyContinue)) {
    $n = ($fi.Name.ToLowerInvariant() -replace '\s*\(\d+\)(?=\.[^.]+$)', '').Trim()
    if (-not $cfgFiles.ContainsKey($n) -or $fi.LastWriteTimeUtc -gt $cfgFiles[$n].LastWriteTimeUtc) { $cfgFiles[$n] = $fi }
}
$cfgCount = 0
$resDir = Join-Path $proj "assets\resources"
function CopyIfChanged($src, $dst, $label) {
    $dir = Split-Path $dst -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (-not (Test-Path $dst) -or ((Get-FileHash $src).Hash -ne (Get-FileHash $dst).Hash)) {
        Copy-Item $src $dst -Force; Ok "fgsdk-config\$label"
    }
}
foreach ($pair in @(
        @("fg_main_config.json", "fg_main_config.json"),
        @("fg_ads_config.json", "fg_ads_config.json"),
        @("google-services.json", "google-services.json"),
        @("googleservice-info.plist", "GoogleService-Info.plist"),
        @("iap_packs.json", "iap_packs.json"))) {
    $fi = $cfgFiles[$pair[0]]
    if ($fi) { $cfgCount++; CopyIfChanged $fi.FullName (Join-Path $resDir $pair[1]) ("{0} -> assets\resources\{1}" -f $fi.Name, $pair[1]) }
}
$ksFile = $cfgFiles.Keys | Where-Object { $_ -match '\.(keystore|jks)$' } | Select-Object -First 1
if ($ksFile) {
    $cfgCount++
    $ksInfo = $null
    if ($cfgFiles["keystore_info.txt"]) {
        $kv = @{}
        foreach ($l in [System.IO.File]::ReadAllLines($cfgFiles["keystore_info.txt"].FullName)) {
            if ($l -match '^\s*([^:]+?)\s*:\s*(.*?)\s*$') { $kv[$Matches[1].ToLowerInvariant()] = $Matches[2] }
        }
        if ($kv["alias"] -and $kv["store password"]) {
            $kp = if ($kv["key password"]) { $kv["key password"] } else { $kv["store password"] }
            $ksInfo = @{ alias = $kv["alias"]; storePassword = $kv["store password"]; keyPassword = $kp }
        }
    }
    $ksName = ($cfgFiles[$ksFile].Name -replace '\s*\(\d+\)(?=\.[^.]+$)', '')
    $ksDst = Join-Path $proj ("Config\" + $ksName)
    CopyIfChanged $cfgFiles[$ksFile].FullName $ksDst ("{0} -> Config\{1}" -f $cfgFiles[$ksFile].Name, $ksName)
    if ($ksInfo) {
        $state = [ordered]@{ keystorePath = $ksDst; alias = $ksInfo.alias; storePassword = $ksInfo.storePassword; keyPassword = $ksInfo.keyPassword }
        [System.IO.File]::WriteAllText((Join-Path $proj "Config\keystore_info.json"), ($state | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
        Info ("keystore: Config\{0} (alias {1}) -- khai trong Build panel cua Cocos (Use Debug Keystore = tat) de ky ban release." -f $ksName, $ksInfo.alias)
    } else { Warn "Co keystore nhung thieu keystore_info.txt -- khai mat khau tay trong Build panel." }
}
if ($cfgCount -eq 0) {
    Info "fgsdk-config\ chua co file config -> dung config dang co trong assets\resources\."
} elseif (-not $cfgFiles["fg_ads_config.json"]) {
    Warn "fgsdk-config\ thieu fg_ads_config.json -> game KHONG co quang cao (web tool: Main Config v4.x.x -> Save roi tai lai)."
}

# Tim proj.android-studio (sinh sau khi Build android lan dau)
$buildDir = Join-Path $proj "build"
if (-not (Test-Path $buildDir)) { Fail "Chua co thu muc 'build' -- Build -> Android lan dau truoc da." }
$projAndroid = Get-ChildItem -Path $buildDir -Recurse -Directory -Filter "proj.android-studio" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $projAndroid) { Fail "Khong thay 'proj.android-studio' trong build\ -- Build -> Android lan dau truoc da." }
$projAndroid = $projAndroid.FullName
Info "proj.android-studio: $projAndroid"

# Module app = thu muc chua build.gradle co 'com.android.application'
$appGradle = Get-ChildItem -Path $projAndroid -Recurse -File -Filter "build.gradle" -ErrorAction SilentlyContinue |
    Where-Object { (Get-Content $_.FullName -Raw) -match "com\.android\.application" } | Select-Object -First 1
if (-not $appGradle) { Fail "Khong tim thay app build.gradle (com.android.application) trong proj.android-studio." }
$appDir = Split-Path $appGradle.FullName -Parent
Info "app module: $appDir"

# AppActivity.java
$appActivity = Get-ChildItem -Path $appDir -Recurse -File -Filter "AppActivity.java" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $appActivity) { Warn "Khong thay AppActivity.java -- se bo qua buoc goi install()." }

# Manifest app
$manifest = Get-ChildItem -Path $appDir -Recurse -File -Filter "AndroidManifest.xml" -ErrorAction SilentlyContinue |
    Where-Object { (Get-Content $_.FullName -Raw) -match "<application" } | Select-Object -First 1

# Mang quang cao (Phase 21): Gradle doc providers.android luc build (fgsdk-deps.gradle) -- o day tinh CUNG luat de
# quyet APPLICATION_ID va bao cao 1 dong.
$cfgPath = Join-Path $proj "assets\resources\fg_main_config.json"
$adsPath = Join-Path $proj "assets\resources\fg_ads_config.json"
$cfg = ReadJson $cfgPath
$adsCfg = ReadJson $adsPath
$isV2 = $cfg -and ($cfg.configVersion -eq 2)
$net = AdNetworks $adsPath

# Adapter MAX (Phase 25): danh muc = fgsdk-native\tools\fg-max-adapters.json (= ban ghim Unity, chep ca vao app\ cho Gradle);
# game chon o fgsdk-modules\max-adapters.json {"adapters": [id...]} (FGSDK Setup, muc Adapter MAX). Gradle (fgsdk-deps.gradle) chon
# thu vien moi lan build; o day chi de bao cao + luat APPLICATION_ID: adapter gma (google / googleadmanager) keo GMA theo.
# Adapter chi vao app khi providers.android co max; co adapter ma khong max -> canh bao, bo qua.
$adSelPath = Join-Path $proj "fgsdk-modules\max-adapters.json"
$adCatPath = Join-Path $native "tools\fg-max-adapters.json"
$adapters = New-Object System.Collections.Generic.List[object]
$adUnknown = New-Object System.Collections.Generic.List[string]
if (Test-Path $adSelPath) {
    $adSel = ReadJson $adSelPath
    $adCat = ReadJson $adCatPath
    if (-not $adSel -or -not $adSel.PSObject.Properties['adapters'] -or -not ($adSel.adapters -is [array])) {
        Warn "fgsdk-modules\max-adapters.json loi JSON hoac khong co mang adapters -> khong kem adapter MAX nao."
    } elseif (-not $adCat) {
        Warn "Khong doc duoc fgsdk-native\tools\fg-max-adapters.json -> khong kem adapter MAX nao. Cai lai SDK."
    } else {
        $adWant = @($adSel.adapters | Where-Object { $_ -is [string] } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
        foreach ($a in @($adCat.adapters)) { if ($adWant -contains $a.id) { $adapters.Add($a) } }
        foreach ($w in $adWant) {
            if (-not (@($adCat.adapters) | Where-Object { $_.id -eq $w }) -and -not $adUnknown.Contains($w)) { $adUnknown.Add($w) }
        }
    }
}
$adIds = (@($adapters | ForEach-Object { $_.id }) -join ', ')
$adUsed = $net.Max -and ($adapters.Count -gt 0)
$adGma = $adUsed -and (@($adapters | Where-Object { $_.gma -eq $true }).Count -gt 0)
if ($adUnknown.Count -gt 0) { Warn ("Adapter MAX: bo id la " + ($adUnknown -join ', ')) }
if ($adapters.Count -gt 0 -and -not $net.Max) {
    Warn "Co adapter MAX ($adIds) nhung providers.android khong co max -> bo qua adapter."
} elseif ($adUsed) {
    Info ("Adapter MAX Android: " + (@($adapters | ForEach-Object { $_.id + ' ' + (($_.android -split ':')[2] -replace '[\[\]]', '') }) -join ', '))
}
$gma = $net.Admob -or $net.Native -or $adGma
$netList = @()
if ($net.Max) { $netList += 'MAX' }
if ($net.Admob) { $netList += 'AdMob' }
if ($net.Native) { $netList += 'native' }
$netText = if ($netList.Count -gt 0) { $netList -join ' + ' } else { 'khong co (chi loi SDK)' }
if ($net.Full) {
    Loud @("$($net.Why) -> ban build Android kem DU AppLovin MAX + Google Mobile Ads + native.",
        "App nang hon va phai khai SDK quang cao tren Play. Chep fg_ads_config.json vao fgsdk-config roi chay lai wire de chi kem mang can dung.")
    Warn ("Kem DU MAX + AdMob + native vi " + $net.Why.Substring('KEM DU vi '.Length) + ". Chep fg_ads_config.json vao fgsdk-config roi chay lai wire de chi kem mang can dung.")
}
Info "Mang quang cao Android: $netText -- $($net.Why)"

# AdMob app id (QD21.8, luat chung 3 engine = admobAppIdPlan ban 3.x). 4.1.0: fg_ads_config.json admobAppId.android;
# chua co file ads ma main la v1 -> google_admob_app_id (QD2).
#   - config co id -> LUON ghi (UMP luon kem cung doc de lay form consent)
#   - config thieu id + kem GMA: chi thay gia tri FGSDK tu ghi (trong / id thu / placeholder cu) bang id THU cua Google +
#     canh bao to (GMA 25 crash ngay luc mo neu thieu); gia tri game tu dat -- id that, bien manifestPlaceholders ${...},
#     chuoi khac -- GIU + canh bao (de = mat doanh thu AdMob im lang; gia tri sai thi fgsdk-deps.gradle chan build)
#   - config thieu id + khong GMA: gia tri = id thu (lan wire truoc ghi) -> GO; gia tri khac -> de nguyen
# Chi tinh meta-data ngoai comment XML (MaskXmlComments).
$TestAdmobAppId = 'ca-app-pub-3940256099942544~3347511713'
$OldPlaceholderId = 'ca-app-pub-0000000000000000~0000000000'   # ban wire cu ghi khi config thieu id -- khong phai id that
$reAdmob = '(<meta-data\s+android:name="com\.google\.android\.gms\.ads\.APPLICATION_ID"\s+android:value=")([^"]*)(")'
$id = $null
if ($adsCfg -and $adsCfg.admobAppId) { $id = "$($adsCfg.admobAppId.android)".Trim() }
if (-not $id -and $cfg -and -not $isV2 -and $cfg.android -and $cfg.android.main_ads_config) {
    $id = "$($cfg.android.main_ads_config.google_admob_app_id)".Trim()
}
$curAppId = ''
if ($manifest) {
    $mPre = [regex]::Match((MaskXmlComments ([System.IO.File]::ReadAllText($manifest.FullName))), $reAdmob)
    if ($mPre.Success) { $curAppId = $mPre.Groups[2].Value.Trim() }
}
$admobId = $null          # gia tri se ghi vao manifest (null = khong ghi)
$appIdAction = 'none'     # set | keep | remove | none
if ($id) { $admobId = $id; $appIdAction = 'set' }
elseif ($gma) {
    if ($curAppId -and $curAppId -ne $TestAdmobAppId -and $curAppId -ne $OldPlaceholderId) {
        $admobId = $curAppId; $appIdAction = 'keep'
        if ($curAppId -match '^ca-app-pub-\d+~\d+$') {
            Warn "Config khong co admobAppId.android -- giu APPLICATION_ID dang co $curAppId (kem GMA nen bat buoc co id)."
        } elseif ($curAppId -match '\$[({]') {
            Warn ("Config khong co admobAppId.android -- giu APPLICATION_ID = $curAppId" + ' (bien build, Gradle thay luc build nen wire khong de). Bien do phai ra AdMob app id that, khong thi app crash luc mo.')
        } else {
            Loud @("Config khong co admobAppId.android va APPLICATION_ID dang la `"$curAppId`"",
                "-- khong phai AdMob app id (ca-app-pub-...~...). Wire khong de gia tri game tu dat,",
                "nhung kem GMA ma id sai la app crash ngay luc mo (fgsdk-deps.gradle se chan build).")
            Warn "APPLICATION_ID = `"$curAppId`" khong phai AdMob app id -> sua tay, hoac dien app id tren web tool, fetch lai roi chay lai wire."
        }
    } else {
        $admobId = $TestAdmobAppId; $appIdAction = 'set'
        Loud @("Kem GMA (AdMob/native) nhung config khong co admobAppId.android -> APPLICATION_ID = app id THU",
            "cua Google $TestAdmobAppId (thieu la app crash ngay luc mo). Ads AdMob that se KHONG chay.",
            "Dien app id tren web tool, fetch lai roi chay lai wire truoc khi phat hanh.")
        Warn "Kem GMA (AdMob/native) nhung config khong co admobAppId.android -> ghi APPLICATION_ID THU cua Google $TestAdmobAppId. Lay app id that tren web tool, fetch lai roi chay lai wire."
    }
} elseif ($curAppId -eq $TestAdmobAppId) { $appIdAction = 'remove' }
if ((Test-Path $cfgPath) -and -not $cfg) { Warn "fg_main_config.json loi JSON -- kiem tra lai file." }
if ((Test-Path $adsPath) -and -not $adsCfg) { Warn "fg_ads_config.json loi JSON -- SDK se KHONG co ads." }
if ($admobId) { Info "AdMob APPLICATION_ID: $admobId" }
else { Info "AdMob APPLICATION_ID: khong ghi (khong kem GMA, config khong co admobAppId.android)" }

# Co build QD12 -- meta-data com.funtap.global.sdk.* trong manifest app (thieu key = false).
$flagTestAds = [bool]$TestAds
$flagNoLog = -not [bool]$KeepSdkLog
Info ("Co build: FG_TEST_ADS=" + $(if ($flagTestAds) { "ON" } else { "off" }) + ", DISABLE_SDK_DEBUGGER=" + $(if ($flagNoLog) { "ON (tat log)" } else { "off (giu log)" }))
if ($flagTestAds) {
    Write-Host "[wire] ################################################################" -ForegroundColor Red
    Write-Host "[wire] #  FG_TEST_ADS = ON -- moi ad unit AdMob (ca native) la TEST ID cua Google." -ForegroundColor Red
    Write-Host "[wire] #  App id + MAX giu nguyen. Chay lai KHONG co -TestAds truoc khi build phat hanh." -ForegroundColor Red
    Write-Host "[wire] ################################################################" -ForegroundColor Red
}

# ---- 1. Copy glue + AAR + deps ------------------------------------------------
$glueDstDir = Join-Path $appDir "src\com\funtap\global\sdk\bridge\cocos2x"
New-Item -ItemType Directory -Force $glueDstDir | Out-Null
Copy-Item (Join-Path $native "android\FGBridge2x.kt") (Join-Path $glueDstDir "FGBridge2x.kt") -Force
Ok "Copy FGBridge2x.kt -> app\src\...\bridge\cocos2x\"

$libsDir = Join-Path $appDir "libs"
New-Item -ItemType Directory -Force $libsDir | Out-Null
Copy-Item (Join-Path $native "android\libs\fgsdk-release.aar") (Join-Path $libsDir "fgsdk-release.aar") -Force
Ok "Copy fgsdk-release.aar -> app\libs\"

# AAR native ads fgnative (QD9): file RIENG, KHONG di kem goi SDK (Phase 24) -- game cai Native Advance bang FGSDK Setup
# vao <project>\fgsdk-modules\native-advance\ (AAR + native-advance.json). fgsdk chi compileOnly voi no -> app phai mang vao.
# CHI chep khi providers.android co native VA da cai; con lai GO ban lan truoc chep (ca AAR goi SDK doi truoc): fileTree(libs,
# *.aar) cua game nao do van vo no vao thi AAPT2 vo (layout cua no dung constraintlayout, khong kem khi khong native). Block
# FGSDK auto-wire cung loai no khoi fileTree -- fgsdk-deps.gradle tu them dung 1 lan.
$naDir = Join-Path $proj "fgsdk-modules\native-advance"
$fgnativeSrc = Join-Path $naDir "fgnative-lib-release.aar"
$fgnativeDst = Join-Path $libsDir "fgnative-lib-release.aar"
$naInstalled = Test-Path $fgnativeSrc
$naVersion = ''
$naJson = ReadJson (Join-Path $naDir "native-advance.json")
if ($naJson -and $naJson.PSObject.Properties['version']) { $naVersion = "$($naJson.version)".Trim() }
if (-not $naVersion) { $naVersion = 'khong ro version' }
if ($net.Native -and $naInstalled) {
    Copy-Item $fgnativeSrc $fgnativeDst -Force
    Ok "Copy Native Advance $naVersion (fgsdk-modules\native-advance) -> app\libs\fgnative-lib-release.aar"
} else {
    if ($net.Native) {
        # Runtime SDK tu tat native khi thieu AAR -> van gan tiep, chi canh bao.
        $naMsg = 'Config dung native nhung project chua cai Native Advance. Mo FGSDK Setup, muc Native Advance, bam Cai.'
        Loud @($naMsg)
        Warn $naMsg
    }
    if (Test-Path $fgnativeDst) {
        Remove-Item $fgnativeDst -Force
        if ($net.Native) { Ok "Go app\libs\fgnative-lib-release.aar (chua cai Native Advance)" }
        else { Ok "Go app\libs\fgnative-lib-release.aar (providers.android khong co native)" }
    }
}

Copy-Item (Join-Path $native "android\fgsdk-deps.gradle") (Join-Path $appDir "fgsdk-deps.gradle") -Force
Ok "Copy fgsdk-deps.gradle -> app\"
# Danh muc adapter MAX canh fgsdk-deps.gradle (Gradle doc moi lan build, cung ban SDK da gan).
if (Test-Path $adCatPath) {
    Copy-Item $adCatPath (Join-Path $appDir "fg-max-adapters.json") -Force
    Ok "Copy fg-max-adapters.json -> app\"
} else {
    Warn "Khong thay fgsdk-native\tools\fg-max-adapters.json -> khong kem adapter MAX nao. Cai lai SDK."
}

# 1b. Config -> app\assets\ (GOC assets APK). Native doc qua ctx.assets.open("fg_main_config.json");
#     Cocos nhet assets/resources vao bundle game (nested) -> AssetManager KHONG thay -> phai copy ra day.
$appAssets = Join-Path $appDir "assets"
New-Item -ItemType Directory -Force $appAssets | Out-Null
$cfgCopied = $false
foreach ($n in @("fg_main_config.json", "iap_packs.json")) {
    $src = Join-Path $proj "assets\resources\$n"
    if (Test-Path $src) { Copy-Item $src (Join-Path $appAssets $n) -Force; $cfgCopied = $true }
}
if ($cfgCopied) { Ok "Copy config (fg_main_config/iap_packs) -> app\assets\ (goc APK cho AssetManager)" }
else { Warn "Khong thay fg_main_config.json trong assets/resources -> SDK se KHONG init. Chep bo file config vao fgsdk-config roi chay lai." }

# fg_ads_config.json (SDK 4.1.0) -- canh fg_main_config.json. Nguon da xoa -> GO ban cu trong app\assets:
# con sot thi SDK dung no thay vi dung ads tu main v1 (QD2) -> chay id cu.
$adsDst = Join-Path $appAssets "fg_ads_config.json"
if (Test-Path $adsPath) {
    Copy-Item $adsPath $adsDst -Force
    Ok "Copy fg_ads_config.json -> app\assets\"
} else {
    if (Test-Path $adsDst) { Remove-Item $adsDst -Force }
    if ($isV2) { Warn "Thieu assets/resources/fg_ads_config.json -> ban build KHONG co ads. Chep fg_ads_config.json vao fgsdk-config (app phai o v4 tren web tool) roi chay lai." }
    elseif ($cfg) { Info "Khong co fg_ads_config.json -> SDK dung ads tu fg_main_config v1 (QD2). Nen bat v4 tren web tool roi fetch lai." }
}
if ($cfg -and -not $isV2) { Warn "fg_main_config.json la config v1 (SDK 3.2.6) -- SDK van doc duoc, nhung nen bat v4 tren web tool roi fetch lai." }

# google-services.json: tim theo thu tu ROOT -> assets/resources (noi fetch-config ghi) -> app
$hasFirebase = $false
$gsvcSrc = $null
$gsvcCandidates = @(
    (Join-Path $proj "google-services.json"),
    (Join-Path $proj "assets\resources\google-services.json"),
    (Join-Path $appDir "google-services.json")
)
foreach ($c in $gsvcCandidates) { if (Test-Path $c) { $gsvcSrc = $c; break } }
if ($gsvcSrc) {
    $hasFirebase = $true
    $gsvcDst = Join-Path $appDir "google-services.json"
    if ($gsvcSrc -ne $gsvcDst) { Copy-Item $gsvcSrc $gsvcDst -Force; Ok "Copy google-services.json ($gsvcSrc) -> app\" }
    else { Info "google-services.json da o app\." }
} else {
    Warn "Khong thay google-services.json (tim: root, assets/resources, app) -> BO QUA Firebase. Chep google-services.json vao fgsdk-config roi chay lai."
}

# ---- 2. Patch app/build.gradle ------------------------------------------------
$g = $appGradle.FullName
$gc = Get-Content $g -Raw

# 2c. Block FGSDK: aar fileTree (tru fgnative) + kotlin-stdlib + duong dan config cho fgsdk-deps.gradle (chon mang
#     quang cao luc Gradle cau hinh, Phase 21). Block do wire SO HUU: chay lai thi thay ca block bang ban moi nhat.
$fgCfgRel = RelFromApp $appDir $proj 'assets/resources/fg_ads_config.json'
$naRel = RelFromApp $appDir $proj 'fgsdk-modules/native-advance'
$adRel = RelFromApp $appDir $proj 'fgsdk-modules/max-adapters.json'
$wireBlock = @(
    '// >>> FGSDK auto-wire (wire-fgsdk-2x)',
    'dependencies {',
    "    implementation fileTree(dir: 'libs', include: ['*.aar'], exclude: ['fgnative-lib-release.aar'])",
    '    implementation "org.jetbrains.kotlin:kotlin-stdlib:2.2.0"',
    '}',
    '// Mang quang cao theo providers.android cua config nay -- fgsdk-deps.gradle doc moi lan build (them fgnative khi co native)',
    "ext.fgsdkAdsConfig = '$fgCfgRel'",
    '// Native Advance cai rieng (FGSDK Setup) -- fgsdk-deps.gradle chi them AAR app/libs khi thu muc nay con AAR',
    "ext.fgsdkNativeAdvanceDir = '$naRel'",
    '// Adapter MAX game chon (FGSDK Setup) -- fgsdk-deps.gradle doc moi lan build, chi kem khi co max',
    "ext.fgsdkMaxAdapters = '$adRel'",
    'apply from: "fgsdk-deps.gradle"',
    '// <<< FGSDK'
) -join "`r`n"

if ($gc -match "FGSDK auto-wire") {
    # Ban wire truoc Phase 21 dung fileTree *.aar (fgnative luon vao APK) va chua co ext.fgsdkAdsConfig -> thay block.
    $mW = [regex]::Match($gc, '// >>> FGSDK auto-wire \(wire-fgsdk-2x\)[\s\S]*?// <<< FGSDK(?=\r?\n|$)')
    if (-not $mW.Success) {
        Warn "app/build.gradle co 'FGSDK auto-wire' nhung thieu dong '// <<< FGSDK' -- sua tay block theo fgsdk-deps.gradle"
    } elseif ($mW.Value -ne $wireBlock) {
        BackupOnce $g
        $gc = $gc.Substring(0, $mW.Index) + $wireBlock + $gc.Substring($mW.Index + $mW.Length)
        SaveNoBom $g $gc
        Ok "app/build.gradle: cap nhat block FGSDK auto-wire (fgnative theo providers, ext.fgsdkAdsConfig, ext.fgsdkNativeAdvanceDir, ext.fgsdkMaxAdapters)"
    } else {
        Info "app/build.gradle da gan SDK truoc -- bo qua."
    }
} else {
    BackupOnce $g

    # 2a. kotlin-android plugin ngay sau com.android.application
    if ($gc -notmatch "kotlin-android") {
        $gc = [regex]::Replace($gc, "(apply\s+plugin:\s*['""]com\.android\.application['""])",
            "`$1`r`napply plugin: 'kotlin-android'", 1)
    }

    # 2b. minSdk >= 24 (dang so). Neu la bien PROP_ -> xu ly o gradle.properties ben duoi.
    $gc = [regex]::Replace($gc, "minSdkVersion\s+(\d+)", {
        param($mm)
        $v = [int]$mm.Groups[1].Value
        if ($v -lt 24) { "minSdkVersion 24" } else { $mm.Value }
    })

    $gc = $gc.TrimEnd() + "`r`n`r`n" + $wireBlock + "`r`n"

    SaveNoBom $g $gc
    Ok "Patch app/build.gradle (kotlin plugin, minSdk>=24, aar, kotlin-stdlib, fgsdk-deps)"
}

# 2c-bis. Firebase apply plugin -- buoc RIENG (idempotent) de chay lai van them duoc du block chinh da co.
if ($hasFirebase) {
    $gcf = Get-Content $g -Raw
    if ($gcf -notmatch "com\.google\.gms\.google-services") {
        BackupOnce $g
        $gcf = $gcf.TrimEnd() + "`r`napply plugin: 'com.google.gms.google-services'`r`n"
        SaveNoBom $g $gcf
        Ok "app/build.gradle: apply plugin google-services"
    }
}

# 2c-ter. Dong bo JVM target Java/Kotlin = 17 (AAR build JDK17) -- tranh loi
#         "'compileJava' (1.8) and 'compileKotlin' (17) jvm target compatibility should be same".
$gcj = Get-Content $g -Raw
if ($gcj -notmatch "FGSDK jvm-target") {
    BackupOnce $g
    $jvmBlock = @"

// >>> FGSDK jvm-target (dong bo Java/Kotlin = 17 -> tranh 'jvm target compatibility')
android {
    compileOptions {
        sourceCompatibility JavaVersion.VERSION_17
        targetCompatibility JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}
// <<< FGSDK jvm-target
"@
    $gcj = $gcj.TrimEnd() + "`r`n" + $jvmBlock + "`r`n"
    SaveNoBom $g $gcj
    Ok "app/build.gradle: jvm-target 17 (Java+Kotlin)"
}

# 2c-quater. assets.srcDir 'assets' -- de app/assets (config) vao GOC assets APK cho AssetManager.
$gca = Get-Content $g -Raw
if ($gca -notmatch "FGSDK assets-srcdir") {
    BackupOnce $g
    $aBlock = "`r`n// >>> FGSDK assets-srcdir (config o goc assets APK cho ctx.assets.open)`r`nandroid { sourceSets.main.assets.srcDir 'assets' }`r`n// <<< FGSDK assets-srcdir`r`n"
    $gca = $gca.TrimEnd() + "`r`n" + $aBlock
    SaveNoBom $g $gca
    Ok "app/build.gradle: assets.srcDir 'assets'"
}

# 2c-quinque. Tat minify (R8): compileSdk 34 nhung play-services can API-35 -> R8 'Missing class';
#   + minify se rename/strip FGBridge2x (goi qua reflection). Tat cho ban SDK chay ngay.
#   (Production muon minify: bat lai + them keep rules + -dontwarn class API-35.)
$gcm = Get-Content $g -Raw
if ($gcm -match "minifyEnabled\s+true") {
    BackupOnce $g
    $gcm = $gcm -replace "minifyEnabled\s+true", "minifyEnabled false" -replace "shrinkResources\s+true", "shrinkResources false"
    SaveNoBom $g $gcm
    Ok "app/build.gradle: minifyEnabled false (tranh R8 missing-class API-35 + strip reflection)"
}

# 2c-sexies. targetSdk 36 (Google Play target API requirement) NHUNG GIU compileSdk 34.
#   AGP cho phep targetSdk > compileSdk (chi warn) -> thoa Play ma aapt2 AGP 8.0.2 van doc android-34 (khong vo android-36).
#   Ghi de sau -> thang PROP_TARGET_SDK_VERSION cua template.
$gct = Get-Content $g -Raw
if ($gct -notmatch "FGSDK target-sdk") {
    BackupOnce $g
    $tBlock = "`r`n// >>> FGSDK target-sdk (Google Play target API 36; compileSdk GIU 34 -> aapt2 AGP 8.0.2 khong vo android-36)`r`nandroid { defaultConfig { targetSdkVersion 36 } }`r`n// <<< FGSDK target-sdk`r`n"
    $gct = $gct.TrimEnd() + "`r`n" + $tBlock
    SaveNoBom $g $gct
    Ok "app/build.gradle: targetSdkVersion 36 (compileSdk giu 34)"
}

# 2d. gradle.properties: minSdk>=24, compileSdk=34 (AAR build o 34; AGP 8.0.2 aapt2 VO voi android-36),
#     bat AndroidX (SDK dung androidx.*).
$gp = Get-ChildItem -Path $projAndroid -File -Filter "gradle.properties" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($gp) {
    $gpf = $gp.FullName
    $gpc = Get-Content $gpf -Raw
    $orig = $gpc

    # minSdk >= 24
    $m = [regex]::Match($gpc, "PROP_MIN_SDK_VERSION\s*=\s*(\d+)")
    if ($m.Success -and [int]$m.Groups[1].Value -lt 24) {
        $gpc = [regex]::Replace($gpc, "PROP_MIN_SDK_VERSION\s*=\s*\d+", "PROP_MIN_SDK_VERSION=24")
    }
    # compileSdk -> 34 neu khac 34 (35/36 lam aapt2 cua AGP 8.0.2 fail 'Failed to load android.jar')
    $mc = [regex]::Match($gpc, "PROP_COMPILE_SDK_VERSION\s*=\s*(\d+)")
    if ($mc.Success -and $mc.Groups[1].Value -ne "34") {
        $gpc = [regex]::Replace($gpc, "PROP_COMPILE_SDK_VERSION\s*=\s*\d+", "PROP_COMPILE_SDK_VERSION=34")
    }
    # AndroidX (chi them neu chua bat, khong dung dong da comment)
    $add = ""
    if ($gpc -notmatch "(?m)^\s*android\.useAndroidX\s*=\s*true")   { $add += "`r`nandroid.useAndroidX=true" }
    if ($gpc -notmatch "(?m)^\s*android\.enableJetifier\s*=\s*true") { $add += "`r`nandroid.enableJetifier=true" }
    # heap 4GB cho R8/dex (mac dinh 512m -> OutOfMemoryError voi Firebase/MAX/AppsFlyer...)
    if ($gpc -notmatch "(?m)^\s*org\.gradle\.jvmargs\s*=") { $add += "`r`norg.gradle.jvmargs=-Xmx4096m -Dfile.encoding=UTF-8" }
    if ($add) { $gpc = $gpc.TrimEnd() + $add + "`r`n" }

    if ($gpc -ne $orig) {
        BackupOnce $gpf
        SaveNoBom $gpf $gpc
        Ok "gradle.properties (minSdk>=24, compileSdk=34, useAndroidX, jvmargs 4GB)"
    }
}

# 2e. local/builder.json: apiLevel android-35/36 -> android-34.
#     Cocos GHI DE PROP_COMPILE_SDK_VERSION tu apiLevel nay moi lan Build -> phai sua tan goc o day.
#     (aapt2 cua AGP 8.0.2 khong doc duoc android-36 android.jar.)
$builderJson = Join-Path $proj "local\builder.json"
if (Test-Path $builderJson) {
    $bj = [System.IO.File]::ReadAllText($builderJson)
    $bjOrig = $bj
    # apiLevel 35/36 -> 34
    if ($bj -match '"apiLevel"\s*:\s*"android-3[56](\.\d+)?"') {
        $bj = [regex]::Replace($bj, '("apiLevel"\s*:\s*")android-3[56](\.\d+)?(")', '${1}android-34${3}')
    }
    # appABIs rong -> them arm64-v8a (may 64-bit-only tu choi APK chi 32-bit: INSTALL_FAILED_NO_MATCHING_ABIS -16)
    if ($bj -match '"appABIs"\s*:\s*\[\s*\]') {
        $bj = [regex]::Replace($bj, '"appABIs"\s*:\s*\[\s*\]', '"appABIs": ["armeabi-v7a", "arm64-v8a"]')
    }
    if ($bj -ne $bjOrig) {
        BackupOnce $builderJson
        SaveNoBom $builderJson $bj
        Ok "local/builder.json (apiLevel android-34, appABIs +arm64-v8a)"
        Warn "Editor DANG CHAY se ghi de builder.json khi Build -> tick lai API Level=android-34 + arm64-v8a trong Build panel (hoac restart Cocos)."
    }
}

# ---- 3. Root build.gradle: classpath kotlin-gradle-plugin (LUON) + google-services (neu Firebase) --
$rootGradle = Join-Path $projAndroid "build.gradle"
if (Test-Path $rootGradle) {
    # Ham chen 1 dong classpath vao buildscript { dependencies { ... } } neu chua co.
    function AddClasspath($marker, $line, $label) {
        $rc = Get-Content $rootGradle -Raw
        if ($rc -match $marker) { return }
        BackupOnce $rootGradle
        $rc2 = [regex]::Replace($rc, "(buildscript\s*\{[\s\S]*?dependencies\s*\{)", "`$1`r`n        $line", 1)
        if ($rc2 -ne $rc) { SaveNoBom $rootGradle $rc2; Ok "Root build.gradle: $label" }
        else { Warn "Khong chen duoc classpath vao root build.gradle -- them tay: $line" }
    }
    # kotlin-android can plugin nay tren classpath -- BAT BUOC (SDK la Kotlin).
    AddClasspath "kotlin-gradle-plugin" 'classpath "org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0"' "classpath kotlin-gradle-plugin 2.2.0"
    if ($hasFirebase) {
        AddClasspath "com\.google\.gms:google-services" "classpath 'com.google.gms:google-services:4.4.2'" "classpath google-services 4.4.2"
    }
}

# ---- 4. Patch AppActivity.java ------------------------------------------------
if ($appActivity) {
    $ja = $appActivity.FullName
    $jc = Get-Content $ja -Raw
    if ($jc -match "FGBridge2x") {
        Info "AppActivity.java da gan SDK truoc -- bo qua."
    } else {
        BackupOnce $ja
        $installLine = "        com.funtap.global.sdk.bridge.cocos2x.FGBridge2x.install(this);"
        $newIntentMethod = @"

    @Override
    protected void onNewIntent(android.content.Intent intent) {
        super.onNewIntent(intent);
        com.funtap.global.sdk.bridge.cocos2x.FGBridge2x.onNewIntent(intent);
    }
"@
        if ($jc -match "super\.onCreate\s*\(") {
            # chen install() sau super.onCreate(...);
            $jc = [regex]::Replace($jc, "(super\.onCreate\s*\([^;]*\);)", "`$1`r`n$installLine", 1)
            # onNewIntent: neu chua co -> them method truoc dau '}' cuoi cung
            if ($jc -notmatch "onNewIntent") {
                $idx = $jc.LastIndexOf("}")
                $jc = $jc.Substring(0, $idx) + $newIntentMethod + "`r`n}" + $jc.Substring($idx + 1)
            } else {
                $jc = [regex]::Replace($jc, "(super\.onNewIntent\s*\([^;]*\);)",
                    "`$1`r`n        com.funtap.global.sdk.bridge.cocos2x.FGBridge2x.onNewIntent(intent);", 1)
            }
            SaveNoBom $ja $jc
            Ok "Patch AppActivity.java (install + onNewIntent)"
        } else {
            # khong co onCreate -> them ca onCreate + onNewIntent truoc '}' cuoi
            $methods = @"

    @Override
    protected void onCreate(android.os.Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        com.funtap.global.sdk.bridge.cocos2x.FGBridge2x.install(this);
    }

    @Override
    protected void onNewIntent(android.content.Intent intent) {
        super.onNewIntent(intent);
        com.funtap.global.sdk.bridge.cocos2x.FGBridge2x.onNewIntent(intent);
    }
"@
            $idx = $jc.LastIndexOf("}")
            $jc = $jc.Substring(0, $idx) + $methods + "`r`n}" + $jc.Substring($idx + 1)
            SaveNoBom $ja $jc
            Ok "Patch AppActivity.java (them onCreate + onNewIntent)"
        }
    }
}

# ---- 5. Merge AndroidManifest.xml ---------------------------------------------
if ($manifest) {
    $mf = $manifest.FullName
    $mc = Get-Content $mf -Raw
    BackupOnce $mf
    $changed = $false

    $perms = @(
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "com.google.android.gms.permission.AD_ID"
    )
    $toAdd = ""
    foreach ($p in $perms) {
        if ($mc -notmatch [regex]::Escape($p)) {
            $toAdd += "    <uses-permission android:name=""$p"" />`r`n"
        }
    }
    if ($toAdd -ne "") {
        # chen truoc <application
        $mc = [regex]::Replace($mc, "(\s*<application)", "`r`n$toAdd`$1", 1)
        $changed = $true
    }

    # Tim / sua meta-data APPLICATION_ID tren ban DA CHE comment (MaskXmlComments giu vi tri), cat-ghep tren ban goc.
    $mcActive = MaskXmlComments $mc
    if ($appIdAction -eq 'remove') {
        # Khong kem GMA + config khong co id: id THU do lan wire truoc ghi -> go (gia tri khac khong dung toi).
        $reLine = '\r?\n[ \t]*<meta-data\s+android:name="com\.google\.android\.gms\.ads\.APPLICATION_ID"\s+android:value="' +
            [regex]::Escape($TestAdmobAppId) + '"\s*/>'
        $mR = ([regex]$reLine).Match($mcActive)
        if ($mR.Success) {
            $mc = $mc.Substring(0, $mR.Index) + $mc.Substring($mR.Index + $mR.Length)
            $changed = $true
            Ok "AndroidManifest.xml: go APPLICATION_ID id thu $TestAdmobAppId (khong kem GMA, config khong co admobAppId.android)"
        } else {
            Warn "AndroidManifest.xml: khong go duoc APPLICATION_ID id thu (khac dang chuan) -- xoa tay neu khong dung AdMob"
        }
    } elseif ($appIdAction -ne 'set') {
        # keep (gia tri game tu dat) / none (khong GMA, khong id) -> khong dung toi meta-data.
    } elseif ($mcActive -notmatch "com\.google\.android\.gms\.ads\.APPLICATION_ID") {
        # Chua co (hoac chi co trong comment) -> chen 1 the that truoc </application> dang hoat dong.
        $meta = "        <meta-data android:name=""com.google.android.gms.ads.APPLICATION_ID"" android:value=""$admobId"" />`r`n"
        $mEnd = [regex]::Match($mcActive, '\s*</application>')
        if ($mEnd.Success) {
            $mc = $mc.Substring(0, $mEnd.Index) + "`r`n" + $meta + $mc.Substring($mEnd.Index)
            $changed = $true
        } else {
            Warn "AndroidManifest.xml: khong thay </application> -> them tay meta-data APPLICATION_ID = $admobId"
        }
    } else {
        # Da co -> cap nhat gia tri (config 4.1.0 doi nguon app id sang fg_ads_config.json).
        $mA = [regex]::Match($mcActive, $reAdmob)
        if ($mA.Success -and $mA.Groups[2].Value -ne $admobId) {
            $vg = $mA.Groups[2]
            $mc = $mc.Substring(0, $vg.Index) + $admobId + $mc.Substring($vg.Index + $vg.Length)
            $changed = $true
            Ok "AndroidManifest.xml: cap nhat AdMob APPLICATION_ID = $admobId"
        } elseif (-not $mA.Success) {
            Warn "AndroidManifest.xml: meta-data APPLICATION_ID khong dung dang chuan -> kiem tra tay gia tri = $admobId"
        }
    }

    # Co toi uu GMA -- y plugin AppLovin cua Unity 4.1.0 (AddGoogleOptimizationFlagsIfNeeded): them khi CHUA co,
    # gia tri game da dat thi giu. Danh sach = ANDROID_META_IF_MISSING trong fg-build-defaults.js (sync-sdk doi chieu).
    foreach ($om in @("com.google.android.gms.ads.flag.OPTIMIZE_INITIALIZATION", "com.google.android.gms.ads.flag.OPTIMIZE_AD_LOADING")) {
        if ($mc -match ('android:name="' + [regex]::Escape($om) + '"')) { continue }
        $omNl = if ($mc -match "`r`n") { "`r`n" } else { "`n" }
        $omLine = $omNl + '        <meta-data android:name="' + $om + '" android:value="true" />'
        $mc = [regex]::Replace($mc, '(\s*</application>)', ($omLine.Replace('$', '$$') + '$1'), 1)
        $changed = $true
        Ok "AndroidManifest.xml: + meta-data $om = true (Unity 4.1.0)"
    }

    # Co build QD12: bat = them meta-data value "true"; tat = GO dong cu. Go roi chen lai dung 1 dong
    # -> chay lai khong doi byte.
    $nl = if ($mc -match "`r`n") { "`r`n" } else { "`n" }
    foreach ($fl in @(@("FG_TEST_ADS", $flagTestAds), @("DISABLE_SDK_DEBUGGER", $flagNoLog))) {
        $key = "com.funtap.global.sdk." + $fl[0]
        # Da bat dung (value "true") -> de yen cho cu, khong xao vi tri khi chay lai.
        if ($fl[1] -and ($mc -match ('<meta-data\s+android:name="' + [regex]::Escape($key) + '"\s+android:value="true"\s*/>'))) { continue }
        $before = $mc
        $mc = [regex]::Replace($mc, '\r?\n[ \t]*<meta-data\s+android:name="' + [regex]::Escape($key) + '"[^>]*/>', '')
        if ($fl[1]) {
            $line = $nl + '        <meta-data android:name="' + $key + '" android:value="true" />'
            $mc = [regex]::Replace($mc, '(\s*</application>)', ($line.Replace('$', '$$') + '$1'), 1)
        }
        if ($mc -ne $before) { $changed = $true }
    }

    # Deeplink gl{appKey} -- y Unity FGSetupConfig.ProcessAndroidManifest: da co <data android:scheme> do
    # thi thoi; khong thi go block SDK cu (comment FGSDK_DEEPLINK + intent-filter, khi doi appKey) roi them
    # VIEW/DEFAULT/BROWSABLE vao activity chinh (activity co action MAIN).
    $appKey = $null
    if ($isV2) { $appKey = "$($cfg.app.appKey)".Trim() }
    elseif ($cfg -and $cfg.android) { $appKey = "$($cfg.android.app_key)".Trim() }
    if ($appKey) {
        $scheme = "gl$appKey"
        if ($mc -match ('android:scheme="' + [regex]::Escape($scheme) + '"')) {
            Info "Deeplink scheme '$scheme' da co trong manifest."
        } else {
            $mc = [regex]::Replace($mc, '\r?\n[ \t]*<!--\s*FGSDK_DEEPLINK[\s\S]*?-->\s*<intent-filter>[\s\S]*?</intent-filter>', '')
            $acts = [regex]::Matches($mc, '<activity\b(?:[^>]*?/>|[\s\S]*?</activity>)')
            $target = $null
            foreach ($a in $acts) { if ($a.Value -match 'android\.intent\.action\.MAIN') { $target = $a; break } }
            if (-not $target -and $acts.Count -gt 0 -and $acts[0].Value -match '</activity>$') { $target = $acts[0] }
            if ($target) {
                $cut = $target.Index + $target.Value.LastIndexOf('</activity>')
                while ($cut -gt 0 -and " `t`r`n".Contains([string]$mc[$cut - 1])) { $cut-- }
                $ind = $nl + '            '
                $blk = $ind + '<!-- FGSDK_DEEPLINK - Tu dong tao boi FGSDK. Khong sua tay! Scheme: ' + $scheme + ' -->' +
                    $ind + '<intent-filter>' +
                    $ind + '    <action android:name="android.intent.action.VIEW" />' +
                    $ind + '    <category android:name="android.intent.category.DEFAULT" />' +
                    $ind + '    <category android:name="android.intent.category.BROWSABLE" />' +
                    $ind + '    <data android:scheme="' + $scheme + '" />' +
                    $ind + '</intent-filter>'
                $mc = $mc.Substring(0, $cut) + $blk + $mc.Substring($cut)
                $changed = $true
                Ok "AndroidManifest.xml: deeplink intent-filter scheme '$scheme'"
            } else {
                Warn "AndroidManifest.xml khong co <activity> chinh -> them deeplink '$scheme' tay"
            }
        }
    } elseif ($cfg) {
        Warn "Config khong co appKey -> bo qua deeplink intent-filter gl{appKey}"
    }

    if ($changed) {
        SaveNoBom $mf $mc
        Ok "Merge AndroidManifest.xml (permission + admob meta-data + co build)"
    } else {
        Info "AndroidManifest.xml da co du permission + meta-data + co build -- bo qua."
    }
} else {
    Warn "Khong thay AndroidManifest.xml app -- merge permission/meta-data tay theo fgsdk-native\android\AndroidManifest.fragment.xml"
}

# ---- 6b. BUILD INFO (mirror Unity FGBuildInfoCollector) ------------------------
# Sinh <APP>_<ver>_ANDROID_BUILD_INFO.txt trong thu muc build-output, de nguoi soat build
# biet ban nay mang id/khoa/version third-party nao. Hong thi CANH BAO, khong chan wire.
$biJs = Join-Path $native 'tools\fg-build-info.js'
if (-not (Test-Path $biJs)) { $biJs = Join-Path $proj 'fgsdk-native\tools\fg-build-info.js' }
if (Test-Path $biJs) {
    $node = Get-Command node -ErrorAction SilentlyContinue
    if ($node) {
        try {
            $pkgVer = ''
            $pkgJson = Join-Path $native 'package.json'
            if (Test-Path $pkgJson) { $pkgVer = (Get-Content $pkgJson -Raw | ConvertFrom-Json).version }
            $label = if ($pkgVer) { "funtap-global-sdk-cocos2x $pkgVer" } else { '' }
            $biArgs = @($biJs, '--project', $proj, '--engine', 'cocos2x', '--platform', 'android', '--pkg-version', $label,
                '--test-ads', $(if ($flagTestAds) { 'on' } else { 'off' }),
                '--disable-sdk-debugger', $(if ($flagNoLog) { 'on' } else { 'off' }),
                '--fgnative', (Join-Path $libsDir 'fgnative-lib-release.aar'),
                '--app-gradle', $appGradle.FullName)
            if ($manifest) { $biArgs += @('--manifest', $manifest.FullName) }
            & node @biArgs | Write-Host
            Ok 'Sinh BUILD INFO (canh thu muc build)'
        } catch { Warn "BUILD INFO loi (bo qua): $_" }
    } else { Warn 'Khong thay node -> bo qua BUILD INFO' }
} else { Warn 'Khong thay tools\fg-build-info.js -> bo qua BUILD INFO' }

# ---- 6. Tong ket --------------------------------------------------------------
Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "[wire] XONG. Da patch:" -ForegroundColor Cyan
foreach ($d in $did) { Write-Host "   + $d" }
if ($warn.Count -gt 0) {
    Write-Host "[wire] CAN KIEM TAY:" -ForegroundColor Yellow
    foreach ($w in $warn) { Write-Host "   ! $w" }
}
Write-Host "[wire] Backup file goc: *.fgsdkbak (canh file da sua)." -ForegroundColor Cyan
Write-Host ("[wire] Co build: FG_TEST_ADS=" + $(if ($flagTestAds) { "ON" } else { "off" }) +
    " | log SDK=" + $(if ($flagNoLog) { "TAT (DISABLE_SDK_DEBUGGER)" } else { "BAT" })) -ForegroundColor Cyan
if ($flagNoLog) { Write-Host "[wire] Can doc log SDK khi debug: wire-fgsdk-2x.bat -KeepSdkLog" -ForegroundColor Cyan }
if ($flagTestAds) { Write-Host "[wire] !! FG_TEST_ADS DANG BAT -- chay lai wire-fgsdk-2x.bat (khong -TestAds) truoc khi build phat hanh." -ForegroundColor Red }
Write-Host "[wire] Quang cao Android: $netText. Doi providers.android / admobAppId: thay file trong fgsdk-config, chay lai wire-fgsdk-2x.bat roi build (thu vien quang cao Gradle tu chon lai moi lan build)." -ForegroundColor Cyan
Write-Host "[wire] Gio build APK: mo proj.android-studio bang Android Studio, hoac build tu Cocos." -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Pause-End
