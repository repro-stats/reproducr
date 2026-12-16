## Release summary

This is an update from 0.2.0 (current CRAN release) to 0.2.2.

New features:

* `check_drift()` now applies `tolerance` to data frames and lists
  (compared column by column / element by element), not only to numeric
  vectors.
* `tolerance` can be a named vector or list giving a per-output tolerance,
  with an optional unnamed element as the default.

Bug fixes:

* NA/NaN/Inf changes can no longer slip through the tolerance comparison.
* Removed a weak hash fallback; `digest` is now in Imports and SHA-256 is
  always used.
* `renv.lock` is now looked up from the script's directory upwards, and
  `renv_used` in `audit_script()` reflects whether the lockfile was actually
  used.

## Test environments

* local macOS (aarch64-apple-darwin20), R 4.4.2
* (add: win-builder devel/release, R-hub results here)

## R CMD check results

0 errors | 0 warnings | 0 notes expected on CRAN.

Local `devtools::check(remote = TRUE)` showed 2 NOTEs, neither a package
issue:

* "checking for future file timestamps: unable to verify current time" is
  caused by the check machine being unable to reach a time server.
* "possibly invalid URLs" (README.md redirects to the new project site);
  the URLs have been updated to https://reprostats.org/reproducr/.

## Downstream dependencies

None.
