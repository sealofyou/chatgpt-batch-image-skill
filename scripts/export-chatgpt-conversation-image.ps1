param(
    [Parameter(Mandatory = $true)]
    [string]$ConversationLink,

    [Parameter(Mandatory = $true)]
    [string]$OutputPath,

    [int]$OpenWaitSeconds = 5,
    [int]$RenderPollSeconds = 4,
    [int]$MaxRenderAttempts = 20
)

$ErrorActionPreference = 'Stop'
$env:CI = '1'

function Test-LimitMessageFromState {
    $state = & opencli browser state | Out-String
    $lower = $state.ToLowerInvariant()
    return ($lower.Contains('free plan limit') -or
        $lower.Contains('image generations requests') -or
        $lower.Contains('limit resets') -or
        $lower.Contains('try again later'))
}

function Get-ChatGPTImageResult {
    $json = & opencli browser eval "(async () => {
      const img = Array.from(document.querySelectorAll('img')).find((node) => {
        const src = node.currentSrc || node.src || '';
        return src.includes('/backend-api/estuary/content?');
      });

      if (!(img instanceof HTMLImageElement)) {
        const text = (document.body && document.body.innerText) || '';
        const lower = text.toLowerCase();
        if (lower.includes('limit') || lower.includes('too many') || lower.includes('try again later')) {
          return { ok: false, status: 'limit_or_quota', reason: 'chatgpt-limit-or-quota-message' };
        }
        return { ok: false, status: 'no-image-url', reason: 'no-chatgpt-image-url' };
      }

      const src = img.currentSrc || img.src || '';

      try {
        const res = await fetch(src, { credentials: 'include' });
        if (!res.ok) {
          return { ok: false, status: 'fetch_failed', reason: 'fetch-failed-' + res.status };
        }
        const blob = await res.blob();
        const dataUrl = await new Promise((resolve, reject) => {
          const reader = new FileReader();
          reader.onloadend = () => resolve(String(reader.result || ''));
          reader.onerror = () => reject(new Error('read-failed'));
          reader.readAsDataURL(blob);
        });

        return {
          ok: true,
          status: 'saved',
          mimeType: blob.type || 'image/png',
          dataUrl,
          width: img.naturalWidth || img.width || 0,
          height: img.naturalHeight || img.height || 0
        };
      } catch (error) {
        return { ok: false, status: 'fetch_exception', reason: String((error && error.message) || error) };
      }
    })()" | Out-String

    return ($json | ConvertFrom-Json)
}

& opencli browser open $ConversationLink | Out-Null
Start-Sleep -Seconds $OpenWaitSeconds

for ($attempt = 0; $attempt -lt $MaxRenderAttempts; $attempt += 1) {
    $result = Get-ChatGPTImageResult
    if ($result.ok) {
        $outputDir = Split-Path -Parent $OutputPath
        if ($outputDir) {
            New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
        }

        $base64 = ($result.dataUrl -replace '^data:[^;]+;base64,', '')
        [IO.File]::WriteAllBytes($OutputPath, [Convert]::FromBase64String($base64))

        [pscustomobject]@{
            ok = $true
            status = 'saved'
            outputPath = $OutputPath
            width = $result.width
            height = $result.height
            reason = ''
        } | ConvertTo-Json -Depth 5
        exit 0
    }

    if ($result.status -eq 'limit_or_quota') {
        [pscustomobject]@{
            ok = $false
            status = 'limit_or_quota'
            outputPath = ''
            width = 0
            height = 0
            reason = [string]$result.reason
        } | ConvertTo-Json -Depth 5
        exit 0
    }

    if ($result.status -eq 'no-image-url' -and (Test-LimitMessageFromState)) {
        [pscustomobject]@{
            ok = $false
            status = 'limit_or_quota'
            outputPath = ''
            width = 0
            height = 0
            reason = 'chatgpt-limit-or-quota-message'
        } | ConvertTo-Json -Depth 5
        exit 0
    }

    Start-Sleep -Seconds $RenderPollSeconds
}

[pscustomobject]@{
    ok = $false
    status = 'export_failed'
    outputPath = ''
    width = 0
    height = 0
    reason = 'No ChatGPT image could be exported in time'
} | ConvertTo-Json -Depth 5
