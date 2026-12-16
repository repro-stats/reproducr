# Check analytical outputs for drift against a certified baseline

Re-hashes a set of named R objects and compares them against a
previously stored certification. Reports which outputs are unchanged
(`"ok"`), have changed (`"drifted"`), are present in the baseline but
not supplied (`"missing"`), or are new outputs not in the baseline
(`"new"`).

For outputs whose hashes differ, `check_drift()` falls back to a
structure-aware comparison using `tolerance`. Numeric vectors and
matrices are compared element-wise by absolute difference. Data frames
(and lists) are compared column by column (element by element): numeric
columns use the tolerance, while every other column type (character,
factor, logical, dates, ...) must be identical. This makes drift
detection robust to benign floating-point variation across platforms
(e.g. Linux CI vs macOS local), while still catching genuine changes.
The fallback requires that the certification was created with
[`certify()`](https://repro-stats.github.io/reproducr/reference/certify.md)
version \>= 0.2.1, which stores raw values alongside hashes.

Changes in length (or number of rows), names, dimensions or other
attributes, any change in the pattern of `NA`, `NaN` or `Inf` values,
and any change in non-numeric content, are always reported as
`"drifted"` regardless of `tolerance`.

## Usage

``` r
check_drift(
  outputs,
  against = "latest",
  file = ".reproducr",
  tolerance = 1e-10
)
```

## Arguments

- outputs:

  A fully named list of current R objects – the same names used in the
  [`certify()`](https://repro-stats.github.io/reproducr/reference/certify.md)
  call being compared against.

- against:

  `character(1)`. The certification tag to compare against. Use
  `"latest"` (the default) to automatically select the most recently
  added certification.

- file:

  `character(1)`. Base path of the certification store. Default
  `".reproducr"` (reads `.reproducr.rds`).

- tolerance:

  Non-negative numeric. Absolute tolerance for the numeric comparison of
  outputs whose hashes differ; outputs whose maximum absolute difference
  is within tolerance are reported as `"ok"`. Either a single number
  applied to every output, or a **named** numeric vector (or list) of
  per-output tolerances, e.g. `c(hr = 1e-12, bootstrap_ci = 1e-4)`.
  Outputs not named in the vector use the default: the one unnamed
  element if there is exactly one (e.g. `c(1e-8, bootstrap_ci = 1e-4)`),
  otherwise `1e-10`. A tolerance of `0` means exact matching only for
  that output. Names that match no output trigger a warning. Default
  `1e-10`.

## Value

Invisibly returns a `data.frame` of class
`c("drift_report", "data.frame")` with columns `output`, `status`
(`"ok"`, `"drifted"`, `"missing"`, `"new"`), `max_delta`, and `note`.
Also emits a summary via
[`message()`](https://rdrr.io/r/base/message.html).

## See also

[`certify()`](https://repro-stats.github.io/reproducr/reference/certify.md)
to create a baseline;
[`list_certs()`](https://repro-stats.github.io/reproducr/reference/list_certs.md)
to see available tags.

## Examples

``` r
cert_file <- tempfile()
model <- lm(mpg ~ wt, data = mtcars)

certify(list(coefs = coef(model)), tag = "v1", file = cert_file)
#> reproducr: certified 1 output(s) [2026-12-16] under tag 'v1'

# Same outputs -- should report "ok"
result <- check_drift(list(coefs = coef(model)),
  against = "v1", file = cert_file
)
#> -- reproducr drift check vs 'v1' --
#>   Verdict  : ALL OUTPUTS MATCH
#>   OK       : 1
#>   Drifted  : 0
#>   Missing  : 0
#>   New      : 0
print(result)
#> 
#> -- reproducr drift report --
#> 
#> [OK]      coefs
#> 

# Different model -- should report "drifted"
model2 <- lm(mpg ~ hp, data = mtcars)
check_drift(list(coefs = coef(model2)),
  against = "v1", file = cert_file
)
#> -- reproducr drift check vs 'v1' --
#>   Verdict  : DRIFT DETECTED
#>   OK       : 0
#>   Drifted  : 1
#>   Missing  : 0
#>   New      : 0
#>   Drifted outputs:
#>     - coefs

# Data frames and per-output tolerances
cert_file2 <- tempfile()
tab <- data.frame(arm = c("A", "B"), est = c(0.5, 0.25))
certify(list(table = tab, hr = 0.582), tag = "v1", file = cert_file2)
#> reproducr: certified 2 output(s) [2026-12-16] under tag 'v1'

tab2 <- tab
tab2$est <- tab2$est + 1e-6 # small numeric wobble
check_drift(
  list(table = tab2, hr = 0.582),
  against = "v1", file = cert_file2,
  tolerance = c(table = 1e-4, hr = 1e-12) # per-output tolerances
)
#> -- reproducr drift check vs 'v1' --
#>   Verdict  : ALL OUTPUTS MATCH
#>   OK       : 2
#>   Drifted  : 0
#>   Missing  : 0
#>   New      : 0
```
