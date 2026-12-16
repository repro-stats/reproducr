test_that("certify() writes a .rds file to disk", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  model <- lm(mpg ~ wt, data = mtcars)
  certify(list(coefs = coef(model)), tag = "v1", file = cf)

  expect_true(file.exists(paste0(cf, ".rds")))
})

test_that("certify() stores the correct tag in the record", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(x = 42L), tag = "my-tag", file = cf)
  certs <- readRDS(paste0(cf, ".rds"))

  expect_true("my-tag" %in% names(certs))
  expect_equal(certs[["my-tag"]]$tag, "my-tag")
})

test_that("certify() stores the correct number of outputs", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  model <- lm(mpg ~ wt, data = mtcars)
  certify(
    list(coefs = coef(model), r2 = summary(model)$r.squared, n = nrow(mtcars)),
    tag = "v1",
    file = cf
  )
  certs <- readRDS(paste0(cf, ".rds"))

  expect_equal(certs[["v1"]]$n_outputs, 3L)
})

test_that("certify() stores R version and OS in the record", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(x = 1L), tag = "v1", file = cf)
  certs <- readRDS(paste0(cf, ".rds"))

  expect_false(is.null(certs[["v1"]]$r_version))
  expect_false(is.null(certs[["v1"]]$os))
})

test_that("certify() stores the script path when supplied", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(x = 1L), tag = "v1", script = "analysis.R", file = cf)
  certs <- readRDS(paste0(cf, ".rds"))

  expect_equal(certs[["v1"]]$script, "analysis.R")
})

test_that("certify() accumulates multiple tags in the same file", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(x = 1L), tag = "v1", file = cf)
  certify(list(x = 2L), tag = "v2", file = cf)
  certs <- readRDS(paste0(cf, ".rds"))

  expect_true("v1" %in% names(certs))
  expect_true("v2" %in% names(certs))
  expect_equal(length(certs), 2L)
})

test_that("certify() errors on unnamed outputs", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  expect_error(certify(list(1, 2, 3), tag = "v1", file = cf), "fully named")
  expect_error(certify(list(a = 1, 2), tag = "v1", file = cf), "fully named")
})

test_that("certify() errors on empty outputs list", {
  cf <- tempfile()
  expect_error(certify(list(), tag = "v1", file = cf))
})

test_that("certify() errors on missing tag", {
  cf <- tempfile()
  expect_error(certify(list(x = 1), file = cf))
})

test_that("certify() errors on empty string tag", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))
  expect_error(certify(list(x = 1), tag = "", file = cf))
})

test_that("certify() errors on non-list outputs", {
  cf <- tempfile()
  expect_error(certify(c(a = 1, b = 2), tag = "v1", file = cf))
})

test_that("certify() errors on non-character script argument", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))
  expect_error(certify(list(x = 1), tag = "v1", script = 42, file = cf))
})

test_that("certify() warns and overwrites on duplicate tag", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(x = 1L), tag = "dup", file = cf)
  expect_warning(
    certify(list(x = 99L), tag = "dup", file = cf),
    "already exists"
  )

  certs <- readRDS(paste0(cf, ".rds"))
  expect_equal(length(certs), 1L)
})

test_that("certify() returns the certification record invisibly", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  ret <- withVisible(certify(list(x = 1L), tag = "v1", file = cf))
  expect_false(ret$visible)
  expect_true(is.list(ret$value))
  expect_equal(ret$value$tag, "v1")
})

test_that("certify() hashes differ for different objects", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(x = 1L), tag = "a", file = cf)
  certify(list(x = 99L), tag = "b", file = cf)
  certs <- readRDS(paste0(cf, ".rds"))

  expect_false(identical(certs[["a"]]$hashes$x, certs[["b"]]$hashes$x))
})

test_that("certify() hashes are identical for identical objects", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  obj <- list(a = 1:10, b = "hello")
  certify(obj, tag = "run1", file = cf)
  certify(obj, tag = "run2", file = cf)
  certs <- readRDS(paste0(cf, ".rds"))

  expect_identical(certs[["run1"]]$hashes, certs[["run2"]]$hashes)
})

# ---- certify(): hash warning path (lines 91-94) -----------------------------

test_that("certify() warns and stores NA hash when an output cannot be hashed", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  local_mocked_bindings(
    .hash_object = function(obj) stop("mocked hash failure"),
    .package = "reproducr"
  )

  expect_warning(
    certify(list(x = 42L), tag = "v1", file = cf),
    "Could not hash"
  )

  certs <- readRDS(paste0(cf, ".rds"))
  expect_true(is.na(certs[["v1"]]$hashes$x))
})

# ---- certify(): values field (0.2.1) ----------------------------------------

test_that("certify() stores raw values alongside hashes", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  model <- lm(mpg ~ wt, data = mtcars)
  certify(
    outputs = list(coefs = coef(model), n = nrow(mtcars)),
    tag     = "v1",
    file    = cf
  )
  certs <- readRDS(paste0(cf, ".rds"))

  expect_false(is.null(certs[["v1"]]$values))
  expect_named(certs[["v1"]]$values, c("coefs", "n"))
  expect_equal(certs[["v1"]]$values$n, nrow(mtcars))
})

# ---- check_drift(): tolerance comparison (0.2.1) ----------------------------

test_that("check_drift() marks numeric output ok when delta <= tolerance", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = 1.0000000000000), tag = "v1", file = cf)

  result <- check_drift(
    outputs = list(x = 1.0000000000001),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "x"], "ok")
  expect_true(result$max_delta[result$output == "x"] > 0)
  expect_match(result$note[result$output == "x"], "Within tolerance")
})

test_that("check_drift() respects tolerance = 0 (exact match only)", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = 1.0), tag = "v1", file = cf)

  result <- check_drift(
    outputs   = list(x = 1.0000000000001),
    against   = "v1",
    file      = cf,
    tolerance = 0
  )
  expect_equal(result$status[result$output == "x"], "drifted")
})

test_that("check_drift() reports drifted with delta when change exceeds tolerance", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = 1.0), tag = "v1", file = cf)

  result <- check_drift(
    outputs = list(x = 2.0),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "x"], "drifted")
  expect_equal(result$max_delta[result$output == "x"], 1.0)
  expect_match(result$note[result$output == "x"], "Numeric drift")
  expect_match(result$note[result$output == "x"], "tolerance")
})

test_that("check_drift() handles NaN introduced in current output", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = 1.0), tag = "v1", file = cf)

  # max(abs(NaN), na.rm = TRUE) returns -Inf with a base R warning; suppress it
  result <- suppressWarnings(
    check_drift(outputs = list(x = NaN), against = "v1", file = cf)
  )
  expect_equal(result$status[result$output == "x"], "drifted")
  expect_match(result$note[result$output == "x"], "non-finite")
})

test_that("check_drift() handles Inf introduced in current output", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = 1.0), tag = "v1", file = cf)

  result <- check_drift(outputs = list(x = Inf), against = "v1", file = cf)
  expect_equal(result$status[result$output == "x"], "drifted")
  expect_match(result$note[result$output == "x"], "non-finite")
})

test_that("check_drift() does not let a new NA hide behind matching elements", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = c(1.2, 2.0, 3.0)), tag = "v1", file = cf)

  # Previously na.rm = TRUE dropped the NA and reported "ok" on the other two
  result <- check_drift(
    outputs = list(x = c(NA, 2.0, 3.0)),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "x"], "drifted")
  expect_match(result$note[result$output == "x"], "NA/NaN/Inf pattern changed")
})

test_that("check_drift() handles an all-NA current output without warning", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = c(1.0, 2.0)), tag = "v1", file = cf)

  expect_no_warning(
    result <- check_drift(
      outputs = list(x = c(NA_real_, NA_real_)),
      against = "v1",
      file    = cf
    )
  )
  expect_equal(result$status[result$output == "x"], "drifted")
})

test_that("check_drift() treats an identical NA/Inf pattern with tiny deltas as ok", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(
    outputs = list(x = c(1.0, NA, Inf, 3.0)),
    tag = "v1", file = cf
  )
  result <- check_drift(
    outputs = list(x = c(1.0 + 1e-13, NA, Inf, 3.0)),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "x"], "ok")
})

test_that("check_drift() flags a changed Inf sign as drifted", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = c(1.0, Inf)), tag = "v1", file = cf)
  result <- check_drift(
    outputs = list(x = c(1.0, -Inf)),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "x"], "drifted")
})

test_that("check_drift() flags changed names even when values are within tolerance", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = c(a = 1.0, b = 2.0)), tag = "v1", file = cf)
  result <- check_drift(
    outputs = list(x = c(a = 1.0, c = 2.0)),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "x"], "drifted")
  expect_match(result$note[result$output == "x"], "names, dimensions")
})

test_that("check_drift() flags a changed matrix shape of equal length", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(m = matrix(as.numeric(1:6), 2, 3)), tag = "v1", file = cf)
  result <- check_drift(
    outputs = list(m = matrix(as.numeric(1:6), 3, 2)),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "m"], "drifted")
})

# ---- check_drift(): data frames and lists (0.2.2) ---------------------------

make_tab <- function() {
  data.frame(
    arm = c("A", "B", "C"),
    est = c(0.5, 0.25, 0.125),
    n   = c(10L, 20L, 30L),
    stringsAsFactors = FALSE
  )
}

test_that("check_drift() tolerates tiny numeric wobble in data-frame columns", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  tab <- make_tab()
  certify(list(tab = tab), tag = "v1", file = cf)

  tab2 <- tab
  tab2$est <- tab2$est + 1e-13
  result <- check_drift(list(tab = tab2), against = "v1", file = cf)

  expect_equal(result$status, "ok")
  expect_true(result$max_delta > 0)
  expect_match(result$note, "Within tolerance")
})

test_that("check_drift() reports the offending column for numeric data-frame drift", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  tab <- make_tab()
  certify(list(tab = tab), tag = "v1", file = cf)

  tab2 <- tab
  tab2$est[2] <- tab2$est[2] + 0.5
  result <- check_drift(list(tab = tab2), against = "v1", file = cf)

  expect_equal(result$status, "drifted")
  expect_equal(result$max_delta, 0.5)
  expect_match(result$note, "Numeric drift")
  expect_match(result$note, "in 'est'", fixed = TRUE)
})

test_that("check_drift() flags a changed character column in a data frame", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  tab <- make_tab()
  certify(list(tab = tab), tag = "v1", file = cf)

  tab2 <- tab
  tab2$arm[1] <- "Z"
  result <- check_drift(list(tab = tab2), against = "v1", file = cf)

  expect_equal(result$status, "drifted")
  expect_match(result$note, "non-numeric content changed in 'arm'", fixed = TRUE)
})

test_that("check_drift() flags a changed factor column in a data frame", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  tab <- data.frame(g = factor(c("a", "b")), x = c(1, 2))
  certify(list(tab = tab), tag = "v1", file = cf)

  tab2 <- tab
  levels(tab2$g) <- c("a", "z")
  result <- check_drift(list(tab = tab2), against = "v1", file = cf)

  expect_equal(result$status, "drifted")
  expect_match(result$note, "in 'g'", fixed = TRUE)
})

test_that("check_drift() flags a changed number of rows in a data frame", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  tab <- make_tab()
  certify(list(tab = tab), tag = "v1", file = cf)

  result <- check_drift(list(tab = tab[1:2, ]), against = "v1", file = cf)

  expect_equal(result$status, "drifted")
  expect_match(result$note, "length changed: 3 -> 2")
})

test_that("check_drift() flags a renamed data-frame column even within tolerance", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  tab <- make_tab()
  certify(list(tab = tab), tag = "v1", file = cf)

  tab2 <- tab
  names(tab2)[2] <- "estimate"
  result <- check_drift(list(tab = tab2), against = "v1", file = cf)

  expect_equal(result$status, "drifted")
  expect_match(result$note, "names, dimensions or other attributes changed")
})

test_that("check_drift() flags a new NA in a numeric data-frame column", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  tab <- make_tab()
  certify(list(tab = tab), tag = "v1", file = cf)

  tab2 <- tab
  tab2$est[3] <- NA
  result <- check_drift(list(tab = tab2), against = "v1", file = cf)

  expect_equal(result$status, "drifted")
  expect_match(result$note, "NA/NaN/Inf pattern changed in 'est'", fixed = TRUE)
})

test_that("check_drift() compares integer and double columns numerically", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  tab <- data.frame(n = c(1L, 2L))
  certify(list(tab = tab), tag = "v1", file = cf)

  tab2 <- data.frame(n = c(1, 2)) # same numbers, stored as double
  result <- check_drift(list(tab = tab2), against = "v1", file = cf)
  expect_equal(result$status, "ok")
})

test_that("check_drift() handles nested lists and reports the nested path", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  obj <- list(a = 1, b = list(c = 2, d = "x"))
  certify(list(res = obj), tag = "v1", file = cf)

  ok <- obj
  ok$b$c <- ok$b$c + 1e-13
  expect_equal(
    check_drift(list(res = ok), against = "v1", file = cf)$status,
    "ok"
  )

  bad <- obj
  bad$b$c <- 3
  r <- check_drift(list(res = bad), against = "v1", file = cf)
  expect_equal(r$status, "drifted")
  expect_match(r$note, "in 'b$c'", fixed = TRUE)

  bad2 <- obj
  bad2$b$d <- "y"
  r2 <- check_drift(list(res = bad2), against = "v1", file = cf)
  expect_equal(r2$status, "drifted")
  expect_match(r2$note, "non-numeric content changed in 'b$d'", fixed = TRUE)
})

test_that("check_drift() treats non-numeric outputs that differ as drifted", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(s = c("a", "b")), tag = "v1", file = cf)
  r <- check_drift(list(s = c("a", "c")), against = "v1", file = cf)
  expect_equal(r$status, "drifted")
  expect_equal(r$note, "Hash mismatch.")
})

# ---- check_drift(): per-output tolerance (0.2.2) -----------------------------

test_that("check_drift() applies per-output tolerances", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(hr = 0.582, ci = c(0.446, 0.760)), tag = "v1", file = cf)

  curr <- list(hr = 0.582 + 1e-6, ci = c(0.446, 0.760) + 1e-6)

  # loose for ci, tight for hr
  r <- check_drift(curr,
    against = "v1", file = cf,
    tolerance = c(hr = 1e-9, ci = 1e-4)
  )
  expect_equal(r$status[r$output == "hr"], "drifted")
  expect_equal(r$status[r$output == "ci"], "ok")
  expect_match(r$note[r$output == "hr"], "tolerance: 1e-09")

  # reversed
  r2 <- check_drift(curr,
    against = "v1", file = cf,
    tolerance = c(hr = 1e-4, ci = 1e-9)
  )
  expect_equal(r2$status[r2$output == "hr"], "ok")
  expect_equal(r2$status[r2$output == "ci"], "drifted")
})

test_that("check_drift() uses the single unnamed tolerance as the default", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(a = 1, b = 1, c = 1), tag = "v1", file = cf)
  curr <- list(a = 1 + 1e-6, b = 1 + 1e-6, c = 1 + 1e-6)

  r <- check_drift(curr,
    against = "v1", file = cf,
    tolerance = c(1e-4, b = 1e-12)
  )
  expect_equal(r$status[r$output == "a"], "ok")
  expect_equal(r$status[r$output == "c"], "ok")
  expect_equal(r$status[r$output == "b"], "drifted")
})

test_that("check_drift() falls back to 1e-10 for outputs not named in tolerance", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(a = 1, b = 1), tag = "v1", file = cf)
  curr <- list(a = 1 + 1e-6, b = 1 + 1e-13)

  r <- check_drift(curr, against = "v1", file = cf, tolerance = c(a = 1e-4))
  expect_equal(r$status[r$output == "a"], "ok")
  expect_equal(r$status[r$output == "b"], "ok") # 1e-13 <= default 1e-10

  curr2 <- list(a = 1 + 1e-6, b = 1 + 1e-6)
  r2 <- check_drift(curr2, against = "v1", file = cf, tolerance = c(a = 1e-4))
  expect_equal(r2$status[r2$output == "b"], "drifted")
})

test_that("check_drift() accepts a list of per-output tolerances", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(a = 1), tag = "v1", file = cf)
  r <- check_drift(list(a = 1 + 1e-6),
    against = "v1", file = cf,
    tolerance = list(a = 1e-4)
  )
  expect_equal(r$status, "ok")
})

test_that("check_drift() tolerance = 0 for one output means exact for that output only", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(a = 1, b = 1), tag = "v1", file = cf)
  curr <- list(a = 1 + 1e-13, b = 1 + 1e-13)

  r <- check_drift(curr, against = "v1", file = cf, tolerance = c(a = 0))
  expect_equal(r$status[r$output == "a"], "drifted")
  expect_equal(r$status[r$output == "b"], "ok")
})

test_that("check_drift() warns about tolerance names that match no output", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(list(a = 1), tag = "v1", file = cf)
  expect_warning(
    check_drift(list(a = 1),
      against = "v1", file = cf,
      tolerance = c(a = 1e-6, typo = 1e-3)
    ),
    "typo"
  )
})

test_that("check_drift() rejects invalid tolerance values", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))
  certify(list(a = 1), tag = "v1", file = cf)

  chk <- function(tol) check_drift(list(a = 1), against = "v1", file = cf, tolerance = tol)
  expect_error(chk(-1), "non-negative")
  expect_error(chk(NA_real_), "non-negative")
  expect_error(chk("1e-6"), "non-negative")
  expect_error(chk(numeric(0)), "non-negative")
  expect_error(chk(c(1e-6, 1e-4)), "at most one unnamed")
  expect_error(chk(c(a = 1e-6, a = 1e-4)), "unique")
  expect_error(chk(list(a = "x")), "non-negative")
})

test_that(".resolve_tolerance() resolves defaults and per-output values", {
  r <- reproducr:::.resolve_tolerance(1e-6, c("a", "b"))
  expect_equal(r$default, 1e-6)
  expect_length(r$by_output, 0L)

  r2 <- reproducr:::.resolve_tolerance(c(1e-6, a = 1e-9), c("a", "b"))
  expect_equal(r2$default, 1e-6)
  expect_equal(r2$by_output, c(a = 1e-9))

  r3 <- reproducr:::.resolve_tolerance(c(a = 1e-9), c("a", "b"))
  expect_equal(r3$default, 1e-10)
  expect_equal(r3$by_output, c(a = 1e-9))
})

test_that("check_drift() reports drifted with length note when vector length changes", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  certify(outputs = list(x = c(1.0, 2.0, 3.0)), tag = "v1", file = cf)

  result <- check_drift(
    outputs = list(x = c(1.0, 2.0)),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "x"], "drifted")
  expect_match(result$note[result$output == "x"], "length changed")
  expect_match(result$note[result$output == "x"], "3")
  expect_match(result$note[result$output == "x"], "2")
})

test_that("check_drift() degrades gracefully when baseline has no values field", {
  cf <- tempfile()
  on.exit(unlink(paste0(cf, ".rds"), force = TRUE))

  old_record <- list(
    v1 = list(
      tag          = "v1",
      timestamp    = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
      hashes       = list(x = "abc123"),
      values       = NULL,
      n_outputs    = 1L,
      output_names = "x"
    )
  )
  saveRDS(old_record, paste0(cf, ".rds"))

  result <- check_drift(
    outputs = list(x = 99.0),
    against = "v1",
    file    = cf
  )
  expect_equal(result$status[result$output == "x"], "drifted")
  expect_match(result$note[result$output == "x"], "re-run certify")
})

# ---- print.drift_report() (lines 434-435, 448, 451, 454) --------------------

test_that("print.drift_report() handles an empty report", {
  empty <- structure(
    data.frame(
      output = character(0),
      status = character(0),
      max_delta = numeric(0),
      note = character(0),
      stringsAsFactors = FALSE
    ),
    class = c("drift_report", "data.frame")
  )
  out <- capture.output(print(empty))
  expect_true(any(grepl("empty", out)))
})

test_that("print.drift_report() prints max_delta when non-zero", {
  rep <- structure(
    data.frame(
      output = "coefs",
      status = "ok",
      max_delta = 1.23e-12,
      note = "",
      stringsAsFactors = FALSE
    ),
    class = c("drift_report", "data.frame")
  )
  out <- paste(capture.output(print(rep)), collapse = "\n")
  expect_match(out, "max delta")
  expect_match(out, "1.23e-12")
})

test_that("print.drift_report() prints note when non-empty", {
  rep <- structure(
    data.frame(
      output = "x",
      status = "drifted",
      max_delta = 0.5,
      note = "Numeric drift (max |delta|: 0.5, tolerance: 1e-10).",
      stringsAsFactors = FALSE
    ),
    class = c("drift_report", "data.frame")
  )
  out <- paste(capture.output(print(rep)), collapse = "\n")
  expect_match(out, "Numeric drift")
})

test_that("print.drift_report() returns invisibly", {
  rep <- structure(
    data.frame(
      output = "x",
      status = "ok",
      max_delta = 0,
      note = "",
      stringsAsFactors = FALSE
    ),
    class = c("drift_report", "data.frame")
  )
  ret <- withVisible(print(rep))
  expect_false(ret$visible)
})
