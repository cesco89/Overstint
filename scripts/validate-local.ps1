Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
$Errors = New-Object System.Collections.Generic.List[string]

$RequiredFiles = @(
    ".gitignore",
    "project.yml",
    ".github/workflows/ci-test.yml",
    ".github/workflows/build-ipa.yml",
    "Resources/Localizable.xcstrings",
    "Resources/InfoPlist.xcstrings",
    "Resources/Assets.xcassets/Contents.json"
)

$RequiredInfoPlistKeys = @(
    "CFBundleDisplayName",
    "NSCameraUsageDescription",
    "NSPhotoLibraryUsageDescription",
    "NSPhotoLibraryAddUsageDescription"
)

$RequiredProjectYmlSnippets = @(
    "com.local.overstint",
    'iOS: "26.0"',
    'SWIFT_VERSION: "6.0"',
    "SWIFT_STRICT_CONCURRENCY: complete",
    "Overstint",
    "OverstintTests",
    "Sources",
    "Resources",
    "Tests"
)

$PlaceholderRegex = [regex]'%(?:(\d+)\$)?(lld|ld|d|u|f|\.\d+f|@)'

function Strip-SwiftCommentsAndStrings {
    param([string]$Source)

    $sb = New-Object System.Text.StringBuilder ($Source.Length)
    $i = 0
    $n = $Source.Length
    $blockDepth = 0
    $inLineComment = $false
    $inString = $false

    while ($i -lt $n) {
        $ch = $Source[$i]
        $nxt = if (($i + 1) -lt $n) { $Source[$i + 1] } else { [char]0 }

        if ($inLineComment) {
            if ($ch -eq "`n") {
                $inLineComment = $false
                [void]$sb.Append("`n")
            } else {
                [void]$sb.Append(" ")
            }
            $i++
            continue
        }

        if ($blockDepth -gt 0) {
            if ($ch -eq "/" -and $nxt -eq "*") {
                $blockDepth++
                [void]$sb.Append("  ")
                $i += 2
            } elseif ($ch -eq "*" -and $nxt -eq "/") {
                $blockDepth--
                [void]$sb.Append("  ")
                $i += 2
            } elseif ($ch -eq "`n") {
                [void]$sb.Append("`n")
                $i++
            } else {
                [void]$sb.Append(" ")
                $i++
            }
            continue
        }

        if ($inString) {
            if ($ch -eq "\") {
                [void]$sb.Append("  ")
                $i += 2
            } elseif ($ch -eq '"') {
                $inString = $false
                [void]$sb.Append(" ")
                $i++
            } elseif ($ch -eq "`n") {
                $inString = $false
                [void]$sb.Append("`n")
                $i++
            } else {
                [void]$sb.Append(" ")
                $i++
            }
            continue
        }

        if ($ch -eq "/" -and $nxt -eq "/") {
            $inLineComment = $true
            [void]$sb.Append("  ")
            $i += 2
            continue
        }

        if ($ch -eq "/" -and $nxt -eq "*") {
            $blockDepth = 1
            [void]$sb.Append("  ")
            $i += 2
            continue
        }

        if ($ch -eq '"') {
            $inString = $true
            [void]$sb.Append(" ")
            $i++
            continue
        }

        [void]$sb.Append($ch)
        $i++
    }

    return $sb.ToString()
}

function Get-Placeholders {
    param([string]$Value)

    # Specifiers without an explicit position consume arguments in order of appearance,
    # so '%@ %lld' and '%lld %@' are different layouts. Explicit positions ('%1$@') may
    # be reordered freely by a translation.
    $cleaned = $Value.Replace("%%", "")
    $regexMatches = $PlaceholderRegex.Matches($cleaned)
    $list = New-Object System.Collections.Generic.List[string]
    $implicitPosition = 0
    foreach ($m in $regexMatches) {
        if ($m.Groups[1].Success) {
            $position = [int]$m.Groups[1].Value
        } else {
            $implicitPosition += 1
            $position = $implicitPosition
        }
        [void]$list.Add(("{0:D3}:%{1}" -f $position, $m.Groups[2].Value))
    }
    $list.Sort()
    return ($list -join "|")
}

function Extract-LocalizationVariants {
    param(
        [string]$CatalogName,
        [string]$Key,
        [string]$Lang,
        $LocObj
    )

    $variants = @{}
    if ($null -eq $LocObj) {
        [void]$Errors.Add("${CatalogName}: '$Key' [$Lang] must be a JSON object")
        return $variants
    }

    $propNames = @($LocObj.PSObject.Properties | ForEach-Object { $_.Name })

    if ($propNames -contains "stringUnit") {
        $su = $LocObj.stringUnit
        if ($null -eq $su) {
            [void]$Errors.Add("${CatalogName}: '$Key' [$Lang].stringUnit must be an object")
            return $variants
        }
        $state = $su.state
        $val = $su.value
        if ($state -ne "translated") {
            [void]$Errors.Add("${CatalogName}: '$Key' [$Lang] has state='$state', expected 'translated'")
        }
        if (-not ($val -is [string]) -or [string]::IsNullOrWhiteSpace($val)) {
            [void]$Errors.Add("${CatalogName}: '$Key' [$Lang] has empty or non-string value")
        } else {
            $variants["single"] = $val
        }
        return $variants
    }

    if (($propNames -contains "variations") -and ($null -ne $LocObj.variations)) {
        $varProps = @($LocObj.variations.PSObject.Properties | ForEach-Object { $_.Name })
        if (($varProps -contains "plural") -and ($null -ne $LocObj.variations.plural)) {
            $pluralProps = @($LocObj.variations.plural.PSObject.Properties)
            if ($pluralProps.Count -eq 0) {
                [void]$Errors.Add("${CatalogName}: '$Key' [$Lang].variations.plural is empty")
                return $variants
            }
            foreach ($p in $pluralProps) {
                $cat = $p.Name
                $catObj = $p.Value
                if ($null -eq $catObj -or $null -eq $catObj.stringUnit) {
                    [void]$Errors.Add("${CatalogName}: '$Key' [$Lang].variations.plural.$cat missing stringUnit")
                    continue
                }
                $su = $catObj.stringUnit
                if ($su.state -ne "translated") {
                    [void]$Errors.Add("${CatalogName}: '$Key' [$Lang].$cat has state='$($su.state)', expected 'translated'")
                }
                if (-not ($su.value -is [string]) -or [string]::IsNullOrWhiteSpace($su.value)) {
                    [void]$Errors.Add("${CatalogName}: '$Key' [$Lang].$cat has empty or non-string value")
                } else {
                    $variants["plural.$cat"] = $su.value
                }
            }
            return $variants
        }
    }

    [void]$Errors.Add("${CatalogName}: '$Key' [$Lang] missing stringUnit or variations.plural")
    return $variants
}

function Validate-Xcstrings {
    param(
        [string]$RelPath,
        [string[]]$RequiredKeys = @()
    )

    $fullPath = Join-Path $Root $RelPath
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        return 0
    }

    try {
        $raw = [System.IO.File]::ReadAllText($fullPath, [System.Text.Encoding]::UTF8)
        $data = $raw | ConvertFrom-Json
    } catch {
        [void]$Errors.Add("${RelPath}: invalid JSON ($($_.Exception.Message))")
        return 0
    }

    if ($data.version -ne "1.0") {
        [void]$Errors.Add("${RelPath}: version must be '1.0', got '$($data.version)'")
    }
    if ($data.sourceLanguage -ne "en") {
        [void]$Errors.Add("${RelPath}: sourceLanguage must be 'en', got '$($data.sourceLanguage)'")
    }

    if ($null -eq $data.strings) {
        [void]$Errors.Add("${RelPath}: 'strings' must be a non-empty object")
        return 0
    }

    $stringProps = @($data.strings.PSObject.Properties)
    if ($stringProps.Count -eq 0) {
        [void]$Errors.Add("${RelPath}: 'strings' must be a non-empty object")
        return 0
    }

    $keySet = @{}
    foreach ($p in $stringProps) {
        $keySet[$p.Name] = $true
    }

    foreach ($reqKey in $RequiredKeys) {
        if (-not $keySet.ContainsKey($reqKey)) {
            [void]$Errors.Add("${RelPath}: missing required key '$reqKey'")
        }
    }

    foreach ($p in $stringProps) {
        $key = $p.Name
        $entry = $p.Value
        if ($null -eq $entry -or $null -eq $entry.localizations) {
            [void]$Errors.Add("${RelPath}: key '$key' missing 'localizations' object")
            continue
        }

        $locProps = @($entry.localizations.PSObject.Properties | ForEach-Object { $_.Name })
        $hasEn = $locProps -contains "en"
        $hasIt = $locProps -contains "it"

        if (-not $hasEn) {
            [void]$Errors.Add("${RelPath}: key '$key' missing 'en' localization")
        }
        if (-not $hasIt) {
            [void]$Errors.Add("${RelPath}: key '$key' missing 'it' localization")
        }
        if (-not ($hasEn -and $hasIt)) {
            continue
        }

        $enVariants = Extract-LocalizationVariants -CatalogName $RelPath -Key $key -Lang "en" -LocObj $entry.localizations.en
        $itVariants = Extract-LocalizationVariants -CatalogName $RelPath -Key $key -Lang "it" -LocObj $entry.localizations.it

        if ($enVariants.Count -gt 0 -and $itVariants.Count -gt 0) {
            $enKeys = @($enVariants.Keys | Sort-Object)
            $itKeys = @($itVariants.Keys | Sort-Object)
            if (($enKeys -join ",") -ne ($itKeys -join ",")) {
                if (($enKeys -contains "single") -or ($itKeys -contains "single")) {
                    [void]$Errors.Add("${RelPath}: key '$key' mixes stringUnit and plural forms between en and it")
                } else {
                    $common = @($enKeys | Where-Object { $itKeys -contains $_ })
                    if ($common.Count -eq 0) {
                        [void]$Errors.Add("${RelPath}: key '$key' has incompatible plural categories between en and it")
                    }
                    foreach ($variant in $common) {
                        $enPh = Get-Placeholders -Value $enVariants[$variant]
                        $itPh = Get-Placeholders -Value $itVariants[$variant]
                        if ($enPh -ne $itPh) {
                            [void]$Errors.Add("${RelPath}: key '$key' ($variant) format specifier mismatch: en=[$enPh] vs it=[$itPh]")
                        }
                    }
                }
            } else {
                foreach ($variant in $enKeys) {
                    $enPh = Get-Placeholders -Value $enVariants[$variant]
                    $itPh = Get-Placeholders -Value $itVariants[$variant]
                    if ($enPh -ne $itPh) {
                        [void]$Errors.Add("${RelPath}: key '$key' ($variant) format specifier mismatch: en=[$enPh] vs it=[$itPh]")
                    }
                }
            }
        }
    }

    return $stringProps.Count
}

# 1. Check required files exist
foreach ($rel in $RequiredFiles) {
    $full = Join-Path $Root $rel
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        [void]$Errors.Add("Missing required file: $rel")
    }
}

# 2. Validate project.yml and .github/workflows/*.yml
$yamlTargets = New-Object System.Collections.Generic.List[string]
$projectYmlPath = Join-Path $Root "project.yml"
if (Test-Path -LiteralPath $projectYmlPath -PathType Leaf) {
    [void]$yamlTargets.Add($projectYmlPath)
}
$workflowsDir = Join-Path $Root ".github/workflows"
if (Test-Path -LiteralPath $workflowsDir -PathType Container) {
    Get-ChildItem -LiteralPath $workflowsDir -Filter *.yml -File | ForEach-Object { [void]$yamlTargets.Add($_.FullName) }
    Get-ChildItem -LiteralPath $workflowsDir -Filter *.yaml -File | ForEach-Object { [void]$yamlTargets.Add($_.FullName) }
}

foreach ($yamlPath in $yamlTargets) {
    $rel = $yamlPath.Substring($Root.Length + 1).Replace("\", "/")
    $lines = [System.IO.File]::ReadAllLines($yamlPath, [System.Text.Encoding]::UTF8)
    for ($idx = 0; $idx -lt $lines.Length; $idx++) {
        if ($lines[$idx].Contains("`t")) {
            [void]$Errors.Add("${rel}:$($idx + 1): contains forbidden tab character")
        }
    }

    if ($rel -eq "project.yml") {
        $text = [System.IO.File]::ReadAllText($yamlPath, [System.Text.Encoding]::UTF8)
        foreach ($snippet in $RequiredProjectYmlSnippets) {
            if (-not $text.Contains($snippet)) {
                [void]$Errors.Add("project.yml: missing required declaration '$snippet'")
            }
        }
        if ($text.Contains("ImageCreator")) {
            [void]$Errors.Add("project.yml: forbidden reference to 'ImageCreator'")
        }
        if ($text -match '\bapp-extension\b') {
            [void]$Errors.Add("project.yml: forbidden 'app-extension' target type")
        }
    }
}

# 3. Validate .gitignore ignores *.xcodeproj
$gitignorePath = Join-Path $Root ".gitignore"
if (Test-Path -LiteralPath $gitignorePath -PathType Leaf) {
    $gitRules = [System.IO.File]::ReadAllLines($gitignorePath, [System.Text.Encoding]::UTF8) |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith("#") } |
        ForEach-Object { $_.TrimEnd("/") }
    if (-not ($gitRules -contains "*.xcodeproj")) {
        [void]$Errors.Add(".gitignore: must ignore '*.xcodeproj'")
    }
}

# 4. Validate String Catalogs
$localizableCount = Validate-Xcstrings -RelPath "Resources/Localizable.xcstrings"
$infoPlistCount = Validate-Xcstrings -RelPath "Resources/InfoPlist.xcstrings" -RequiredKeys $RequiredInfoPlistKeys

# 5. Source code guardrail scan across Sources/
$sourcesDir = Join-Path $Root "Sources"
$swiftFiles = @()
if (Test-Path -LiteralPath $sourcesDir -PathType Container) {
    $swiftFiles = @(Get-ChildItem -LiteralPath $sourcesDir -Filter *.swift -Recurse -File)
}

$strippedByFile = @{}
$modelNames = New-Object System.Collections.Generic.HashSet[string]
$modelHeaderRegex = [regex]::new('@Model\b([^{]*)\{', [System.Text.RegularExpressions.RegexOptions]::Singleline)
$modelClassRegex = [regex]::new('@Model\b[^{}]*?\bclass\s+([A-Za-z_]\w*)', [System.Text.RegularExpressions.RegexOptions]::Singleline)

foreach ($file in $swiftFiles) {
    $raw = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8)
    $stripped = Strip-SwiftCommentsAndStrings -Source $raw
    $strippedByFile[$file.FullName] = $stripped
    $rel = $file.FullName.Substring($Root.Length + 1).Replace("\", "/")

    if ($stripped -match '\bImageCreator\b') {
        [void]$Errors.Add("${rel}: forbidden usage of 'ImageCreator' (SPEC/ADR-004)")
    }

    foreach ($m in $modelHeaderRegex.Matches($stripped)) {
        if ($m.Groups[1].Value -match '@unchecked\s+Sendable') {
            [void]$Errors.Add("${rel}: @Model class must not conform to '@unchecked Sendable'")
        }
    }

    foreach ($m in $modelClassRegex.Matches($stripped)) {
        [void]$modelNames.Add($m.Groups[1].Value)
    }
}

if ($modelNames.Count -gt 0) {
    $escapedNames = @($modelNames | Sort-Object | ForEach-Object { [regex]::Escape($_) }) -join "|"
    $extRegex = [regex]::new("\bextension\s+(?:$escapedNames)\b([^{]*)\{", [System.Text.RegularExpressions.RegexOptions]::Singleline)
    foreach ($file in $swiftFiles) {
        $stripped = $strippedByFile[$file.FullName]
        $rel = $file.FullName.Substring($Root.Length + 1).Replace("\", "/")
        foreach ($m in $extRegex.Matches($stripped)) {
            if ($m.Groups[1].Value -match '@unchecked\s+Sendable') {
                [void]$Errors.Add("${rel}: extension on @Model class must not conform to '@unchecked Sendable'")
            }
        }
    }
}

# 6. Static L10n key coverage, dead scaffold guard, %lld safety
function Strip-SwiftCommentsOnly {
    param([string]$Source)
    $sb = New-Object System.Text.StringBuilder ($Source.Length)
    $i = 0; $n = $Source.Length; $blockDepth = 0
    $inLine = $false; $inStr = $false
    while ($i -lt $n) {
        $ch = $Source[$i]
        $nxt = if (($i + 1) -lt $n) { $Source[$i + 1] } else { [char]0 }
        if ($inLine) {
            if ($ch -eq "`n") { $inLine = $false; [void]$sb.Append("`n") } else { [void]$sb.Append(" ") }
            $i++; continue
        }
        if ($blockDepth -gt 0) {
            if ($ch -eq "/" -and $nxt -eq "*") { $blockDepth++; [void]$sb.Append("  "); $i += 2 }
            elseif ($ch -eq "*" -and $nxt -eq "/") { $blockDepth--; [void]$sb.Append("  "); $i += 2 }
            elseif ($ch -eq "`n") { [void]$sb.Append("`n"); $i++ }
            else { [void]$sb.Append(" "); $i++ }
            continue
        }
        if ($inStr) {
            if ($ch -eq "\") { [void]$sb.Append($ch); if (($i + 1) -lt $n) { [void]$sb.Append($nxt) }; $i += 2; continue }
            if ($ch -eq '"' -or $ch -eq "`n") { $inStr = $false }
            [void]$sb.Append($ch); $i++; continue
        }
        if ($ch -eq "/" -and $nxt -eq "/") { $inLine = $true; [void]$sb.Append("  "); $i += 2; continue }
        if ($ch -eq "/" -and $nxt -eq "*") { $blockDepth = 1; [void]$sb.Append("  "); $i += 2; continue }
        if ($ch -eq '"') { $inStr = $true }
        [void]$sb.Append($ch); $i++
    }
    return $sb.ToString()
}

function Split-TopLevelArgs {
    param([string]$Text)
    $args2 = New-Object System.Collections.Generic.List[string]
    $depth = 0; $cur = New-Object System.Text.StringBuilder; $inStr = $false; $i = 0
    while ($i -lt $Text.Length) {
        $ch = $Text[$i]
        if ($inStr) {
            [void]$cur.Append($ch)
            if ($ch -eq "\" -and ($i + 1) -lt $Text.Length) { [void]$cur.Append($Text[$i + 1]); $i++ }
            elseif ($ch -eq '"') { $inStr = $false }
        } elseif ($ch -eq '"') { $inStr = $true; [void]$cur.Append($ch) }
        elseif ("([{".Contains([string]$ch)) { $depth++; [void]$cur.Append($ch) }
        elseif (")]}".Contains([string]$ch)) {
            if ($depth -eq 0) { break }
            $depth--; [void]$cur.Append($ch)
        }
        elseif ($ch -eq "," -and $depth -eq 0) { [void]$args2.Add($cur.ToString().Trim()); [void]$cur.Clear() }
        else { [void]$cur.Append($ch) }
        $i++
    }
    [void]$args2.Add($cur.ToString().Trim())
    return $args2
}

$catalogFull = Join-Path $Root "Resources/Localizable.xcstrings"
if ((Test-Path -LiteralPath $catalogFull -PathType Leaf) -and ($swiftFiles.Count -gt 0)) {
    $catalog = [System.IO.File]::ReadAllText($catalogFull, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $catKeys = @{}
    foreach ($p in $catalog.strings.PSObject.Properties) { $catKeys[$p.Name] = $p.Value }
    foreach ($k in $catKeys.Keys) {
        if ($k.StartsWith("placeholder.") -or $k.StartsWith("vehicle.track_preview.")) {
            [void]$Errors.Add("Resources/Localizable.xcstrings: forbidden dead scaffold key '$k'")
        }
    }
    $keyPatterns = @(
        [regex]'L10n\s*\.\s*(?:string|format)\s*\(\s*"([^"\n\\]+)"',
        [regex]'\bTab\s*\(\s*"([^"\n\\]+)"',
        [regex]'OverstintPillBadge\s*\([^)]*?\btitleKey\s*:\s*"([^"\n\\]+)"',
        [regex]'\b(?:labelKey|placeholderKey)\s*:\s*"([^"\n\\]+)"'
    )
    $formatRegex = [regex]'L10n\s*\.\s*format\s*\(\s*"([^"\n\\]+)"'
    $riskyRegex = [regex]'^(?:\d+|[\w.]*\.count)$'
    foreach ($file in $swiftFiles) {
        $rel = $file.FullName.Substring($Root.Length + 1).Replace("\", "/")
        $text = Strip-SwiftCommentsOnly -Source ([System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8))
        foreach ($rx in $keyPatterns) {
            foreach ($m in $rx.Matches($text)) {
                $key = $m.Groups[1].Value
                if (-not $catKeys.ContainsKey($key)) {
                    $line = ($text.Substring(0, $m.Groups[1].Index) -split "`n").Count
                    [void]$Errors.Add("${rel}:${line}: localization key '$key' missing from Localizable.xcstrings")
                }
            }
        }
        foreach ($m in $formatRegex.Matches($text)) {
            $key = $m.Groups[1].Value
            if (-not $catKeys.ContainsKey($key)) { continue }
            $enJson = $catKeys[$key].localizations.en | ConvertTo-Json -Depth 10 -Compress
            if (-not $enJson.Contains("%lld")) { continue }
            foreach ($a in (Split-TopLevelArgs -Text $text.Substring($m.Index + $m.Length))) {
                if ($riskyRegex.IsMatch($a)) {
                    $line = ($text.Substring(0, $m.Index) -split "`n").Count
                    [void]$Errors.Add("${rel}:${line}: '$key' uses %lld but passes uncast Int argument '$a' (wrap in Int64(...))")
                }
            }
        }
    }
}

Write-Host "Localizable keys: $localizableCount"
Write-Host "InfoPlist keys: $infoPlistCount"
Write-Host "Swift source files scanned: $($swiftFiles.Count)"

if ($Errors.Count -gt 0) {
    Write-Host "Validation FAILED:"
    foreach ($err in $Errors) {
        Write-Host "  - $err"
    }
    exit 1
}

Write-Host "Validation PASSED"
exit 0
