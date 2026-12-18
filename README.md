# Backup Integrity Check

A small PowerShell tool for checking a restored directory against a known-good copy.
It inventories files by relative path and SHA-256, then reports which files
match, changed, went missing or were added. The included data is fictional.

## Try it

From the repository directory, in PowerShell:

```powershell
.\BackupIntegrity.ps1 -Create -Root .\sample-backup -Manifest .\baseline.json
Copy-Item -LiteralPath .\sample-backup -Destination .\demo-restore -Recurse
.\BackupIntegrity.ps1 -Verify -Root .\demo-restore -Manifest .\baseline.json
```

The first verification should report two `OK` files. To see a mismatch:

```powershell
Add-Content -LiteralPath .\demo-restore\notes.txt -Value 'Synthetic test change.'
.\BackupIntegrity.ps1 -Verify -Root .\demo-restore -Manifest .\baseline.json
$LASTEXITCODE  # 1: the copy differs from the baseline
```

| Exit code | Meaning |
| --- | --- |
| 0 | Manifest created, or every file matched. |
| 1 | At least one file was changed, missing or unexpected. |
| 2 | The check could not complete (e.g. unreadable file or invalid manifest). |

## Operational notes

- Create the manifest from a trusted source **before** restoring. Store it separately from the backup and protect it from modification. File names in the manifest may be sensitive; the tool does not upload them.
- Use an existing directory for the manifest and a new filename; creation never overwrites a previous baseline. Run against a stable snapshot or a directory that is not changing.
- Verification only reads files. File contents and case-sensitive relative paths are compared, not timestamps, permissions, Windows alternate data streams or empty directories.
- Symbolic links and reparse points encountered in the tree stop the check instead of being followed. A matching result does not guarantee application consistency or a successful application-level restore.

## Tests

On Windows with Windows PowerShell 5.1 or PowerShell 7, run
`./tests/Smoke.ps1`. The tests create a unique temporary directory and do not
modify the sample data.
