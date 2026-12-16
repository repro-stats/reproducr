# ---- .hash_object() ---------------------------------------------------------

test_that(".hash_object() produces a stable SHA-256 string", {
  result <- reproducr:::.hash_object(42L)
  expect_type(result, "character")
  expect_match(result, "^[0-9a-f]{64}$")
  expect_identical(reproducr:::.hash_object(42L), result)
})

test_that(".hash_object() differs for different objects", {
  expect_false(
    identical(reproducr:::.hash_object(1L), reproducr:::.hash_object(2L))
  )
})

test_that(".hash_object() detects a change late in a long object", {
  # Regression test: the old base-R fallback hashed only the first 500
  # serialised bytes plus the length, so a same-length change beyond that
  # point was invisible.
  x <- seq_len(1000) + 0.5
  y <- x
  y[1000] <- y[1000] + 1
  expect_false(
    identical(reproducr:::.hash_object(x), reproducr:::.hash_object(y))
  )
})

# ---- .find_renv_lock() ------------------------------------------------------

test_that(".find_renv_lock() finds a lockfile in the starting directory", {
  d <- withr::local_tempdir()
  writeLines("{}", file.path(d, "renv.lock"))
  expect_equal(
    normalizePath(reproducr:::.find_renv_lock(d)),
    normalizePath(file.path(d, "renv.lock"))
  )
})

test_that(".find_renv_lock() walks up from a nested script to the project root", {
  d <- withr::local_tempdir()
  writeLines("{}", file.path(d, "renv.lock"))
  nested <- file.path(d, "analysis", "scripts")
  dir.create(nested, recursive = TRUE)
  script <- file.path(nested, "model.R")
  writeLines("x <- 1", script)

  expect_equal(
    normalizePath(reproducr:::.find_renv_lock(script)),
    normalizePath(file.path(d, "renv.lock"))
  )
})

test_that(".find_renv_lock() falls back to the working directory", {
  proj <- withr::local_tempdir()
  writeLines("{}", file.path(proj, "renv.lock"))
  elsewhere <- withr::local_tempdir()
  withr::local_dir(proj)

  expect_equal(
    normalizePath(reproducr:::.find_renv_lock(elsewhere)),
    normalizePath(file.path(proj, "renv.lock"))
  )
})

test_that(".find_renv_lock() returns NULL for a non-existent path with no lock", {
  d <- withr::local_tempdir()
  withr::local_dir(d)
  expect_null(reproducr:::.find_renv_lock(file.path(d, "does-not-exist")))
})

# ---- .parse_renv_lock(): all paths (lines 131-161) -------------------------

test_that(".parse_renv_lock() returns NULL for missing renv.lock", {
  d <- withr::local_tempdir()
  expect_null(reproducr:::.parse_renv_lock(d))
})

test_that(".parse_renv_lock() returns NULL for empty renv.lock", {
  d <- withr::local_tempdir()
  file.create(file.path(d, "renv.lock"))
  expect_null(reproducr:::.parse_renv_lock(d))
})

test_that(".parse_renv_lock() accepts a direct .lock file path", {
  lock <- withr::local_tempfile(fileext = ".lock")
  writeLines(
    '{"R":{"Version":"4.3.0"},"Packages":{"dplyr":{"Package":"dplyr","Version":"1.1.0"}}}',
    lock
  )
  result <- reproducr:::.parse_renv_lock(lock)
  expect_type(result, "list")
  expect_equal(result[["dplyr"]], "1.1.0")
})

test_that(".parse_renv_lock() parses multiple packages correctly", {
  lock <- withr::local_tempfile(fileext = ".lock")
  writeLines(
    paste0(
      '{"R":{"Version":"4.3.0"},"Packages":{',
      '"dplyr":{"Package":"dplyr","Version":"1.1.0"},',
      '"tidyr":{"Package":"tidyr","Version":"1.3.0"}',
      "}}"
    ),
    lock
  )
  result <- reproducr:::.parse_renv_lock(lock)
  expect_equal(result[["dplyr"]], "1.1.0")
  expect_equal(result[["tidyr"]], "1.3.0")
})

test_that(".parse_renv_lock() returns empty list when Packages block absent", {
  lock <- withr::local_tempfile(fileext = ".lock")
  writeLines('{"R":{"Version":"4.3.0"}}', lock)
  result <- reproducr:::.parse_renv_lock(lock)
  expect_true(is.null(result) || (is.list(result) && length(result) == 0L))
})

test_that(".parse_renv_lock() regex fallback returns correct versions", {
  lock <- withr::local_tempfile(fileext = ".lock")
  writeLines(
    paste0(
      '{"R":{"Version":"4.3.0"},"Packages":{',
      '"ggplot2":{"Package":"ggplot2","Version":"3.4.0"}',
      "}}"
    ),
    lock
  )
  local_mocked_bindings(
    requireNamespace = function(pkg, ...) {
      if (pkg == "jsonlite") FALSE else base::requireNamespace(pkg, ...)
    },
    .package = "base"
  )
  result <- reproducr:::.parse_renv_lock(lock)
  expect_type(result, "list")
  expect_equal(result[["ggplot2"]], "3.4.0")
})

test_that(".parse_renv_lock() regex fallback returns empty list for no Packages", {
  lock <- withr::local_tempfile(fileext = ".lock")
  writeLines('{"R":{"Version":"4.3.0"}}', lock)
  local_mocked_bindings(
    requireNamespace = function(pkg, ...) {
      if (pkg == "jsonlite") FALSE else base::requireNamespace(pkg, ...)
    },
    .package = "base"
  )
  result <- reproducr:::.parse_renv_lock(lock)
  expect_true(is.null(result) || (is.list(result) && length(result) == 0L))
})

# ---- .resolve_pkg_versions(): fallback paths (lines 171-182) ---------------

test_that(".resolve_pkg_versions() falls back to installed when renv.lock parses empty", {
  d <- withr::local_tempdir()
  withr::local_dir(d)
  writeLines('{"R":{"Version":"4.3.0"}}', file.path(d, "renv.lock"))

  result <- reproducr:::.resolve_pkg_versions(use_renv = TRUE, verbose = FALSE)
  expect_type(result, "list")
  expect_true(length(result) > 0L)
})

test_that(".resolve_pkg_versions() emits verbose message for renv fallback", {
  d <- withr::local_tempdir()
  withr::local_dir(d)
  writeLines('{"R":{"Version":"4.3.0"}}', file.path(d, "renv.lock"))

  expect_message(
    reproducr:::.resolve_pkg_versions(use_renv = TRUE, verbose = TRUE),
    "renv.lock found but could not be parsed"
  )
})

test_that(".resolve_pkg_versions() reads the lockfile from `root` and tags the source", {
  proj <- withr::local_tempdir()
  writeLines(
    '{"R":{"Version":"4.3.0"},"Packages":{"dplyr":{"Package":"dplyr","Version":"1.1.0"}}}',
    file.path(proj, "renv.lock")
  )
  other <- withr::local_tempdir()
  withr::local_dir(other) # working directory has no lockfile

  result <- reproducr:::.resolve_pkg_versions(
    use_renv = TRUE, verbose = FALSE, root = proj
  )
  expect_equal(result[["dplyr"]], "1.1.0")
  expect_identical(attr(result, "source"), "renv.lock")
})

test_that(".resolve_pkg_versions() tags the source as installed when no lock is used", {
  result <- reproducr:::.resolve_pkg_versions(use_renv = FALSE, verbose = FALSE)
  expect_identical(attr(result, "source"), "installed")
})

test_that(".resolve_pkg_versions() uses installed library when use_renv = FALSE", {
  result <- reproducr:::.resolve_pkg_versions(use_renv = FALSE, verbose = FALSE)
  expect_type(result, "list")
  expect_true(length(result) > 0L)
  expect_true(any(c("base", "stats", "utils") %in% names(result)))
})

# ---- .get_os(): Sys.info() failure fallback (line 240) ---------------------

test_that(".get_os() falls back to .Platform$OS.type when Sys.info() errors", {
  # Keep the mock scoped to the call itself: testthat's own expectation
  # machinery may call Sys.info() while reporting, which must not see the mock.
  result <- testthat::with_mocked_bindings(
    reproducr:::.get_os(),
    Sys.info = function() stop("mocked Sys.info error"),
    .package = "base"
  )
  expect_type(result, "character")
  expect_true(nchar(result) > 0L)
  expect_equal(result, .Platform$OS.type)
})
