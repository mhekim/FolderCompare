# Folder Compare

A PowerShell script that compares the files in two folders and writes a text report and a CSV report. It does not change or delete anything in the compared files.

## Features

- Includes all subfolders and hidden files
- Matches files by their path relative to each folder, ignoring letter case
- Compares contents with SHA256 when the sizes match
- Writes a readable TXT report and a CSV report for Excel
- Carries on when a file or folder cannot be read, and reports it

## Results

| Status | Meaning |
|--------|---------|
| `Identical` | Same path, size and SHA256 hash |
| `Different Size` | Same path, different size (hashes are not calculated) |
| `Different Content` | Same path and size, different hash |
| `Only in Folder 1` | No file at this path in Folder 2 |
| `Only in Folder 2` | No file at this path in Folder 1 |
| `Error` | The file could not be read, so it was not compared |

## Requirements

- Windows
- Windows PowerShell 5.1 or PowerShell 7+
- Read access to both folders, and write access to the report folder

## Usage

### Pass the folders directly

```powershell
.\FolderCompare.ps1 -Folder1 "D:\Photos" -Folder2 "E:\Backup\Photos"
```

### Be prompted for the folders

Right-click `FolderCompare.ps1`, choose **Run with PowerShell**, and enter the two paths. Pasted paths may include quotes.

### Parameters

| Parameter | Required | Description |
|-----------|----------|-------------|
| `-Folder1` | Prompted if missing | First folder |
| `-Folder2` | Prompted if missing | Second folder |
| `-OutputFolder` | No | Existing folder for the reports. Default: the parent of Folder1, or Folder1 itself if it has no parent |

## Reports

Each run creates two files:

- `FolderCompare_yyyyMMdd_HHmmss.txt`
- `FolderCompare_yyyyMMdd_HHmmss.csv`

If you cannot write to the default location, choose another:

```powershell
.\FolderCompare.ps1 -Folder1 "D:\Photos" -Folder2 "E:\Photos" -OutputFolder "$HOME\Documents"
```

## Exit codes

| Code | Meaning |
|------|---------|
| `0` | Comparison completed (differences may still have been found) |
| `1` | The comparison could not be completed |
| `2` | Completed, but some files or folders could not be read |

## If the script is blocked

To allow it for a single run, after reviewing it:

```powershell
powershell -ExecutionPolicy Bypass -File .\FolderCompare.ps1
```

## Limitations

- Empty folders are not compared.
- Symbolic links and junctions are skipped.
- A renamed or moved file appears as `Only in Folder 1` and `Only in Folder 2`.
- Reports from earlier runs are compared like any other file if they are inside a compared folder.
- Large files take time to hash.

## Feedback
Free and open source. If you make a change or improvement, I'd love to hear about it: please open an issue or pull request.
