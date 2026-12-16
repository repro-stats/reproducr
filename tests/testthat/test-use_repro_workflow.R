test_that("audit-only workflow is written and badge added", {
  p <- withr::local_tempdir()
  writeLines(c("# Proj", "", "text"), file.path(p, "README.md"))
  f <- suppressWarnings(suppressMessages(use_repro_workflow(path = p)))
  txt <- readLines(f)
  expect_true(any(grepl("audit_script('analysis.R', renv = FALSE", txt, fixed = TRUE)))
  expect_false(any(grepl("check_drift", txt)))
  expect_false(any(grepl("\\{\\{", txt)))
  expect_true(any(grepl("^\\[!\\[reproducibility\\]", readLines(file.path(p, "README.md")))))
})

test_that("renv.lock switches R version and adds setup-renv", {
  p <- withr::local_tempdir()
  writeLines("{}", file.path(p, "renv.lock"))
  f <- suppressWarnings(suppressMessages(use_repro_workflow(path = p)))
  txt <- readLines(f)
  expect_true(any(grepl("r-version: 'renv'", txt, fixed = TRUE)))
  expect_true(any(grepl("setup-renv", txt, fixed = TRUE)))
})

test_that("outputs adds certify and drift", {
  p <- withr::local_tempdir()
  f <- suppressWarnings(suppressMessages(use_repro_workflow(path = p, outputs = "OUTPUTS")))
  txt <- readLines(f)
  expect_true(any(grepl("check_drift(OUTPUTS", txt, fixed = TRUE)))
  expect_true(any(grepl("drift = drift, output", txt, fixed = TRUE)))
  expect_true(any(grepl(".reproducr.rds", txt, fixed = TRUE)))
})

test_that("existing file is protected and bad input errors", {
  p <- withr::local_tempdir()
  writeLines("x <- 1", file.path(p, "analysis.R"))
  suppressWarnings(suppressMessages(use_repro_workflow(path = p)))
  expect_error(use_repro_workflow(path = p), "already exists")
  expect_true(file.exists(suppressWarnings(suppressMessages(
    use_repro_workflow(path = p, overwrite = TRUE)
  ))))
  expect_error(use_repro_workflow(path = p, outputs = "bad name; x"))
})

test_that("missing script warns; unsafe script/branch are rejected", {
  p <- withr::local_tempdir()
  expect_warning(
    suppressMessages(use_repro_workflow(script = "nope.R", path = p)),
    "does not exist"
  )
  expect_error(use_repro_workflow(script = "a'b.R", path = p), "must not contain")
  expect_error(use_repro_workflow(script = "a$b.R", path = p), "must not contain")
  expect_error(use_repro_workflow(branch = "ma in", path = p), "branch")
})

test_that("existing script does not warn and a README badge is not duplicated", {
  p <- withr::local_tempdir()
  writeLines("x <- 1", file.path(p, "analysis.R"))
  writeLines(c("[![reproducibility](https://img.shields.io/badge/reproducibility-caution-yellow)](x)", "text"), file.path(p, "README.md"))
  expect_no_warning(suppressMessages(use_repro_workflow(path = p)))
  expect_equal(sum(grepl("^\\[!\\[reproducibility\\]", readLines(file.path(p, "README.md")))), 1L)
})

test_that("schedule defaults to weekly, can be customised or removed", {
  p <- withr::local_tempdir()
  writeLines("x <- 1", file.path(p, "analysis.R"))
  f <- suppressMessages(use_repro_workflow(path = p))
  expect_true(any(grepl("cron: '0 6 * * 1'", readLines(f), fixed = TRUE)))

  f <- suppressMessages(use_repro_workflow(path = p, schedule = " 0 4 1 * * ", overwrite = TRUE))
  txt <- readLines(f)
  expect_true(any(grepl("cron: '0 4 1 * *'", txt, fixed = TRUE)))
  expect_false(any(grepl("\\{\\{", txt)))

  f <- suppressMessages(use_repro_workflow(path = p, schedule = NULL, overwrite = TRUE))
  txt <- readLines(f)
  expect_false(any(grepl("schedule:|cron", txt)))
  expect_true(any(grepl("workflow_dispatch:", txt, fixed = TRUE)))
  expect_true(any(grepl("push:", txt, fixed = TRUE)))
})

test_that("invalid schedule is rejected", {
  p <- withr::local_tempdir()
  writeLines("x <- 1", file.path(p, "analysis.R"))
  expect_error(use_repro_workflow(path = p, schedule = "weekly"), "cron")
  expect_error(use_repro_workflow(path = p, schedule = "0 6 * *"), "cron")
  expect_error(use_repro_workflow(path = p, schedule = "0 6 * * 1 1"), "cron")
  expect_error(use_repro_workflow(path = p, schedule = "0 6 * * '1"), "cron")
  expect_error(use_repro_workflow(path = p, schedule = c("0 6 * * 1", "0 7 * * 1")), "single")
  expect_error(use_repro_workflow(path = p, schedule = NA_character_), "single")
  expect_error(use_repro_workflow(path = p, schedule = 5), "single")
})
