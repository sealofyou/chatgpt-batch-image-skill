param(
    [string]$PromptFile,
    [string]$ManifestPath,
    [string]$OutputRoot,
    [string]$AspectRatio = '16:9',
    [string]$Style = '',
    [string[]]$OnlyIds,
    [switch]$SkipDoctor,
    [switch]$SkipExisting
)

$ErrorActionPreference = 'Stop'
$env:CI = '1'

function Test-ExactlyOneSource {
    param(
        [string]$PromptFile,
        [string]$ManifestPath
    )

    $count = 0
    if ($PromptFile) { $count += 1 }
    if ($ManifestPath) { $count += 1 }

    if ($count -ne 1) {
        throw 'Provide exactly one of -PromptFile or -ManifestPath.'
    }
}

function Get-SafeFileName {
    param([string]$Value)
    $safe = $Value -replace '[<>:"/\\|?*]', '-'
    $safe = $safe.Trim()
    if ([string]::IsNullOrWhiteSpace($safe)) {
        return 'item'
    }
    return $safe
}

function Get-DefaultOutputRoot {
    param([string]$SourcePath)

    $sourceDir = Split-Path -Parent $SourcePath
    return (Join-Path $sourceDir ('generated-' + (Get-Date -Format 'yyyy-MM-dd') + '-chatgpt'))
}

function Join-NonEmptyParts {
    param([string[]]$Parts)

    return (($Parts | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n`n").Trim()
}

function Get-FirstBulletBlock {
    param([string]$Text)

    $match = [regex]::Match($Text, '(?ms)(^- .*(?:\r?\n- .*)+)')
    if (-not $match.Success) {
        return ''
    }

    $lines = $match.Groups[1].Value -split "\r?\n" |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -like '- *' } |
        ForEach-Object { $_.Substring(2).Trim() }

    if (-not $lines) {
        return ''
    }

    return ('Requirements: ' + ($lines -join '; ') + '.')
}

function Get-H3Bodies {
    param([string]$Text)

    $matches = [regex]::Matches($Text, '(?ms)^###\s+[^\r\n]+\r?\n\r?\n(.*?)(?=^###\s+|^##\s+|\z)')
    $bodies = @()
    foreach ($match in $matches) {
        $bodies += $match.Groups[1].Value.Trim()
    }
    return $bodies
}

function Get-PromptSections {
    param([string]$Text)

    $matches = [regex]::Matches($Text, '(?ms)^##\s+([^\r\n]+)\r?\n\r?\n(.*?)(?=^##\s+|\z)')
    $sections = @()
    foreach ($match in $matches) {
        $header = $match.Groups[1].Value.Trim()
        $body = $match.Groups[2].Value.Trim()
        $idMatch = [regex]::Match($header, '([0-9]{2})')
        if (-not $idMatch.Success) {
            continue
        }

        $id = $idMatch.Groups[1].Value.PadLeft(2, '0')
        $name = $header
        $parts = $null

        if ($header.Contains('|')) {
            $parts = $header.Split('|')
        } elseif ($header.Contains([char]0xFF5C)) {
            $parts = $header.Split([char]0xFF5C)
        }

        if ($parts -and $parts.Count -gt 1) {
            $name = $parts[-1].Trim()
        }

        $sections += [pscustomobject]@{
            id = $id
            name = $name
            prompt = $body
        }
    }
    return $sections
}

function Get-BatchConfigFromPromptFile {
    param([string]$Path)

    $text = Get-Content -Path $Path -Encoding UTF8 -Raw
    $h3Bodies = Get-H3Bodies -Text $text
    $items = Get-PromptSections -Text $text

    return [pscustomobject]@{
        jobName = [IO.Path]::GetFileNameWithoutExtension($Path)
        outputRoot = ''
        aspectRatio = ''
        style = ''
        requirements = Get-FirstBulletBlock -Text $text
        basePrompt = if ($h3Bodies.Count -ge 1) { $h3Bodies[0] } else { '' }
        negativeConstraints = if ($h3Bodies.Count -ge 2) { $h3Bodies[1] } else { '' }
        items = $items
    }
}

function Get-BatchConfigFromManifest {
    param([string]$Path)

    return (Get-Content -Path $Path -Encoding UTF8 -Raw | ConvertFrom-Json)
}

function Get-FullPrompt {
    param(
        [string]$Requirements,
        [string]$BasePrompt,
        [string]$NegativeConstraints,
        [string]$ItemPrompt,
        [string]$AspectRatio,
        [string]$Style
    )

    $parts = @()
    if ($Requirements) { $parts += $Requirements }
    if ($BasePrompt) { $parts += $BasePrompt }
    if ($NegativeConstraints) { $parts += ('Negative constraints: ' + $NegativeConstraints) }
    if ($ItemPrompt) { $parts += $ItemPrompt }

    $extras = @()
    if ($AspectRatio) { $extras += ('aspect ratio ' + $AspectRatio) }
    if ($Style) { $extras += ('style ' + $Style) }
    if ($extras.Count -gt 0) {
        $parts += ('Image requirements: ' + ($extras -join ', ') + '.')
    }

    return (Join-NonEmptyParts -Parts $parts)
}

function Invoke-ChatGPTGeneration {
    param(
        [string]$Prompt
    )

    $output = & opencli chatgpt image $Prompt --sd true | Out-String
    $match = [regex]::Match($output, 'https://chatgpt\.com/c/[A-Za-z0-9\-]+')
    $status = if ($output -match 'generated') { 'generated' } elseif ($output -match 'send-failed') { 'send_failed' } elseif ($output -match 'no-images') { 'no_images' } else { 'unknown' }

    return [pscustomobject]@{
        raw = $output
        status = $status
        link = if ($match.Success) { $match.Value } else { '' }
    }
}

Test-ExactlyOneSource -PromptFile $PromptFile -ManifestPath $ManifestPath

$sourcePath = if ($PromptFile) { $PromptFile } else { $ManifestPath }
$config = if ($PromptFile) {
    Get-BatchConfigFromPromptFile -Path $PromptFile
} else {
    Get-BatchConfigFromManifest -Path $ManifestPath
}

$resolvedOutputRoot = if ($OutputRoot) {
    $OutputRoot
} elseif ($config.outputRoot) {
    [string]$config.outputRoot
} else {
    Get-DefaultOutputRoot -SourcePath $sourcePath
}

$resolvedAspectRatio = if ($config.aspectRatio) { [string]$config.aspectRatio } else { $AspectRatio }
$resolvedStyle = if ($config.style) { [string]$config.style } else { $Style }

if (-not $SkipDoctor) {
    & opencli doctor | Out-Null
}

New-Item -ItemType Directory -Force -Path $resolvedOutputRoot | Out-Null

$snapshot = [pscustomobject]@{
    sourcePath = $sourcePath
    outputRoot = $resolvedOutputRoot
    aspectRatio = $resolvedAspectRatio
    style = $resolvedStyle
    concurrency = 1
    generatedAt = (Get-Date).ToString('s')
    itemCount = @($config.items).Count
}

$snapshot | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $resolvedOutputRoot 'job.snapshot.json') -Encoding UTF8

$results = New-Object System.Collections.Generic.List[object]
$exportScript = Join-Path $PSScriptRoot 'export-chatgpt-conversation-image.ps1'

foreach ($item in $config.items) {
    $itemId = [string]$item.id
    if ($OnlyIds -and ($OnlyIds -notcontains $itemId)) {
        continue
    }

    $itemName = [string]$item.name
    $safeName = Get-SafeFileName -Value $itemName
    $outputPath = Join-Path $resolvedOutputRoot ("$itemId-$safeName.png")

    if ($SkipExisting -and (Test-Path $outputPath)) {
        $results.Add([pscustomobject]@{
            id = $itemId
            name = $itemName
            status = 'skipped_existing'
            link = ''
            file = $outputPath
            note = ''
        })
        continue
    }

    $fullPrompt = Get-FullPrompt `
        -Requirements ([string]$config.requirements) `
        -BasePrompt ([string]$config.basePrompt) `
        -NegativeConstraints ([string]$config.negativeConstraints) `
        -ItemPrompt ([string]$item.prompt) `
        -AspectRatio $resolvedAspectRatio `
        -Style $resolvedStyle

    $generation = Invoke-ChatGPTGeneration -Prompt $fullPrompt
    if ([string]::IsNullOrWhiteSpace($generation.link)) {
        $results.Add([pscustomobject]@{
            id = $itemId
            name = $itemName
            status = $generation.status
            link = ''
            file = ''
            note = 'No ChatGPT conversation link returned'
        })
        Start-Sleep -Seconds 5
        continue
    }

    $exportJson = & powershell -ExecutionPolicy Bypass -File $exportScript `
        -ConversationLink $generation.link `
        -OutputPath $outputPath | Out-String

    $export = $exportJson | ConvertFrom-Json

    $results.Add([pscustomobject]@{
        id = $itemId
        name = $itemName
        status = [string]$export.status
        link = $generation.link
        file = if ($export.ok) { $outputPath } else { '' }
        note = if ($export.ok) { ("{0}x{1}" -f $export.width, $export.height) } else { [string]$export.reason }
    })

    Start-Sleep -Seconds 5
}

$resultsArray = $results.ToArray()
$resultsArray | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $resolvedOutputRoot 'results.json') -Encoding UTF8
$resultsArray | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 6 } | Set-Content -Path (Join-Path $resolvedOutputRoot 'results.jsonl') -Encoding UTF8

$resultsArray | ConvertTo-Json -Depth 6
