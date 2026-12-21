<#
.SYNOPSIS
    Tidy Media Names - renames movie and TV files into the folder and file
    names that Jellyfin, Plex and Emby recognize.

.DESCRIPTION
    Movies   ->  Movies\Title (Year)\Title (Year).mkv
    TV shows ->  TV Shows\Show\Season 01\Show S01E01.mkv

    It only renames and moves files. It never deletes a file (the only thing
    it removes is a folder inside the TV folder that is left completely empty).
    Files that changed recently or are open in another program are skipped,
    so it is safe to run while downloads or copies are still going, and you
    can run it again later to pick those up.

    Every run shows a preview first and changes nothing until you type Y.

.PARAMETER MediaRoot
    Folder that holds your Movies and TV folders. Defaults to the folder this
    script is in.

.PARAMETER MoviesFolder
    Name of the movies folder inside MediaRoot. Default: Movies

.PARAMETER TVFolder
    Name of the TV folder inside MediaRoot. Default: TV Shows

.PARAMETER Preview
    Show what would be renamed and stop. Nothing is changed.

.PARAMETER Yes
    Skip the confirmation question (for scheduled or automatic runs).

.PARAMETER MinAgeMinutes
    Skip files changed within this many minutes. Default: 15

.EXAMPLE
    .\TidyMediaNames.ps1
.EXAMPLE
    .\TidyMediaNames.ps1 -MediaRoot "D:\Media" -TVFolder "Shows" -Preview
#>
[CmdletBinding()]
param(
    [string]$MediaRoot = '',
    [string]$MoviesFolder = 'Movies',
    [string]$TVFolder = 'TV Shows',
    [switch]$Preview,
    [switch]$Yes,
    [int]$MinAgeMinutes = 15
)

$ErrorActionPreference = 'Stop'
if (-not $MediaRoot) { $MediaRoot = Split-Path -Parent $MyInvocation.MyCommand.Path }
$Root    = (Resolve-Path -LiteralPath $MediaRoot).ProviderPath.TrimEnd('\','/')
$Movies  = Join-Path $Root $MoviesFolder
$TV      = Join-Path $Root $TVFolder
$LogFile = Join-Path $Root 'TidyMediaNames-log.txt'

# ======================= SETTINGS YOU CAN EDIT =======================

$VideoExt = @('.mkv','.mp4','.avi','.m4v','.mov','.wmv','.ts','.webm')
$SubExt   = @('.srt','.ass','.ssa','.sub','.idx','.vtt','.sup')

# Shows whose files number episodes straight through instead of using S01E01,
# for example "Solo Leveling - 20.mkv". The key must match the show's folder
# name (without a year in brackets). List how many episodes each season has,
# in order. With 12 + 13 below, episode 20 becomes S02E08.
$AbsoluteSeasons = @{
    'Solo Leveling' = @(12, 13)
}

# Titles where the automatic cleanup gets the wording wrong. The key is the
# cleaned title in lower case with apostrophes removed; the value is the title
# you want instead.
$TitleFixes = @{
    'harry potter and the philosophers stone' = "Harry Potter and the Philosopher's Stone"
}

# ===================== END OF SETTINGS =====================

$SmallWords = @('a','an','and','the','of','to','in','on','at','for','by','or','nor','but','from','with')
$QualityMarkers = '(?i)(\b(2160p|1080p|720p|576p|480p|4k|uhd|bluray|blu-ray|bdrip|brrip|web-?dl|webrip|web|hdtv|dvdrip|hdr10?|dv|hevc|x26[45]|h\.?26[45]|10bit|aac|ddp|dd5|dts|atmos|remux|repack|proper|extended|unrated|remastered|multi|dual|imax|hdlight)\b|\[)'

function Write-Log($text) {
    Write-Host $text
    Add-Content -LiteralPath $LogFile -Value $text
}

function Test-Busy([string]$path) {
    $item = Get-Item -LiteralPath $path -Force
    if ($item.LastWriteTime -gt (Get-Date).AddMinutes(-$MinAgeMinutes)) { return ('changed in the last {0} minutes, may still be copying' -f $MinAgeMinutes) }
    try {
        $fs = [System.IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
        $fs.Close()
    } catch {
        return 'open in another program'
    }
    return $null
}

function Fix-TitleCase([string]$title) {
    $words = $title -split ' '
    for ($i = 0; $i -lt $words.Count; $i++) {
        $w = $words[$i]
        if ($i -gt 0 -and $SmallWords -contains $w.ToLower()) { $words[$i] = $w.ToLower() }
    }
    $t = ($words -join ' ')
    $key = $t.ToLower() -replace "'", ''
    if ($TitleFixes.ContainsKey($key)) { $t = $TitleFixes[$key] }
    return $t
}

function Parse-Movie([string]$name) {
    $n = $name
    $n = $n -replace '(?i)^\s*(www\.)?[a-z0-9-]+\.(org|com|net|to|mx|lt|ag|am|se|ru|cc)\s*-\s*', ''
    $n = $n -replace '[._]', ' '
    $cut = [regex]::Match($n, $QualityMarkers)
    if ($cut.Success -and $cut.Index -gt 0) { $n = $n.Substring(0, $cut.Index) }
    $years = [regex]::Matches($n, '(?<!\d)(19[2-9]\d|20[0-4]\d)(?!\d)')
    if ($years.Count -eq 0) { return $null }
    $y = $years[$years.Count - 1]
    if ($y.Index -eq 0) { return $null }
    $title = $n.Substring(0, $y.Index)
    $title = $title -replace '[\(\)\[\]]', ' '
    $title = ($title -replace '\s+', ' ').Trim().TrimEnd('-').Trim()
    $title = $title -replace '[\\/:*?"<>|]', ''
    if ($title.Length -eq 0) { return $null }
    return @{ Title = (Fix-TitleCase $title); Year = $y.Value }
}

function Same-Path($a, $b) { return [string]::Equals($a, $b, 'Ordinal') }

# Each planned step: Kind (File/Dir), From, To, Note
$Plan = New-Object System.Collections.ArrayList
$Skipped = New-Object System.Collections.ArrayList

function Add-Step($kind, $from, $to) {
    if (Same-Path $from $to) { return }
    [void]$Plan.Add([pscustomobject]@{ Kind = $kind; From = $from; To = $to })
}
function Add-Skip($path, $why) { [void]$Skipped.Add([pscustomobject]@{ Path = $path; Why = $why }) }

function Add-Subtitles($videoPath, $newBase, $destDir) {
    $dir = Split-Path -Parent $videoPath
    $base = [System.IO.Path]::GetFileNameWithoutExtension($videoPath)
    Get-ChildItem -LiteralPath $dir -File -Force | Where-Object { $SubExt -contains $_.Extension.ToLower() } | ForEach-Object {
        if ($_.Name.StartsWith($base, [System.StringComparison]::OrdinalIgnoreCase)) {
            $suffix = $_.Name.Substring($base.Length)   # e.g. ".srt" or ".en.srt"
            Add-Step 'File' $_.FullName (Join-Path $destDir ($newBase + $suffix))
        }
    }
}

if (-not (Test-Path -LiteralPath $Movies) -and -not (Test-Path -LiteralPath $TV)) {
    Write-Host ('Could not find "{0}" or "{1}" in {2}.' -f $MoviesFolder, $TVFolder, $Root) -ForegroundColor Red
    Write-Host 'Put this script in the folder that holds them, or use -MediaRoot, -MoviesFolder and -TVFolder.'
    return
}

# ---------------- TV SHOWS ----------------
if (Test-Path -LiteralPath $TV) {
    Get-ChildItem -LiteralPath $TV -Directory | ForEach-Object {
        $showDir = $_.FullName
        $show = ($_.Name -replace '\s*\(\d{4}\)\s*$', '').Trim()
        Get-ChildItem -LiteralPath $showDir -File -Recurse -Force | Where-Object { $VideoExt -contains $_.Extension.ToLower() } | ForEach-Object {
            $f = $_
            $base = $f.BaseName
            $season = $null; $ep = $null
            $m = [regex]::Match($base, '(?i)S(\d{1,2})\s?E(\d{1,3})(?!\d)')
            if ($m.Success) {
                $season = [int]$m.Groups[1].Value; $ep = [int]$m.Groups[2].Value
            } elseif ($AbsoluteSeasons.ContainsKey($show)) {
                $a = [regex]::Match($base, '\s-\s(\d{1,3})(?:v\d)?(?=\s|\[|\(|$)')
                if ($a.Success) {
                    $abs = [int]$a.Groups[1].Value
                    $s = 1
                    foreach ($len in $AbsoluteSeasons[$show]) {
                        if ($abs -le $len) { $season = $s; $ep = $abs; break }
                        $abs -= $len; $s++
                    }
                }
            }
            if ($null -eq $season) { Add-Skip $f.FullName 'could not tell the season and episode'; return }
            $seasonDir = Join-Path $showDir ('Season {0:D2}' -f $season)
            $newBase = '{0} S{1:D2}E{2:D2}' -f $show, $season, $ep
            $target = Join-Path $seasonDir ($newBase + $f.Extension.ToLower())
            if (Same-Path $f.FullName $target) { return }
            $busy = Test-Busy $f.FullName
            if ($busy) { Add-Skip $f.FullName $busy; return }
            if ((Test-Path -LiteralPath $target) -and -not ($f.FullName -ieq $target)) {
                Add-Skip $f.FullName ('another file is already named ' + (Split-Path -Leaf $target)); return
            }
            Add-Step 'File' $f.FullName $target
            Add-Subtitles $f.FullName $newBase $seasonDir
        }
    }
}

# ---------------- MOVIES ----------------
if (Test-Path -LiteralPath $Movies) {
    Get-ChildItem -LiteralPath $Movies -Force | ForEach-Object {
        $entry = $_
        if (-not $entry.PSIsContainer) {
            if ($VideoExt -notcontains $entry.Extension.ToLower()) { return }
            $info = Parse-Movie $entry.BaseName
            if (-not $info) { Add-Skip $entry.FullName 'could not tell the title and year'; return }
            $busy = Test-Busy $entry.FullName
            if ($busy) { Add-Skip $entry.FullName $busy; return }
            $newBase = '{0} ({1})' -f $info.Title, $info.Year
            $destDir = Join-Path $Movies $newBase
            $target = Join-Path $destDir ($newBase + $entry.Extension.ToLower())
            if (Test-Path -LiteralPath $target) { Add-Skip $entry.FullName ('another file is already named ' + (Split-Path -Leaf $target)); return }
            Add-Step 'File' $entry.FullName $target
            Add-Subtitles $entry.FullName $newBase $destDir
            return
        }
        # A movie folder
        $videos = @(Get-ChildItem -LiteralPath $entry.FullName -File -Force | Where-Object { $VideoExt -contains $_.Extension.ToLower() } | Sort-Object Length -Descending)
        if ($videos.Count -eq 0) { return }
        $main = $videos[0]
        $info = Parse-Movie $entry.Name
        if (-not $info) { $info = Parse-Movie $main.BaseName }
        if (-not $info) { Add-Skip $entry.FullName 'could not tell the title and year'; return }
        $newBase = '{0} ({1})' -f $info.Title, $info.Year
        $newMain = Join-Path $entry.FullName ($newBase + $main.Extension.ToLower())
        $newDir = Join-Path $Movies $newBase
        if ((Same-Path $main.FullName $newMain) -and (Same-Path $entry.FullName $newDir)) { return }
        $busyAny = $null
        foreach ($v in $videos) { $b = Test-Busy $v.FullName; if ($b) { $busyAny = $b; break } }
        if ($busyAny) { Add-Skip $entry.FullName $busyAny; return }
        Add-Step 'File' $main.FullName $newMain
        Add-Subtitles $main.FullName $newBase $entry.FullName
        if (-not (Same-Path $entry.FullName $newDir)) {
            if ((Test-Path -LiteralPath $newDir) -and -not ($entry.FullName -ieq $newDir)) {
                Add-Skip $entry.FullName ('a folder is already named ' + $newBase)
            } else {
                Add-Step 'Dir' $entry.FullName $newDir
            }
        }
    }
}

# ---------------- PREVIEW ----------------
Write-Host ''
Write-Host '================ Tidy Media Names ================' -ForegroundColor Cyan
if ($Plan.Count -eq 0) {
    Write-Host 'Nothing to rename right now.'
} else {
    Write-Host ('These {0} renames are ready:' -f $Plan.Count) -ForegroundColor Green
    foreach ($s in $Plan) {
        $fromShort = $s.From.Substring($Root.Length).TrimStart('\','/')
        $toShort = $s.To.Substring($Root.Length).TrimStart('\','/')
        Write-Host ('  ' + $fromShort)
        Write-Host ('     -> ' + $toShort) -ForegroundColor Yellow
    }
}
if ($Skipped.Count -gt 0) {
    Write-Host ''
    Write-Host ('Skipped for now ({0}):' -f $Skipped.Count) -ForegroundColor DarkYellow
    foreach ($k in $Skipped) { Write-Host ('  ' + $k.Path.Substring($Root.Length).TrimStart('\','/') + '  [' + $k.Why + ']') }
}
if ($Plan.Count -eq 0) { return }
if ($Preview) { Write-Host ''; Write-Host 'Preview only. Nothing was changed.'; return }

if (-not $Yes) {
    Write-Host ''
    $answer = Read-Host 'Type Y and press Enter to do these renames (anything else cancels)'
    if ($answer -notmatch '^(?i)y') { Write-Host 'Cancelled. Nothing was changed.'; return }
}

# ---------------- DO IT ----------------
Add-Content -LiteralPath $LogFile -Value ('==== ' + (Get-Date).ToString('yyyy-MM-dd HH:mm') + ' ====')
$done = 0; $failed = 0
# Files first, then folders (folder renames happen after the files inside them are renamed)
foreach ($s in @($Plan | Where-Object { $_.Kind -eq 'File' }) + @($Plan | Where-Object { $_.Kind -eq 'Dir' })) {
    try {
        if ($s.Kind -eq 'File') {
            $destDir = Split-Path -Parent $s.To
            if (-not (Test-Path -LiteralPath $destDir)) { [void][System.IO.Directory]::CreateDirectory($destDir) }
            if ($s.From -ieq $s.To) {
                $tmp = $s.To + '.renaming'
                [System.IO.File]::Move($s.From, $tmp); [System.IO.File]::Move($tmp, $s.To)
            } else {
                [System.IO.File]::Move($s.From, $s.To)
            }
        } else {
            if ($s.From -ieq $s.To) {
                $tmp = $s.To + '.renaming'
                [System.IO.Directory]::Move($s.From, $tmp); [System.IO.Directory]::Move($tmp, $s.To)
            } else {
                [System.IO.Directory]::Move($s.From, $s.To)
            }
        }
        $done++
        Write-Log ('OK    ' + $s.From + '  ->  ' + $s.To)
    } catch {
        $failed++
        Write-Log ('FAIL  ' + $s.From + '  (' + $_.Exception.Message + ')')
    }
}

# Remove folders inside TV Shows that are now completely empty (no files at all)
if (Test-Path -LiteralPath $TV) {
    Get-ChildItem -LiteralPath $TV -Directory -Recurse -Force | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object {
        if (@(Get-ChildItem -LiteralPath $_.FullName -Force).Count -eq 0) {
            try { [System.IO.Directory]::Delete($_.FullName); Write-Log ('EMPTY FOLDER REMOVED  ' + $_.FullName) } catch {}
        }
    }
}

Write-Host ''
Write-Host ('Done: {0} renamed, {1} failed. Details are in TidyMediaNames-log.txt.' -f $done, $failed) -ForegroundColor Cyan
Write-Host 'Your media server will pick up the new names on its next library scan.'
