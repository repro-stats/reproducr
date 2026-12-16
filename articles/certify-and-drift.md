# Certifying outputs and detecting drift

This vignette covers Tier 2 of the `reproducr` workflow in depth:
[`certify()`](https://repro-stats.github.io/reproducr/reference/certify.md),
[`check_drift()`](https://repro-stats.github.io/reproducr/reference/check_drift.md),
and
[`list_certs()`](https://repro-stats.github.io/reproducr/reference/list_certs.md).
These three functions together form the *baseline and drift detection*
system.

## The problem they solve — a real scenario

### Scenario — The revision drift problem

You submit a paper in March. Before submission you run the analysis and
note the key results: hazard ratio 0.582 (95% CI: 0.446–0.760, p \<
0.001).

In May a reviewer asks for a revision. While working on the response you
upgrade your packages — including `lme4`, which adjusted its default
optimizer tolerances between versions 1.1.29 and 1.1.30. You re-run the
analysis: hazard ratio 0.591 (95% CI: 0.452–0.768).

The numbers are slightly different. No error was thrown. The code is
identical. Without a record of what the March run produced, you would
not know whether the change came from your revision or from the package
upgrade.

    [DRIFTED] hr:       0.582 → 0.591
    [DRIFTED] ci_lower: 0.446 → 0.452
    [DRIFTED] ci_upper: 0.760 → 0.768

With
[`certify()`](https://repro-stats.github.io/reproducr/reference/certify.md)
and
[`check_drift()`](https://repro-stats.github.io/reproducr/reference/check_drift.md),
this is caught immediately and you can investigate before submitting to
the reviewer.

More broadly, packages change hands, maintainers push silent fixes,
platform-level libraries (BLAS, LAPACK) get updated by system
administrators, and R itself changes RNG defaults between minor
versions. Any of these can alter your numerical results without
producing an error.

[`certify()`](https://repro-stats.github.io/reproducr/reference/certify.md)
and
[`check_drift()`](https://repro-stats.github.io/reproducr/reference/check_drift.md)
detect this. The idea is simple:

1.  After a successful analysis run, hash the key outputs and store the
    hashes.
2.  Later — after any change to the environment — re-run the analysis
    and compare the new hashes against the stored ones.
3.  Any mismatch is reported explicitly, by output name.

------------------------------------------------------------------------

## `certify()` — creating a baseline

### What gets hashed

Pass a fully named list of any R objects you want to protect. Common
choices:

``` r

model <- lm(mpg ~ wt + cyl, data = mtcars)

certify(
  outputs = list(
    coefs       = coef(model),
    r_squared   = summary(model)$r.squared,
    sigma       = sigma(model),
    n_obs       = nrow(mtcars),
    n_complete  = sum(complete.cases(mtcars)),
    group_means = aggregate(mpg ~ cyl, data = mtcars, FUN = mean)
  ),
  tag = "baseline-v1",
  script = "analysis.R",
  file = cert_file
)
#> reproducr: certified 6 output(s) [2026-12-16] under tag 'baseline-v1'
```

### Choosing what to certify

Certify outputs that are:

- **Conclusions** — the numbers that appear in your paper or report
- **Stable** — not random session artefacts like timestamps or row
  ordering
- **Interpretable** — so a drift report tells you something meaningful

Avoid certifying objects that are expected to differ across runs by
design, such as [`proc.time()`](https://rdrr.io/r/base/proc.time.html)
outputs or [`Sys.time()`](https://rdrr.io/r/base/Sys.time.html) values.

### Tags and the certification store

Every certification requires a `tag` — a human-readable label:

``` r

certify(
  outputs = list(coefs = coef(model)),
  tag     = "pre-peer-review",
  file    = cert_file
)
#> reproducr: certified 1 output(s) [2026-12-16] under tag 'pre-peer-review'

certify(
  outputs = list(coefs = coef(model)),
  tag     = "post-revision",
  file    = cert_file
)
#> reproducr: certified 1 output(s) [2026-12-16] under tag 'post-revision'
```

Passing a duplicate tag overwrites the existing record with a warning:

``` r

certify(
  outputs = list(coefs = coef(model)),
  tag     = "baseline-v1",
  file    = cert_file
)
#> Warning: Tag 'baseline-v1' already exists in
#> '/tmp/RtmpEzcEx4/file1a3a117f5bac'. Overwriting.
#> reproducr: certified 1 output(s) [2026-12-16] under tag 'baseline-v1'
```

------------------------------------------------------------------------

## `list_certs()` — inspecting the store

``` r

list_certs(file = cert_file)
#>               tag                timestamp r_version                     os
#> 1     baseline-v1 2026-12-16T20:34:36+0000     4.6.2 Linux 7.0.0-1024-azure
#> 2 pre-peer-review 2026-12-16T20:34:36+0000     4.6.2 Linux 7.0.0-1024-azure
#> 3   post-revision 2026-12-16T20:34:36+0000     4.6.2 Linux 7.0.0-1024-azure
#>   n_outputs script
#> 1         1   <NA>
#> 2         1   <NA>
#> 3         1   <NA>
```

------------------------------------------------------------------------

## `check_drift()` — comparing against a baseline

### Basic usage

``` r

model2 <- lm(mpg ~ wt + cyl, data = mtcars)

result <- check_drift(
  outputs = list(
    coefs       = coef(model2),
    r_squared   = summary(model2)$r.squared,
    sigma       = sigma(model2),
    n_obs       = nrow(mtcars),
    n_complete  = sum(complete.cases(mtcars)),
    group_means = aggregate(mpg ~ cyl, data = mtcars, FUN = mean)
  ),
  against = "baseline-v1",
  file = cert_file
)
#> -- reproducr drift check vs 'baseline-v1' --
#>   Verdict  : ALL OUTPUTS MATCH
#>   OK       : 1
#>   Drifted  : 0
#>   Missing  : 0
#>   New      : 5
```

### The four statuses

``` r

certify(
  outputs = list(
    stays_same  = 42L,
    will_change = coef(lm(mpg ~ wt, data = mtcars)),
    will_vanish = "this output disappears next run"
  ),
  tag = "four-statuses",
  file = cert_file
)
#> reproducr: certified 3 output(s) [2026-12-16] under tag 'four-statuses'

demo_result <- check_drift(
  outputs = list(
    stays_same  = 42L,
    will_change = coef(lm(mpg ~ hp, data = mtcars)),
    brand_new   = "this output is new"
  ),
  against = "four-statuses",
  file = cert_file
)
#> -- reproducr drift check vs 'four-statuses' --
#>   Verdict  : DRIFT DETECTED
#>   OK       : 1
#>   Drifted  : 1
#>   Missing  : 1
#>   New      : 1
#>   Drifted outputs:
#>     - will_change

print(demo_result)
#> 
#> -- reproducr drift report --
#> 
#> [OK]      stays_same
#> [DRIFT]   will_change
#>             Hash mismatch (names, dimensions or other attributes changed).
#> [NEW]     brand_new
#>             Not present in the baseline certification.
#> [MISSING] will_vanish
#>             Present in baseline but not supplied to check_drift().
```

| Status | Meaning |
|----|----|
| `ok` | Hash matches the baseline, or the numeric difference is within `tolerance` |
| `drifted` | Output has changed (beyond tolerance, or in structure/content) |
| `missing` | Present in baseline, not supplied to [`check_drift()`](https://repro-stats.github.io/reproducr/reference/check_drift.md) |
| `new` | Supplied to [`check_drift()`](https://repro-stats.github.io/reproducr/reference/check_drift.md), not in baseline |

### Using `"latest"`

``` r

certify(outputs = list(x = 1L), tag = "run-1", file = cert_file)
#> reproducr: certified 1 output(s) [2026-12-16] under tag 'run-1'
certify(outputs = list(x = 1L), tag = "run-2", file = cert_file)
#> reproducr: certified 1 output(s) [2026-12-16] under tag 'run-2'
certify(outputs = list(x = 1L), tag = "run-3", file = cert_file)
#> reproducr: certified 1 output(s) [2026-12-16] under tag 'run-3'

check_drift(outputs = list(x = 1L), against = "latest", file = cert_file)
#> reproducr: comparing against latest tag: 'run-3'
#> -- reproducr drift check vs 'run-3' --
#>   Verdict  : ALL OUTPUTS MATCH
#>   OK       : 1
#>   Drifted  : 0
#>   Missing  : 0
#>   New      : 0
```

### Tolerance: benign floating-point wobble

The same analysis can give results that differ in the last few digits on
different platforms (for example macOS locally versus Linux in CI) even
though nothing has really changed. When the hash of a certified output
differs,
[`check_drift()`](https://repro-stats.github.io/reproducr/reference/check_drift.md)
therefore falls back to a comparison with an absolute `tolerance`
(default `1e-10`):

- **Numeric vectors and matrices** are compared element by element.
- **Data frames** are compared column by column. Numeric columns use the
  tolerance; every other column type (character, factor, logical, dates,
  …) must be identical, as must the column names and the number of rows.
- **Lists** are compared element by element, recursively.

Changes in length, names, dimensions or other attributes, and any change
in which values are `NA`, `NaN` or `Inf`, are never “within tolerance”.

``` r

tab <- data.frame(arm = c("A", "B"), est = c(0.5, 0.25))
certify(
  list(table = tab, hr = 0.582),
  tag  = "tolerance-demo",
  file = cert_file
)
#> reproducr: certified 2 output(s) [2026-12-16] under tag 'tolerance-demo'

tab_ci <- tab
tab_ci$est <- tab_ci$est + 1e-13 # numerical wobble only

drift_tol <- check_drift(
  list(table = tab_ci, hr = 0.582),
  against = "tolerance-demo",
  file    = cert_file
)
#> -- reproducr drift check vs 'tolerance-demo' --
#>   Verdict  : ALL OUTPUTS MATCH
#>   OK       : 2
#>   Drifted  : 0
#>   Missing  : 0
#>   New      : 0
print(drift_tol)
#> 
#> -- reproducr drift report --
#> 
#> [OK]      table (max delta: 1e-13)
#>             Within tolerance (max |delta|: 1e-13)
#> [OK]      hr
```

### Per-output tolerances

Some outputs deserve a tighter or looser tolerance than others: a point
estimate from a closed-form model should match almost exactly, whereas a
bootstrap interval legitimately varies more. Pass a **named** vector (or
list) to `tolerance`:

``` r

certify(
  list(hr = 0.582, bootstrap_ci = c(0.446, 0.760)),
  tag  = "per-output-demo",
  file = cert_file
)
#> reproducr: certified 2 output(s) [2026-12-16] under tag 'per-output-demo'

drift_per <- check_drift(
  list(hr = 0.582 + 1e-6, bootstrap_ci = c(0.446, 0.760) + 1e-6),
  against   = "per-output-demo",
  file      = cert_file,
  tolerance = c(hr = 1e-9, bootstrap_ci = 1e-4)
)
#> -- reproducr drift check vs 'per-output-demo' --
#>   Verdict  : DRIFT DETECTED
#>   OK       : 1
#>   Drifted  : 1
#>   Missing  : 0
#>   New      : 0
#>   Drifted outputs:
#>     - hr
print(drift_per)
#> 
#> -- reproducr drift report --
#> 
#> [DRIFT]   hr (max delta: 1e-06)
#>             Numeric drift (max |delta|: 1e-06, tolerance: 1e-09).
#> [OK]      bootstrap_ci (max delta: 1e-06)
#>             Within tolerance (max |delta|: 1e-06)
```

Outputs that are not named use the default. If the vector has exactly
one unnamed element, that is the default for all other outputs, for
example `tolerance = c(1e-8, bootstrap_ci = 1e-4)`; otherwise the
default is `1e-10`. A tolerance of `0` requires an exact match for that
output only.

### Using drift results programmatically

``` r

result <- check_drift(outputs = current_outputs, against = "latest")

n_drifted <- sum(result$status == "drifted")
if (n_drifted > 0L) {
  drifted_names <- result$output[result$status == "drifted"]
  stop(sprintf(
    "%d output(s) have drifted since last certification: %s",
    n_drifted,
    paste(drifted_names, collapse = ", ")
  ))
}
```

------------------------------------------------------------------------

## Recommended workflow

### At submission

``` r

certify(
  outputs = list(
    primary_coef = coef(model)[2],
    primary_pval = summary(model)$coefficients[2, 4],
    n            = nrow(data),
    effect_size  = compute_d(model)
  ),
  tag    = "submitted-2026-01-15",
  script = "main_analysis.R"
)
```

### After reviewer comments

``` r

check_drift(
  outputs = list(
    primary_coef = coef(model)[2],
    primary_pval = summary(model)$coefficients[2, 4],
    n            = nrow(data),
    effect_size  = compute_d(model)
  ),
  against = "submitted-2026-01-15"
)
```

------------------------------------------------------------------------

## Version control

Commit `.reproducr.rds` to your Git repository. This gives you a
permanent, auditable history of what every run produced, and lets you
compare against any past milestone.

Add to `.gitattributes` to prevent noisy diffs:

    .reproducr.rds binary
