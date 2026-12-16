#' Add a reproducibility-audit GitHub Actions workflow to a project
#'
#' @description
#' Writes `.github/workflows/reproducr-audit.yml` into your project and makes
#' sure the README has a reproducibility badge that the workflow keeps up to
#' date. The workflow runs on every push to the chosen branch and, by default,
#' once a week, so that changes in packages or in the CI environment are caught
#' even when your code has not changed (see `schedule`). It audits your script,
#' scores the risks, updates the badge, and sets the badge to *failing* if the
#' run itself fails. If `renv.lock` exists, CI uses the R version it records and
#' restores the locked packages.
#'
#' Optionally, name an object that your script creates (a list of key results)
#' to also certify it and check it for drift on every run.
#'
#' @param script `character(1)`. Path (relative to `path`) of the script or
#'   folder to audit. Default `"analysis.R"`.
#' @param path `character(1)`. Project root. Default `"."`.
#' @param outputs `character(1)` or `NULL`. Name of a list object created by
#'   `script` to certify and drift-check, e.g. `"OUTPUTS"`. Default `NULL`
#'   (audit and badge only).
#' @param branch `character(1)`. Branch that triggers the workflow.
#'   Default `"main"`.
#' @param schedule `character(1)` or `NULL`. A five-field cron expression
#'   (in UTC) for scheduled runs, e.g. `"0 6 * * 1"` (weekly, Monday 06:00,
#'   the default) or `"0 4 1 * *"` (monthly). `NULL` omits the schedule, so the
#'   workflow runs only on push and when started manually. GitHub may delay or
#'   skip scheduled runs on inactive repositories.
#' @param renv `logical(1)` or `NULL`. Use `renv`? Default `NULL` detects a
#'   `renv.lock` in `path`.
#' @param overwrite `logical(1)`. Replace an existing workflow file?
#'   Default `FALSE`.
#'
#' @return Invisibly, the path of the workflow file.
#'
#' @examples
#' proj <- tempfile()
#' dir.create(proj)
#' writeLines("x <- stats::sd(1:10)", file.path(proj, "analysis.R"))
#' use_repro_workflow(path = proj)
#' list.files(file.path(proj, ".github", "workflows"))
#'
#' @export
use_repro_workflow <- function(script = "analysis.R",
                               path = ".",
                               outputs = NULL,
                               branch = "main",
                               schedule = "0 6 * * 1",
                               renv = NULL,
                               overwrite = FALSE) {
  stopifnot(
    is.character(script), length(script) == 1L,
    is.character(path), length(path) == 1L, dir.exists(path),
    is.character(branch), length(branch) == 1L,
    is.null(outputs) || (is.character(outputs) && length(outputs) == 1L &&
      grepl("^[A-Za-z.][A-Za-z0-9._]*$", outputs)),
    is.logical(overwrite), length(overwrite) == 1L
  )
  if (grepl("['\"`$\\\\]", script)) {
    stop("`script` must not contain quotes, backticks, `$` or backslashes.",
      call. = FALSE
    )
  }
  if (!is.null(schedule)) {
    if (!is.character(schedule) || length(schedule) != 1L || is.na(schedule)) {
      stop("`schedule` must be a single cron string or NULL.", call. = FALSE)
    }
    schedule <- trimws(schedule)
    if (!grepl("^[A-Za-z0-9*/,?#LW-]+( +[A-Za-z0-9*/,?#LW-]+){4}$", schedule)) {
      stop(
        "`schedule` must be a five-field cron expression such as ",
        "\"0 6 * * 1\", or NULL for no schedule.",
        call. = FALSE
      )
    }
  }
  if (!grepl("^[A-Za-z0-9._/-]+$", branch)) {
    stop("`branch` contains characters that are not allowed in a branch name.",
      call. = FALSE
    )
  }
  if (!file.exists(file.path(path, script))) {
    warning("`script` '", script, "' does not exist under '", path,
      "' yet; the workflow will fail until it does.",
      call. = FALSE
    )
  }
  if (is.null(renv)) renv <- file.exists(file.path(path, "renv.lock"))
  stopifnot(is.logical(renv), length(renv) == 1L, !is.na(renv))

  tpl <- system.file("templates", "github_actions_audit.yml",
    package = "reproducr"
  )
  if (!nzchar(tpl)) stop("Workflow template not found.", call. = FALSE)
  txt <- paste(readLines(tpl, warn = FALSE), collapse = "\n")

  renv_step <- if (renv) {
    paste0(
      "\n      - uses: r-lib/actions/setup-renv@v2\n"
    )
  } else {
    ""
  }
  source_step <- if (!is.null(outputs) || renv) {
    sprintf("            source('%s')\n\n", script)
  } else {
    ""
  }
  drift_step <- ""
  drift_arg <- ""
  extra <- ""
  if (!is.null(outputs)) {
    drift_step <- paste0(
      "            if (file.exists('.reproducr.rds')) {\n",
      "              drift <- check_drift(", outputs, ", against = 'latest')\n",
      "            } else {\n",
      "              drift <- NULL\n",
      "            }\n",
      "            certify(", outputs, ",\n",
      "                    tag = paste0('ci-', format(Sys.time(), '%Y%m%d-%H%M%S')),\n",
      "                    script = '", script, "')\n"
    )
    drift_arg <- "drift = drift, "
    extra <- " .reproducr.rds"
  }
  # `source()` is only needed when outputs must exist; keep audit-only simple
  if (is.null(outputs)) source_step <- ""

  schedule_block <- if (is.null(schedule)) {
    ""
  } else {
    sprintf("  schedule:\n    - cron: '%s'   # UTC\n", schedule)
  }

  fill <- c(
    BRANCH = branch, SCRIPT = script,
    R_VERSION = if (renv) "renv" else "release",
    RENV = if (renv) "TRUE" else "FALSE",
    RENV_STEP = renv_step, SOURCE_STEP = source_step,
    DRIFT_STEP = drift_step, DRIFT_ARG = drift_arg, EXTRA_FILES = extra
  )
  txt <- sub("{{SCHEDULE}}\n", schedule_block, txt, fixed = TRUE)
  for (k in names(fill)) {
    txt <- gsub(paste0("{{", k, "}}"), fill[[k]], txt, fixed = TRUE)
  }

  dest_dir <- file.path(path, ".github", "workflows")
  dir.create(dest_dir, recursive = TRUE, showWarnings = FALSE)
  dest <- file.path(dest_dir, "reproducr-audit.yml")
  if (file.exists(dest) && !overwrite) {
    stop("'", dest, "' already exists. Use `overwrite = TRUE` to replace it.",
      call. = FALSE
    )
  }
  writeLines(strsplit(txt, "\n", fixed = TRUE)[[1L]], dest)

  readme <- file.path(path, "README.md")
  if (file.exists(readme)) {
    lines <- readLines(readme, warn = FALSE)
    if (!any(grepl("^\\[!\\[reproducibility\\]", lines))) {
      badge <- paste0(
        "[![reproducibility](https://img.shields.io/badge/",
        "reproducibility-unknown-lightgrey)](https://reprostats.org/reproducr/)"
      )
      start <- grep("<!-- badges: start -->", lines, fixed = TRUE)
      lines <- if (length(start)) {
        append(lines, badge, after = start[[1L]])
      } else {
        c(badge, "", lines)
      }
      writeLines(lines, readme)
    }
  }
  message(
    "reproducr: wrote ", dest, ". Commit and push it; the badge in README.md ",
    "updates on the next run."
  )
  invisible(dest)
}
