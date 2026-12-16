# Internal utilities for reproducr
# Not exported. All helpers prefixed with . to signal internal use.

#' @importFrom stats setNames
#' @importFrom tools md5sum
#' @importFrom utils file_test packageVersion available.packages packageDescription
NULL

# ---- hashing ----------------------------------------------------------------

#' Hash an R object to a stable string
#'
#' Uses `digest::digest()` (SHA-256) over the full serialised object. `digest`
#' is a hard dependency (Imports): a weaker, partial-content fallback was
#' removed in 0.2.1 because it could miss changes beyond the first few hundred
#' bytes of a serialised object, silently reporting "no drift".
#'
#' @param obj Any R object.
#' @return A character string representing the hash.
#' @noRd
.hash_object <- function(obj) {
  digest::digest(obj, algo = "sha256")
}

# ---- certification file I/O -------------------------------------------------

#' Load certification records from disk
#' @noRd
.load_certs <- function(file) {
  rds_path <- .cert_path(file)
  if (!file.exists(rds_path)) {
    return(list())
  }
  tryCatch(readRDS(rds_path), error = function(e) {
    warning("reproducr: could not read certification file '", rds_path,
      "': ", conditionMessage(e),
      call. = FALSE
    )
    list()
  })
}

#' Save certification records to disk
#' @noRd
.save_certs <- function(certs, file) {
  rds_path <- .cert_path(file)
  dir.create(dirname(rds_path), showWarnings = FALSE, recursive = TRUE)
  saveRDS(certs, rds_path)
  invisible(rds_path)
}

#' Resolve the actual path of the .rds certification store
#' @noRd
.cert_path <- function(file) paste0(file, ".rds")

# ---- file collection --------------------------------------------------------

#' Collect R-ish source files from a path (file or directory)
#' @noRd
.collect_r_files <- function(path) {
  if (utils::file_test("-f", path)) {
    return(path)
  }
  all_files <- list.files(path, recursive = TRUE, full.names = TRUE)
  r_files <- all_files[grepl("\\.(R|Rmd|qmd|r)$", all_files, perl = TRUE)]
  # Exclude renv library and common non-analysis dirs
  r_files[!grepl("/(renv|packrat|node_modules|\\.[^/]+)/", r_files, perl = TRUE)]
}

# ---- renv integration -------------------------------------------------------

#' Check whether an renv.lock file is present in `root`
#' @noRd
.renv_lock_exists <- function(root = getwd()) {
  file.exists(file.path(root, "renv.lock"))
}

#' Locate the renv.lock governing a script or directory
#'
#' Walks upwards from `start` (the audited script's directory) looking for
#' `renv.lock`, the same way renv discovers a project root. If none is found
#' above `start`, the same search is repeated from the working directory.
#'
#' @param start Path to a file or directory.
#' @return The path to `renv.lock`, or `NULL` if none is found.
#' @noRd
.find_renv_lock <- function(start = getwd()) {
  .search_up <- function(from) {
    d <- tryCatch(normalizePath(from, mustWork = TRUE), error = function(e) NULL)
    if (is.null(d)) {
      return(NULL)
    }
    if (!dir.exists(d)) d <- dirname(d)
    repeat {
      candidate <- file.path(d, "renv.lock")
      if (file.exists(candidate)) {
        return(candidate)
      }
      parent <- dirname(d)
      if (identical(parent, d)) {
        return(NULL)
      }
      d <- parent
    }
  }
  found <- .search_up(start)
  if (is.null(found)) found <- .search_up(getwd())
  found
}

#' Parse renv.lock and return a named list of pkg -> version
#'
#' Accepts either a directory path (appends "renv.lock") or a direct path
#' to a lockfile. Returns NULL invisibly if the file does not exist or
#' cannot be parsed.
#'
#' @noRd
.parse_renv_lock <- function(root = getwd()) {
  # Accept direct file path or directory
  lock_path <- if (grepl("\\.lock$", root, ignore.case = TRUE)) {
    root
  } else {
    file.path(root, "renv.lock")
  }

  # Return NULL for missing or empty files
  if (!file.exists(lock_path)) {
    return(NULL)
  }
  if (file.info(lock_path)$size == 0L) {
    return(NULL)
  }

  # Use jsonlite if available -- handles all renv.lock formats reliably
  if (requireNamespace("jsonlite", quietly = TRUE)) {
    lock <- tryCatch(
      jsonlite::fromJSON(lock_path, simplifyVector = FALSE),
      error = function(e) NULL
    )
    if (is.null(lock)) {
      return(NULL)
    }
    pkgs <- lock[["Packages"]]
    if (is.null(pkgs) || length(pkgs) == 0L) {
      return(list())
    }
    versions <- lapply(pkgs, function(p) p[["Version"]])
    return(versions[!sapply(versions, is.null)])
  }

  # Fallback: regex restricted to the Packages block only.
  # The R block at the top also has a "Version" field which previously
  # caused a length mismatch between pkgs and vers.
  lock_text <- tryCatch(
    paste(readLines(lock_path, warn = FALSE), collapse = "\n"),
    error = function(e) NULL
  )
  if (is.null(lock_text)) {
    return(NULL)
  }

  # Strip everything before the first package entry
  pkg_start <- regexpr('"Packages"\\s*:', lock_text, perl = TRUE)
  if (pkg_start == -1L) {
    return(list())
  }
  pkg_block <- substring(lock_text, pkg_start)

  pkg_matches <- gregexpr('"Package":\\s*"([^"]+)"', pkg_block, perl = TRUE)
  ver_matches <- gregexpr('"Version":\\s*"([^"]+)"', pkg_block, perl = TRUE)

  pkgs <- gsub('"Package":\\s*"([^"]+)"', "\\1",
    regmatches(pkg_block, pkg_matches)[[1]],
    perl = TRUE
  )
  vers <- gsub('"Version":\\s*"([^"]+)"', "\\1",
    regmatches(pkg_block, ver_matches)[[1]],
    perl = TRUE
  )

  if (length(pkgs) != length(vers) || length(pkgs) == 0L) {
    return(list())
  }
  setNames(as.list(vers), pkgs)
}

#' Resolve package versions: renv.lock if available, else installed library
#'
#' The returned list carries a `"source"` attribute, either `"renv.lock"` or
#' `"installed"`, recording where the versions actually came from.
#' @param root Directory (or file) to start the `renv.lock` search from.
#' @noRd
.resolve_pkg_versions <- function(use_renv = TRUE, verbose = TRUE,
                                  root = getwd()) {
  lock_path <- if (use_renv) .find_renv_lock(root) else NULL
  if (!is.null(lock_path)) {
    versions <- tryCatch(.parse_renv_lock(lock_path), error = function(e) list())
    if (length(versions) > 0) {
      if (verbose) {
        message(
          "reproducr: reading package versions from ", lock_path, " (",
          length(versions), " packages)"
        )
      }
      attr(versions, "source") <- "renv.lock"
      return(versions)
    }
    if (verbose) {
      message(
        "reproducr: renv.lock found but could not be parsed, ",
        "falling back to installed library"
      )
    }
  }

  # Use find.package() to list installed packages, then packageDescription()
  # for versions. Avoids the slow installed.packages() call.
  lib_paths <- .libPaths()
  pkg_dirs <- unlist(lapply(lib_paths, function(lp) {
    list.dirs(lp, full.names = FALSE, recursive = FALSE)
  }))
  pkg_dirs <- unique(pkg_dirs[nchar(pkg_dirs) > 0L])

  versions <- setNames(
    lapply(pkg_dirs, function(pkg) {
      tryCatch(
        as.character(utils::packageVersion(pkg)),
        error = function(e) NULL
      )
    }),
    pkg_dirs
  )
  versions <- versions[!sapply(versions, is.null)]

  if (verbose) {
    message(
      "reproducr: resolved versions for ", length(versions),
      " installed packages"
    )
  }
  attr(versions, "source") <- "installed"
  versions
}

# ---- version comparison -----------------------------------------------------

#' Return TRUE if `installed` version sits in the half-open risk window
#' (from_ver, to_ver] -- i.e., the breaking change was introduced in to_ver.
#' @noRd
.version_in_window <- function(installed, from_ver, to_ver) {
  tryCatch(
    {
      iv <- package_version(as.character(installed))
      fv <- package_version(as.character(from_ver))
      tv <- package_version(as.character(to_ver))
      iv > fv && iv <= tv
    },
    error = function(e) FALSE
  )
}

# ---- OS detection -----------------------------------------------------------

#' Return a short OS description string
#' @noRd
.get_os <- function() {
  si <- tryCatch(Sys.info(), error = function(e) NULL)
  if (!is.null(si)) {
    paste(si[["sysname"]], si[["release"]])
  } else {
    .Platform$OS.type
  }
}

# ---- text utilities ---------------------------------------------------------

#' Word-wrap a string for console output
#' @noRd
.wrap_text <- function(text, width = 72, indent = "") {
  words <- strsplit(as.character(text), " ", fixed = TRUE)[[1]]
  lines <- character(0)
  current <- ""
  for (w in words) {
    candidate <- if (nchar(current) == 0L) w else paste(current, w)
    if (nchar(candidate) > width && nchar(current) > 0L) {
      lines <- c(lines, current)
      current <- w
    } else {
      current <- candidate
    }
  }
  if (nchar(current) > 0L) lines <- c(lines, current)
  paste(lines, collapse = paste0("\n", indent))
}

#' Map risk level string to integer for sorting
#' @noRd
.risk_int <- function(risk) {
  c(high = 3L, medium = 2L, low = 1L)[risk]
}

#' Pad a string to a fixed width
#' @noRd
.pad <- function(s, width) {
  s <- as.character(s)
  pad <- width - nchar(s)
  if (pad > 0) paste0(s, strrep(" ", pad)) else s
}
