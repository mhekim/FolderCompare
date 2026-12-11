<#
Folder Compare

Compares the files in two folders, including subfolders, by relative path,
size and SHA256 hash, and writes a TXT report and a CSV report.
No files in the compared folders are changed or deleted.

Usage:
  .\FolderCompare.ps1 -Folder1 "D:\Photos" -Folder2 "E:\Backup\Photos"
  .\FolderCompare.ps1                    (prompts for both folders)

Optional: -OutputFolder "D:\Reports"     (default: the parent of Folder1)
#>

param(
    [string]$Folder1,
    [string]$Folder2,
    [string]$OutputFolder
)

$ErrorActionPreference = "Stop"

$Prompted = -not $Folder1 -or -not $Folder2
$ExitCode = 0
$Writer = $null

function Write-Log {
    param([string]$Message = "")
    $Writer.WriteLine($Message)
    Write-Host $Message
}

# Returns every file below a folder. Symbolic links and junctions are skipped,
# and unreadable folders are recorded instead of stopping the whole comparison.
function Get-FileTree {
    param(
        [string]$Path,
        [System.Collections.Generic.List[string]]$ScanErrors
    )

    try {
        $children = @(Get-ChildItem -LiteralPath $Path -Force)
    }
    catch {
        $ScanErrors.Add("$Path - $($_.Exception.Message)")
        return
    }

    foreach ($child in $children) {
        if ($child.LinkType -in 'SymbolicLink', 'Junction') { continue }
        if ($child.PSIsContainer) {
            Get-FileTree -Path $child.FullName -ScanErrors $ScanErrors
        }
        else {
            $child
        }
    }
}

# Maps relative path -> file, ignoring case the same way on every system locale.
function Get-FileMap {
    param([string]$Root, [object[]]$Files)

    $map = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([System.StringComparer]::OrdinalIgnoreCase)
    $prefix = $Root.TrimEnd('\') + '\'
    foreach ($file in $Files) {
        $map[$file.FullName.Substring($prefix.Length)] = $file
    }
    return $map
}

try {
    # "Copy as path" in Explorer adds quotes.
    if (-not $Folder1) { $Folder1 = (Read-Host 'First folder').Trim().Trim('"') }
    if (-not $Folder2) { $Folder2 = (Read-Host 'Second folder').Trim().Trim('"') }

    foreach ($folder in @($Folder1, $Folder2)) {
        if (-not $folder -or -not (Test-Path -LiteralPath $folder -PathType Container)) {
            throw "Folder not found: $folder"
        }
    }

    # ProviderPath gives a plain path, including for network (\\server\share) folders.
    $Folder1 = (Resolve-Path -LiteralPath $Folder1).ProviderPath
    $Folder2 = (Resolve-Path -LiteralPath $Folder2).ProviderPath

    if (-not $OutputFolder) {
        $Parent = [System.IO.Directory]::GetParent($Folder1)
        $OutputFolder = if ($null -ne $Parent) { $Parent.FullName } else { $Folder1 }
    }
    if (-not (Test-Path -LiteralPath $OutputFolder -PathType Container)) {
        throw "Output folder not found: $OutputFolder"
    }
    $OutputFolder = (Resolve-Path -LiteralPath $OutputFolder).ProviderPath

    $Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $LogFile = Join-Path $OutputFolder "FolderCompare_$Timestamp.txt"
    $CsvFile = Join-Path $OutputFolder "FolderCompare_$Timestamp.csv"

    $Writer = New-Object System.IO.StreamWriter($LogFile, $false, (New-Object System.Text.UTF8Encoding($true)))

    Write-Log "============================================================"
    Write-Log "                 FOLDER COMPARISON REPORT"
    Write-Log "============================================================"
    Write-Log "Started:  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    Write-Log "Folder 1: $Folder1"
    Write-Log "Folder 2: $Folder2"
    Write-Log "Comparison: relative file paths, sizes and SHA256 content hashes"
    Write-Log "Subfolders: included"
    Write-Log ""

    $ScanErrors = New-Object System.Collections.Generic.List[string]

    # The report being written must not be part of the comparison.
    Write-Log "Scanning Folder 1..."
    $Files1 = @(Get-FileTree -Path $Folder1 -ScanErrors $ScanErrors |
        Where-Object { $_.FullName -ne $LogFile })
    Write-Log "Found $($Files1.Count) files."

    Write-Log "Scanning Folder 2..."
    $Files2 = @(Get-FileTree -Path $Folder2 -ScanErrors $ScanErrors |
        Where-Object { $_.FullName -ne $LogFile })
    Write-Log "Found $($Files2.Count) files."
    Write-Log ""
    Write-Log "Comparing files..."

    $Map1 = Get-FileMap -Root $Folder1 -Files $Files1
    $Map2 = Get-FileMap -Root $Folder2 -Files $Files2

    $PathSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($key in $Map1.Keys) { [void]$PathSet.Add($key) }
    foreach ($key in $Map2.Keys) { [void]$PathSet.Add($key) }
    $AllPaths = @($PathSet | Sort-Object)

    $Results = New-Object System.Collections.Generic.List[object]
    $index = 0
    $total = $AllPaths.Count

    foreach ($relativePath in $AllPaths) {
        $index++
        Write-Progress -Activity "Comparing folders" `
            -Status "$index of $total : $relativePath" `
            -PercentComplete (($index / $total) * 100)

        $file1 = if ($Map1.ContainsKey($relativePath)) { $Map1[$relativePath] } else { $null }
        $file2 = if ($Map2.ContainsKey($relativePath)) { $Map2[$relativePath] } else { $null }

        $size1 = if ($null -ne $file1) { $file1.Length } else { $null }
        $size2 = if ($null -ne $file2) { $file2.Length } else { $null }
        $hash1 = ""
        $hash2 = ""
        $errorText = ""

        if ($null -eq $file1) {
            $status = "Only in Folder 2"
        }
        elseif ($null -eq $file2) {
            $status = "Only in Folder 1"
        }
        elseif ($size1 -ne $size2) {
            $status = "Different Size"
        }
        else {
            # A locked or protected file is reported; the run carries on.
            try {
                $hash1 = (Get-FileHash -LiteralPath $file1.FullName -Algorithm SHA256).Hash
                $hash2 = (Get-FileHash -LiteralPath $file2.FullName -Algorithm SHA256).Hash

                if (-not $hash1 -or -not $hash2) { throw "No hash was returned." }
                $status = if ($hash1 -eq $hash2) { "Identical" } else { "Different Content" }
            }
            catch {
                $status = "Error"
                $errorText = $_.Exception.Message
            }
        }

        $Results.Add([PSCustomObject]@{
            File        = $relativePath
            Status      = $status
            Folder1Size = $size1
            Folder2Size = $size2
            Folder1Hash = $hash1
            Folder2Hash = $hash2
            Error       = $errorText
        })
    }

    Write-Progress -Activity "Comparing folders" -Completed

    # Excel needs a byte order mark to show non-English letters correctly.
    $CsvEncoding = if ($PSVersionTable.PSVersion.Major -ge 6) { 'utf8BOM' } else { 'UTF8' }
    $Results | Export-Csv -LiteralPath $CsvFile -NoTypeInformation -Encoding $CsvEncoding

    Write-Log "============================================================"
    Write-Log "                    DETAILED RESULTS"
    Write-Log "============================================================"

    foreach ($result in $Results) {
        Write-Log "[$($result.Status)] $($result.File)"

        if ($result.Status -in "Different Size", "Different Content") {
            Write-Log "    Folder 1 size: $($result.Folder1Size) bytes"
            Write-Log "    Folder 2 size: $($result.Folder2Size) bytes"
        }
        if ($result.Status -eq "Different Content") {
            Write-Log "    Folder 1 SHA256: $($result.Folder1Hash)"
            Write-Log "    Folder 2 SHA256: $($result.Folder2Hash)"
        }
        if ($result.Status -eq "Error") {
            Write-Log "    $($result.Error)"
        }
    }

    if ($ScanErrors.Count -gt 0) {
        Write-Log ""
        Write-Log "WARNING: these folders could not be read. Results are incomplete,"
        Write-Log "and 'Only in' entries beneath them may be wrong."
        foreach ($scanError in $ScanErrors) { Write-Log "    $scanError" }
    }

    $identical = @($Results | Where-Object Status -eq "Identical").Count
    $differentSize = @($Results | Where-Object Status -eq "Different Size").Count
    $differentContent = @($Results | Where-Object Status -eq "Different Content").Count
    $only1 = @($Results | Where-Object Status -eq "Only in Folder 1").Count
    $only2 = @($Results | Where-Object Status -eq "Only in Folder 2").Count
    $fileErrors = @($Results | Where-Object Status -eq "Error").Count

    Write-Log ""
    Write-Log "============================================================"
    Write-Log "                         SUMMARY"
    Write-Log "============================================================"
    Write-Log "Folder 1 total files:       $($Files1.Count)"
    Write-Log "Folder 2 total files:       $($Files2.Count)"
    Write-Log "Identical files:            $identical"
    Write-Log "Different size:             $differentSize"
    Write-Log "Different content:          $differentContent"
    Write-Log "Only in Folder 1:           $only1"
    Write-Log "Only in Folder 2:           $only2"
    Write-Log "Files not compared (error): $fileErrors"
    Write-Log "Folders not read (error):   $($ScanErrors.Count)"
    Write-Log "Total compared paths:       $($Results.Count)"
    Write-Log ""
    Write-Log "CSV report: $CsvFile"
    Write-Log "TXT report: $LogFile"
    Write-Log "Finished: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    Write-Log "============================================================"

    Write-Host ""
    if ($fileErrors -gt 0 -or $ScanErrors.Count -gt 0) {
        Write-Host "Comparison finished with errors. See the report." -ForegroundColor Yellow
        $ExitCode = 2
    }
    else {
        Write-Host "Comparison completed successfully." -ForegroundColor Green
    }
}
catch {
    Write-Host "`nERROR: $($_.Exception.Message)" -ForegroundColor Red
    $ExitCode = 1
}
finally {
    if ($null -ne $Writer) { $Writer.Dispose() }

    # Keeps a right-click window open; skipped when both folders were passed in.
    if ($Prompted) {
        Write-Host "`nPress Enter to close." -ForegroundColor Gray
        [void](Read-Host)
    }
}

exit $ExitCode
