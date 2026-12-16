#' Certify analytical outputs as a reproducibility baseline
#'
#' @description
#' Hashes a named list of R objects (model coefficients, summary statistics,
#' key scalars, data frames) and saves them alongside full environment metadata
#' to a local certification file (`.reproducr.rds` by default). Later runs
#' can call [check_drift()] to verify that results have not changed.
#'
#' Think of `certify()` as a "signed receipt" for a completed analysis run.
#'
#' @param outputs A fully named list of R objects to certify. Each element is
#'   hashed using SHA-256 (via the `digest` package).
#'   Common choices: `coef(model)`, `summary(model)$r.squared`, a results
#'   `data.frame`, or any key scalar.
#' @param tag `character(1)`. A human-readable label for this certification,
#'   e.g. `"submission-v1"` or `"pre-review"`. Tags must be unique within a
#'   certification file; passing a duplicate tag overwrites the existing record
#'   with a warning.
#' @param script `character(1)` or `NULL`. Path to the script that produced
#'   these outputs. Used for documentation in the certification record only;
#'   not validated. Default `NULL`.
#' @param file `character(1)`. Base path for the certification store. The
#'   actual file written is `paste0(file, ".rds")`. Default `".reproducr"`,
#'   which writes `.reproducr.rds` in the current working directory.
#'   Commit this file to version control.
#'
#' @return Invisibly returns the certification record (a list). Prints a
#'   one-line summary to the console.
#'
#' @section Certification store:
#' All certifications for a project are accumulated in a single `.reproducr.rds`
#' file. You can have multiple tags representing different stages (e.g. before
#' and after peer review). Use [list_certs()] to inspect stored tags.
#'
#' @section Version control:
#' Commit `.reproducr.rds` to your project's version control repository.
#' This makes the certification auditable and shareable with collaborators.
#'
#' @seealso [check_drift()] to compare current outputs against a baseline;
#'   [list_certs()] to inspect stored certifications.
#'
#' @examples
#' model <- lm(mpg ~ wt, data = mtcars)
#'
#' cert_file <- tempfile()
#'
#' certify(
#'   outputs = list(
#'     coefs     = coef(model),
#'     r_squared = summary(model)$r.squared,
#'     n_obs     = nrow(mtcars)
#'   ),
#'   tag = "baseline-v1",
#'   script = "analysis.R",
#'   file = cert_file
#' )
#'
#' # See what is stored
#' list_certs(file = cert_file)
#'
#' @export
certify <- function(outputs, tag, script = NULL, file = ".reproducr") {
  # --- input validation -------------------------------------------------------
  if (!is.list(outputs) || length(outputs) == 0L) {
    stop("`outputs` must be a non-empty list.", call. = FALSE)
  }
  nms <- names(outputs)
  if (is.null(nms) || any(nchar(trimws(nms)) == 0L)) {
    stop("`outputs` must be a fully named list with no empty names.", call. = FALSE) # nolint
  }
  if (missing(tag) || !is.character(tag) || length(tag) != 1L || nchar(trimws(tag)) == 0L) { # nolint
    stop("`tag` must be a single non-empty character string.", call. = FALSE)
  }
  if (!is.null(script) && (!is.character(script) || length(script) != 1L)) {
    stop("`script` must be NULL or a single character string.", call. = FALSE)
  }

  # --- load existing certs and check for duplicate tag -----------------------
  certs <- .load_certs(file)
  if (tag %in% names(certs)) {
    warning(sprintf("Tag '%s' already exists in '%s'. Overwriting.", tag, file),
      call. = FALSE
    )
  }

  # --- hash each output -------------------------------------------------------
  hashes <- lapply(outputs, function(obj) {
    tryCatch(
      .hash_object(obj),
      error = function(e) {
        warning("Could not hash output '", deparse(substitute(obj)), "': ",
          conditionMessage(e),
          call. = FALSE
        )
        NA_character_
      }
    )
  })

  # --- build record -----------------------------------------------------------
  record <- list(
    tag = tag,
    timestamp = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    script = script,
    r_version = paste(R.version$major, R.version$minor, sep = "."),
    r_platform = R.version$platform,
    os = .get_os(),
    hashes = hashes,
    values = outputs, # stored for cross-platform numeric tolerance comparison
    n_outputs = length(outputs),
    output_names = names(outputs),
    output_classes = vapply(
      outputs,
      function(x) paste(class(x), collapse = ", "),
      character(1L)
    ),
    output_dims = vapply(outputs, function(x) {
      if (is.data.frame(x)) {
        return(paste(dim(x), collapse = " x "))
      }
      if (is.matrix(x)) {
        return(paste(dim(x), collapse = " x "))
      }
      if (is.vector(x)) {
        return(as.character(length(x)))
      }
      NA_character_
    }, character(1L))
  )

  certs[[tag]] <- record
  .save_certs(certs, file)

  message(sprintf(
    "reproducr: certified %d output(s) [%s] under tag '%s'",
    length(outputs), format(Sys.time(), "%Y-%m-%d"), tag
  ))
  invisible(record)
}


#' Check analytical outputs for drift against a certified baseline
#'
#' @description
#' Re-hashes a set of named R objects and compares them against a previously
#' stored certification. Reports which outputs are unchanged (`"ok"`), have
#' changed (`"drifted"`), are present in the baseline but not supplied
#' (`"missing"`), or are new outputs not in the baseline (`"new"`).
#'
#' For outputs whose hashes differ, `check_drift()` falls back to a
#' structure-aware comparison using `tolerance`. Numeric vectors and matrices
#' are compared element-wise by absolute difference. Data frames (and lists)
#' are compared column by column (element by element): numeric columns use the
#' tolerance, while every other column type (character, factor, logical, dates,
#' ...) must be identical. This makes drift detection robust to benign
#' floating-point variation across platforms (e.g. Linux CI vs macOS local),
#' while still catching genuine changes. The fallback requires that the
#' certification was created with `certify()` version >= 0.2.1, which stores
#' raw values alongside hashes.
#'
#' Changes in length (or number of rows), names, dimensions or other
#' attributes, any change in the pattern of `NA`, `NaN` or `Inf` values, and
#' any change in non-numeric content, are always reported as `"drifted"`
#' regardless of `tolerance`.
#'
#' @param outputs A fully named list of current R objects -- the same names used
#'   in the [certify()] call being compared against.
#' @param against `character(1)`. The certification tag to compare against.
#'   Use `"latest"` (the default) to automatically select the most recently
#'   added certification.
#' @param file `character(1)`. Base path of the certification store.
#'   Default `".reproducr"` (reads `.reproducr.rds`).
#' @param tolerance Non-negative numeric. Absolute tolerance for the numeric
#'   comparison of outputs whose hashes differ; outputs whose maximum absolute
#'   difference is within tolerance are reported as `"ok"`. Either a single
#'   number applied to every output, or a **named** numeric vector (or list) of
#'   per-output tolerances, e.g. `c(hr = 1e-12, bootstrap_ci = 1e-4)`. Outputs
#'   not named in the vector use the default: the one unnamed element if there
#'   is exactly one (e.g. `c(1e-8, bootstrap_ci = 1e-4)`), otherwise `1e-10`.
#'   A tolerance of `0` means exact matching only for that output. Names that
#'   match no output trigger a warning. Default `1e-10`.
#'
#' @return Invisibly returns a `data.frame` of class
#'   `c("drift_report", "data.frame")` with columns `output`, `status`
#'   (`"ok"`, `"drifted"`, `"missing"`, `"new"`), `max_delta`, and `note`.
#'   Also emits a summary via `message()`.
#'
#' @seealso [certify()] to create a baseline; [list_certs()] to see available
#'   tags.
#'
#' @examples
#' cert_file <- tempfile()
#' model <- lm(mpg ~ wt, data = mtcars)
#'
#' certify(list(coefs = coef(model)), tag = "v1", file = cert_file)
#'
#' # Same outputs -- should report "ok"
#' result <- check_drift(list(coefs = coef(model)),
#'   against = "v1", file = cert_file
#' )
#' print(result)
#'
#' # Different model -- should report "drifted"
#' model2 <- lm(mpg ~ hp, data = mtcars)
#' check_drift(list(coefs = coef(model2)),
#'   against = "v1", file = cert_file
#' )
#'
#' # Data frames and per-output tolerances
#' cert_file2 <- tempfile()
#' tab <- data.frame(arm = c("A", "B"), est = c(0.5, 0.25))
#' certify(list(table = tab, hr = 0.582), tag = "v1", file = cert_file2)
#'
#' tab2 <- tab
#' tab2$est <- tab2$est + 1e-6 # small numeric wobble
#' check_drift(
#'   list(table = tab2, hr = 0.582),
#'   against = "v1", file = cert_file2,
#'   tolerance = c(table = 1e-4, hr = 1e-12) # per-output tolerances
#' )
#'
#' @export
check_drift <- function(outputs,
                        against = "latest",
                        file = ".reproducr",
                        tolerance = 1e-10) {
  if (!is.list(outputs) || is.null(names(outputs))) {
    stop("`outputs` must be a fully named list.", call. = FALSE)
  }

  certs <- .load_certs(file)
  if (length(certs) == 0L) {
    stop(sprintf(
      "No certifications found in '%s.rds'. Run certify() first.", file
    ), call. = FALSE)
  }

  if (identical(against, "latest")) {
    against <- names(certs)[length(certs)]
    message(sprintf("reproducr: comparing against latest tag: '%s'", against))
  }

  if (!against %in% names(certs)) {
    stop(sprintf(
      "Tag '%s' not found. Available tags: %s",
      against, paste(names(certs), collapse = ", ")
    ), call. = FALSE)
  }

  baseline <- certs[[against]]
  baseline_hashes <- baseline$hashes
  baseline_values <- baseline$values # NULL for certs made before v0.2.1
  baseline_names <- names(baseline_hashes)
  current_names <- names(outputs)

  tol <- .resolve_tolerance(tolerance, union(current_names, baseline_names))

  results <- vector("list", length(current_names) +
    sum(!baseline_names %in% current_names))
  idx <- 0L

  for (nm in current_names) {
    curr_hash <- tryCatch(
      .hash_object(outputs[[nm]]),
      error = function(e) NA_character_
    )

    if (!nm %in% baseline_names) {
      idx <- idx + 1L
      results[[idx]] <- data.frame(
        output = nm,
        status = "new",
        max_delta = NA_real_,
        note = "Not present in the baseline certification.",
        stringsAsFactors = FALSE
      )
      next
    }

    base_hash <- baseline_hashes[[nm]]

    if (identical(curr_hash, base_hash)) {
      idx <- idx + 1L
      results[[idx]] <- data.frame(
        output = nm,
        status = "ok",
        max_delta = 0,
        note = "",
        stringsAsFactors = FALSE
      )
      next
    }

    # --- Hashes differ: attempt tolerance-based comparison -------------------
    max_delta <- NA_real_
    note <- "Hash mismatch."

    tol_nm <- if (nm %in% names(tol$by_output)) {
      tol$by_output[[nm]]
    } else {
      tol$default
    }

    if (tol_nm > 0 && .is_tolerance_comparable(outputs[[nm]])) {
      stored_val <- baseline_values[[nm]]

      if (!is.null(stored_val)) {
        cmp <- .compare_value(outputs[[nm]], stored_val)

        if (!is.null(cmp$problem)) {
          note <- .problem_note(cmp$problem)
        } else if (cmp$delta <= tol_nm) {
          # Within tolerance -- benign platform floating point variation
          idx <- idx + 1L
          results[[idx]] <- data.frame(
            output = nm,
            status = "ok",
            max_delta = cmp$delta,
            note = sprintf(
              "Within tolerance (max |delta|: %s)", signif(cmp$delta, 3L)
            ),
            stringsAsFactors = FALSE
          )
          next
        } else {
          max_delta <- cmp$delta
          where <- if (nzchar(cmp$path)) sprintf(" in '%s'", cmp$path) else ""
          note <- sprintf(
            "Numeric drift (max |delta|: %s%s, tolerance: %s).",
            signif(cmp$delta, 3L), where, signif(tol_nm, 3L)
          )
        }
      } else {
        # baseline$values absent — old certification format
        note <- paste0(
          "Hash mismatch (numeric tolerance unavailable; ",
          "re-run certify() to enable cross-platform comparison)."
        )
      }
    }

    idx <- idx + 1L
    results[[idx]] <- data.frame(
      output = nm,
      status = "drifted",
      max_delta = max_delta,
      note = note,
      stringsAsFactors = FALSE
    )
  }

  for (nm in baseline_names[!baseline_names %in% current_names]) {
    idx <- idx + 1L
    results[[idx]] <- data.frame(
      output = nm,
      status = "missing",
      max_delta = NA_real_,
      note = "Present in baseline but not supplied to check_drift().",
      stringsAsFactors = FALSE
    )
  }

  out <- do.call(rbind, results[seq_len(idx)])
  if (is.null(out)) {
    out <- data.frame(
      output = character(0), status = character(0),
      max_delta = numeric(0), note = character(0),
      stringsAsFactors = FALSE
    )
  }
  row.names(out) <- NULL

  n_ok <- sum(out$status == "ok", na.rm = TRUE)
  n_drifted <- sum(out$status == "drifted", na.rm = TRUE)
  n_missing <- sum(out$status == "missing", na.rm = TRUE)
  n_new <- sum(out$status == "new", na.rm = TRUE)

  verdict <- if (n_drifted > 0L || n_missing > 0L) {
    "DRIFT DETECTED"
  } else {
    "ALL OUTPUTS MATCH"
  }

  message(sprintf("-- reproducr drift check vs '%s' --", against))
  message(sprintf("  Verdict  : %s", verdict))
  message(sprintf("  OK       : %d", n_ok))
  message(sprintf("  Drifted  : %d", n_drifted))
  message(sprintf("  Missing  : %d", n_missing))
  message(sprintf("  New      : %d", n_new))

  if (n_drifted > 0L) {
    drifted_nms <- paste(
      paste0("    - ", out$output[out$status == "drifted"]),
      collapse = "\n"
    )
    message("  Drifted outputs:\n", drifted_nms)
  }

  class(out) <- c("drift_report", "data.frame")
  invisible(out)
}


#' List all certifications stored in a certification file
#'
#' @description
#' A convenience function to inspect what certification tags are stored and
#' their key metadata, without needing to read the raw `.rds` file.
#'
#' @param file `character(1)`. Base path of the certification store.
#'   Default `".reproducr"`.
#'
#' @return A `data.frame` with columns `tag`, `timestamp`, `r_version`,
#'   `os`, `n_outputs`, `script` -- one row per certification.
#'   Returns an empty data frame if no certifications exist.
#'
#' @examples
#' cert_file <- tempfile()
#' model <- lm(mpg ~ wt, data = mtcars)
#'
#' certify(list(coefs = coef(model)), tag = "v1", file = cert_file)
#' certify(list(coefs = coef(model)), tag = "v2", file = cert_file)
#'
#' list_certs(file = cert_file)
#'
#' @export
list_certs <- function(file = ".reproducr") {
  certs <- .load_certs(file)

  if (length(certs) == 0L) {
    message("reproducr: no certifications found in '", file, ".rds'.")
    return(invisible(data.frame(
      tag = character(0), timestamp = character(0),
      r_version = character(0), os = character(0),
      n_outputs = integer(0), script = character(0),
      stringsAsFactors = FALSE
    )))
  }

  out <- do.call(rbind, lapply(certs, function(rec) {
    data.frame(
      tag = rec$tag,
      timestamp = rec$timestamp,
      r_version = rec$r_version,
      os = if (!is.null(rec$os)) rec$os else NA_character_,
      n_outputs = rec$n_outputs,
      script = if (!is.null(rec$script)) rec$script else NA_character_,
      stringsAsFactors = FALSE
    )
  }))
  row.names(out) <- NULL
  out
}


# ---- internal ---------------------------------------------------------------

#' Resolve the `tolerance` argument of `check_drift()`
#'
#' Accepts a single number (applies to all outputs) or a named numeric vector /
#' list of per-output tolerances. Exactly one unnamed element, if present, is
#' the default for outputs not named; otherwise the default is `1e-10`.
#'
#' @param tolerance The user-supplied `tolerance`.
#' @param output_names Names of all outputs (current and certified), used to
#'   warn about tolerance names that match nothing.
#' @return A list with `default` (numeric(1)) and `by_output` (named numeric,
#'   possibly empty).
#' @noRd
.resolve_tolerance <- function(tolerance, output_names = character(0)) {
  msg <- paste0(
    "`tolerance` must be a non-negative number, or a named numeric vector ",
    "(or list) of non-negative per-output tolerances."
  )
  if (is.list(tolerance)) {
    ok <- vapply(tolerance, function(x) is.numeric(x) && length(x) == 1L, logical(1L))
    if (!all(ok)) stop(msg, call. = FALSE)
    nms <- names(tolerance)
    tolerance <- unlist(tolerance, use.names = FALSE)
    names(tolerance) <- nms
  }
  if (!is.numeric(tolerance) || length(tolerance) == 0L ||
    anyNA(tolerance) || any(tolerance < 0)) {
    stop(msg, call. = FALSE)
  }

  nms <- names(tolerance)
  if (is.null(nms)) nms <- rep("", length(tolerance))
  unnamed <- !nzchar(nms)

  if (sum(unnamed) > 1L) {
    stop(
      "`tolerance` may contain at most one unnamed element (the default for ",
      "outputs not listed); name the others after their outputs.",
      call. = FALSE
    )
  }
  if (anyDuplicated(nms[!unnamed]) > 0L) {
    stop("`tolerance` names must be unique.", call. = FALSE)
  }

  default <- if (any(unnamed)) as.numeric(tolerance[unnamed]) else 1e-10
  by_output <- stats::setNames(as.numeric(tolerance[!unnamed]), nms[!unnamed])

  unknown <- setdiff(names(by_output), output_names)
  if (length(unknown) > 0L) {
    warning(
      "`tolerance` names not matching any output: ",
      paste(sprintf("'%s'", unknown), collapse = ", "),
      call. = FALSE
    )
  }

  list(default = default, by_output = by_output)
}

#' Can this object take part in tolerance-based comparison?
#' @noRd
.is_tolerance_comparable <- function(x) {
  is.numeric(x) || is.data.frame(x) || is.list(x)
}

#' Is `x` a numeric leaf (vector, matrix or array of numbers)?
#' @noRd
.is_numeric_leaf <- function(x) {
  is.numeric(x) && !is.factor(x)
}

#' Combine a child path with a name
#' @noRd
.child_path <- function(path, nm) {
  if (nzchar(path)) paste0(path, "$", nm) else nm
}

#' Recursively compare a current output with its certified value
#'
#' Numeric leaves (vectors, matrices, data-frame columns, list elements) are
#' compared by maximum absolute difference over the elements that are finite in
#' both objects. Everything else is compared strictly: a different length (or
#' number of rows), different attributes (names, dim, dimnames, class, row
#' names, ...), a different pattern of `NA`/`NaN`/`Inf`, or any difference in
#' non-numeric content is a *problem* and can never be within tolerance, so a
#' value turning into `NA` cannot be masked by the remaining elements matching.
#'
#' @param curr,stored The current and certified objects.
#' @param path Label of the element being compared (for messages).
#' @return A list with `delta` (largest absolute difference found among
#'   numeric leaves, 0 if none), `path` (where that largest delta occurred),
#'   and `problem` (`NULL`, or a list describing the first non-tolerable
#'   difference: `kind`, `path`, `n_stored`, `n_curr`).
#' @noRd
.compare_value <- function(curr, stored, path = "") {
  problem <- function(kind, n_stored = NA_integer_, n_curr = NA_integer_) {
    list(
      delta = NA_real_, path = path,
      problem = list(
        kind = kind, path = path, n_stored = n_stored, n_curr = n_curr
      )
    )
  }
  ok <- function(delta = 0, where = path) {
    list(delta = delta, path = where, problem = NULL)
  }

  # ---- data frames ---------------------------------------------------------
  if (is.data.frame(curr) && is.data.frame(stored)) {
    if (nrow(curr) != nrow(stored)) {
      return(problem("length", nrow(stored), nrow(curr)))
    }
    drop_core <- function(x) {
      a <- attributes(x)
      a$names <- NULL
      a$row.names <- NULL
      a
    }
    if (!identical(names(curr), names(stored)) ||
      !identical(attr(curr, "row.names"), attr(stored, "row.names")) ||
      !identical(drop_core(curr), drop_core(stored))) {
      return(problem("structure"))
    }
    return(.compare_children(curr, stored, path))
  }

  # ---- lists ---------------------------------------------------------------
  if (is.list(curr) && is.list(stored) &&
    !is.data.frame(curr) && !is.data.frame(stored)) {
    if (length(curr) != length(stored)) {
      return(problem("length", length(stored), length(curr)))
    }
    drop_names <- function(x) {
      a <- attributes(x)
      a$names <- NULL
      a
    }
    if (!identical(names(curr), names(stored)) ||
      !identical(drop_names(curr), drop_names(stored))) {
      return(problem("structure"))
    }
    return(.compare_children(curr, stored, path))
  }

  # ---- numeric leaves ------------------------------------------------------
  if (.is_numeric_leaf(curr) && .is_numeric_leaf(stored)) {
    if (length(curr) != length(stored)) {
      return(problem("length", length(stored), length(curr)))
    }
    if (!identical(attributes(curr), attributes(stored))) {
      return(problem("structure"))
    }
    curr_num <- as.numeric(curr)
    stored_num <- as.numeric(stored)
    nf_curr <- !is.finite(curr_num)
    nf_stored <- !is.finite(stored_num)
    if (!identical(nf_curr, nf_stored) ||
      !identical(curr_num[nf_curr], stored_num[nf_stored])) {
      return(problem("nonfinite"))
    }
    finite <- !nf_curr
    delta <- if (any(finite)) {
      max(abs(curr_num[finite] - stored_num[finite]))
    } else {
      0
    }
    if (!is.finite(delta)) {
      return(problem("nonfinite"))
    }
    return(ok(delta))
  }

  # ---- everything else must be identical -----------------------------------
  if (identical(curr, stored)) ok() else problem("changed")
}

#' Compare list-like children and aggregate the results
#' @noRd
.compare_children <- function(curr, stored, path) {
  delta <- 0
  where <- path
  nms <- names(curr)
  for (i in seq_along(curr)) {
    child_name <- if (!is.null(nms) && nzchar(nms[[i]])) {
      nms[[i]]
    } else {
      paste0("[[", i, "]]")
    }
    res <- .compare_value(
      curr[[i]], stored[[i]], .child_path(path, child_name)
    )
    if (!is.null(res$problem)) {
      return(res)
    }
    if (res$delta > delta) {
      delta <- res$delta
      where <- res$path
    }
  }
  list(delta = delta, path = where, problem = NULL)
}

#' Human-readable note for a non-tolerable difference
#' @noRd
.problem_note <- function(p) {
  where <- if (nzchar(p$path)) sprintf(" in '%s'", p$path) else ""
  switch(p$kind,
    length = sprintf(
      "Hash mismatch (length changed: %d -> %d%s).",
      p$n_stored, p$n_curr, where
    ),
    structure = sprintf(
      "Hash mismatch (names, dimensions or other attributes changed%s).",
      where
    ),
    nonfinite = sprintf(
      "Hash mismatch (non-finite delta; NA/NaN/Inf pattern changed%s).",
      where
    ),
    sprintf("Hash mismatch (non-numeric content changed%s).", where)
  )
}


# ---- S3 methods -------------------------------------------------------------

#' @export
print.drift_report <- function(x, ...) {
  if (nrow(x) == 0L) {
    cat("\n-- reproducr drift report --\n\n  (empty)\n\n")
    return(invisible(x))
  }

  cat("\n-- reproducr drift report --\n\n")
  status_labels <- c(
    ok      = "[OK]     ",
    drifted = "[DRIFT]  ",
    missing = "[MISSING]",
    new     = "[NEW]    "
  )

  for (i in seq_len(nrow(x))) {
    label <- status_labels[x$status[i]]
    if (is.na(label)) label <- "[?]      "
    cat(label, " ", x$output[i], sep = "")
    if (!is.na(x$max_delta[i]) && x$max_delta[i] > 0) {
      cat(sprintf(" (max delta: %s)", signif(x$max_delta[i], 3L)))
    }
    if (nchar(trimws(x$note[i])) > 0L) {
      cat("\n            ", x$note[i], sep = "")
    }
    cat("\n")
  }
  cat("\n")
  invisible(x)
}
