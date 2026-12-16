# Add a reproducibility-audit GitHub Actions workflow to a project

Writes `.github/workflows/reproducr-audit.yml` into your project and
makes sure the README has a reproducibility badge that the workflow
keeps up to date. The workflow runs on every push to the chosen branch
and, by default, once a week, so that changes in packages or in the CI
environment are caught even when your code has not changed (see
`schedule`). It audits your script, scores the risks, updates the badge,
and sets the badge to *failing* if the run itself fails. If `renv.lock`
exists, CI uses the R version it records and restores the locked
packages.

Optionally, name an object that your script creates (a list of key
results) to also certify it and check it for drift on every run.

## Usage

``` r
use_repro_workflow(
  script = "analysis.R",
  path = ".",
  outputs = NULL,
  branch = "main",
  schedule = "0 6 * * 1",
  renv = NULL,
  overwrite = FALSE
)
```

## Arguments

- script:

  `character(1)`. Path (relative to `path`) of the script or folder to
  audit. Default `"analysis.R"`.

- path:

  `character(1)`. Project root. Default `"."`.

- outputs:

  `character(1)` or `NULL`. Name of a list object created by `script` to
  certify and drift-check, e.g. `"OUTPUTS"`. Default `NULL` (audit and
  badge only).

- branch:

  `character(1)`. Branch that triggers the workflow. Default `"main"`.

- schedule:

  `character(1)` or `NULL`. A five-field cron expression (in UTC) for
  scheduled runs, e.g. `"0 6 * * 1"` (weekly, Monday 06:00, the default)
  or `"0 4 1 * *"` (monthly). `NULL` omits the schedule, so the workflow
  runs only on push and when started manually. GitHub may delay or skip
  scheduled runs on inactive repositories.

- renv:

  `logical(1)` or `NULL`. Use `renv`? Default `NULL` detects a
  `renv.lock` in `path`.

- overwrite:

  `logical(1)`. Replace an existing workflow file? Default `FALSE`.

## Value

Invisibly, the path of the workflow file.

## Examples

``` r
proj <- tempfile()
dir.create(proj)
writeLines("x <- stats::sd(1:10)", file.path(proj, "analysis.R"))
use_repro_workflow(path = proj)
#> reproducr: wrote /tmp/RtmpH2fuD0/file18a57a7f0642/.github/workflows/reproducr-audit.yml. Commit and push it; the badge in README.md updates on the next run.
list.files(file.path(proj, ".github", "workflows"))
#> [1] "reproducr-audit.yml"
```
