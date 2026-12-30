# Install self-check for erpnext-panhub (port 8105).
# Run from CMD:  powershell -ExecutionPolicy Bypass -File check.ps1
# ASCII only on purpose (Windows PowerShell 5.1 parses .ps1 as ANSI).
# Checks status code AND Content-Type AND body markers, so an HTML error
# page returned with HTTP 200 for a missing asset cannot fake a pass.
$ErrorActionPreference = 'Stop'
$base = 'http://localhost:8105'
$fail = 0

function Check($name, $url, $expectType, $expectBody) {
    try {
        $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 30
        $type = [string]$r.Headers['Content-Type']
        $okType = $type -like "*$expectType*"
        $okBody = $r.Content -like "*$expectBody*"
        if ($r.StatusCode -eq 200 -and $okType -and $okBody) {
            Write-Host "[PASS] $name 200 $type contains '$expectBody'"
        } else {
            Write-Host "[FAIL] $name status=$($r.StatusCode) type=$type typeOk=$okType bodyOk=$okBody"
            $script:fail++
        }
        return $r
    } catch {
        Write-Host "[FAIL] $name request error: $($_.Exception.Message)"
        $script:fail++
        return $null
    }
}

# 1) API ping must be JSON pong, not an HTML page.
Check 'api-ping' "$base/api/method/ping" 'application/json' 'pong' | Out-Null

# 2) Login page must be HTML and contain the login form marker.
$login = Check 'login-page' "$base/login" 'text/html' 'login'

# 3) First CSS/JS asset referenced by the login page must NOT come back
#    as text/html (that is the naked-page / fake-200 failure mode).
if ($login) {
    $m = [regex]::Match($login.Content, '(?:href|src)="(/assets/[^"]+\.(?:css|js))"')
    if ($m.Success) {
        $assetUrl = $base + $m.Groups[1].Value
        try {
            $a = Invoke-WebRequest -Uri $assetUrl -UseBasicParsing -TimeoutSec 30
            $atype = [string]$a.Headers['Content-Type']
            if ($a.StatusCode -eq 200 -and $atype -notlike '*text/html*') {
                Write-Host "[PASS] asset $($m.Groups[1].Value) 200 $atype"
            } else {
                Write-Host "[FAIL] asset $($m.Groups[1].Value) status=$($a.StatusCode) type=$atype (html here = naked page)"
                $fail++
            }
        } catch {
            Write-Host "[FAIL] asset request error: $($_.Exception.Message)"
            $fail++
        }
    } else {
        Write-Host '[FAIL] no /assets/*.css|js reference found in login HTML'
        $fail++
    }
}

if ($fail -eq 0) {
    Write-Host 'SELF-CHECK: ALL PASS - open http://localhost:8105'
    exit 0
} else {
    Write-Host "SELF-CHECK: $fail FAIL - run: docker compose ps  and  docker compose logs --tail=100 backend frontend create-site"
    exit 1
}
