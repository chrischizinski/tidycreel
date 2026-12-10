# Release helpers: the mechanical half of a CRAN release. Run from the ROOT of
# the main checkout, through just or in an R session:
#
#   just release-prep 9.0.0 "Fish Name"                # cut cran-9.0.0 from main
#   just release-prep 8.0.2 "" origin/cran-8.0.1       # patch: from the CRAN line
#   just release-check                                 # --as-cran + guard dry run
#   source("scripts/cran-submit.R"); cran_submit()     # YOU, interactively
#   just release-accepted 9.0.0                        # after CRAN publishes it
#
# The process these implement -- cadence, when a patch is allowed, which steps
# stay human -- is in CONTRIBUTING.md under "Releases".
#
# WHY THIS EXISTS
#
# Every step below was done by hand from notes until 8.0.1, and the hand
# process had failed in ways no gate catches: CITATION.cff named the previous
# release for a whole cycle (nothing reads it), CRAN-SUBMISSION was never
# written because devtools skips it inside a git worktree, and a tag was placed
# on a commit CRAN never received. These helpers do only what is deterministic.
# Writing cran-comments.md, consolidating NEWS headings, choosing the fish name
# and submitting stay with a person; where a helper finds one of those
# undone, it refuses or says so rather than guessing.

release_git <- function(path, ...) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(path), ...), stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  if (!is.null(status) && status != 0L) {
    stop("git ", paste(c(...), collapse = " "), " failed:\n", paste(out, collapse = "\n"), call. = FALSE)
  }
  out
}

release_refuse <- function(...) stop("Refusing: ", ..., call. = FALSE)

release_check_version <- function(version) {
  if (!grepl("^[0-9]+[.][0-9]+[.][0-9]+$", version)) {
    release_refuse("'", version, "' is not a release version (x.y.z).")
  }
}

# The lines of NEWS.md from `heading_rx` to the line before the next top-level
# heading, as a list(start, end) of line numbers, or NULL.
release_news_section <- function(news, heading_rx) {
  start <- grep(heading_rx, news)[1]
  if (is.na(start)) return(NULL)
  later <- grep("^# ", news)
  later <- later[later > start]
  end <- if (length(later)) later[1] - 1L else length(news)
  list(start = start, end = end)
}

release_version_rx <- function(version) {
  paste0("^# tidycreel ", gsub(".", "[.]", version, fixed = TRUE), "( |$)")
}

# Split section lines into blocks: each `## ` heading and each `* ` bullet, with
# the lines that follow it up to the next heading or bullet.
release_news_blocks <- function(lines) {
  starts <- grep("^(## |[*] )", lines)
  if (!length(starts)) return(list(head = lines, blocks = list()))
  ends <- c(starts[-1] - 1L, length(lines))
  list(
    head = lines[seq_len(starts[1] - 1L)],
    blocks = Map(function(s, e) lines[s:e], starts, ends)
  )
}

release_norm <- function(block) gsub("\\s+", " ", trimws(paste(block, collapse = " ")))

release_dup_headings <- function(lines) {
  h <- grep("^## ", lines, value = TRUE)
  unique(h[duplicated(h)])
}

# The newest NEWS section that has a tag must still match NEWS.md at that tag.
# The development section had no `## Breaking changes` heading, so five entries
# merged after 8.0.0 were filed under 8.0.0's own: they would have shipped as
# history rather than news, and the release notes would have missed them.
# Found by the first dry run of release_accepted(); this refuses the next one.
release_check_released_section <- function(news, path) {
  heads <- grep("^# tidycreel [0-9]+[.][0-9]+[.][0-9]+", news)
  for (h in heads) {
    v <- regmatches(news[h], regexpr("[0-9]+[.][0-9]+[.][0-9]+", news[h]))
    tag <- paste0("v", v)
    if (!length(release_git(path, "tag", "--list", tag))) next
    then <- release_git(path, "show", paste0(tag, ":NEWS.md"))
    norm_sec <- function(x) {
      s <- release_news_section(x, release_version_rx(v))
      vapply(release_news_blocks(x[(s$start + 1L):s$end])$blocks, release_norm, "")
    }
    extra <- setdiff(norm_sec(news), norm_sec(then))
    extra <- extra[grepl("^[*] ", extra)]
    if (length(extra)) {
      release_refuse("NEWS ", v, " has ", length(extra), " entr", if (length(extra) == 1) "y" else "ies",
                     " that are not in NEWS.md at ", tag, "; move them to the section being released:\n",
                     paste0("  ", substr(extra, 1, 100), collapse = "\n"))
    }
    return(invisible(v))
  }
  invisible(NULL)
}

#' Cut a release branch in the submit worktree and stamp the version.
#'
#' Leaves the changes UNCOMMITTED for review. cran-comments.md is not written:
#' it is the one document CRAN reads, and it needs a person.
release_prep <- function(version, name = "", from = "origin/main",
                         path = "~/Dev/tidycreel-submit") {
  release_check_version(version)
  path <- normalizePath(path, mustWork = TRUE)
  patch <- !grepl("[.]0$", version)
  if (!patch && !nzchar(name)) {
    release_refuse("a minor or major release needs a fish name (see data-raw/generate_fish_names.R).")
  }
  if (length(release_git(path, "status", "--porcelain")) > 0L) {
    release_refuse("'", path, "' has uncommitted or untracked files.")
  }
  branch <- paste0("cran-", version)
  release_git(path, "fetch", "--quiet", "origin")
  if (length(release_git(path, "ls-remote", "--heads", "origin", branch)) > 0L ||
      length(release_git(path, "branch", "--list", branch)) > 0L) {
    release_refuse("branch ", branch, " already exists.")
  }
  release_check_released_section(release_git(path, "show", paste0(from, ":NEWS.md")), path)
  release_git(path, "switch", "--quiet", "--no-track", "-c", branch, from)

  desc_file <- file.path(path, "DESCRIPTION")
  desc <- readLines(desc_file)
  desc <- sub("^Version: .*$", paste0("Version: ", version), desc)
  writeLines(desc, desc_file)

  # The prep date, kept on the release branch and its tag: CITATION.cff is
  # .Rbuildignore'd, so CRAN never sees it. release_accepted() writes CRAN's
  # publication date into main's copy, which is the one GitHub's "Cite this
  # repository" reads.
  cff_file <- file.path(path, "CITATION.cff")
  cff <- readLines(cff_file)
  cff <- sub("^version: .*$", paste0("version: ", version), cff)
  cff <- sub("^date-released: .*$", paste0("date-released: ", Sys.Date()), cff)
  writeLines(cff, cff_file)

  news_file <- file.path(path, "NEWS.md")
  news <- readLines(news_file)
  heading <- paste0("# tidycreel ", version, if (nzchar(name)) paste0(' "', name, '"'))
  if (identical(news[1], "# tidycreel (development version)")) {
    news[1] <- heading
  } else {
    # Cut from a CRAN branch: the fixes arrive by cherry-pick, and their NEWS
    # entries with them. The heading goes in now; release_check() refuses while
    # it has no entries.
    news <- c(heading, "", "## Bug fixes", "", news)
  }
  writeLines(news, news_file)

  sec <- release_news_section(news, release_version_rx(version))
  dups <- release_dup_headings(news[sec$start:sec$end])
  if (length(dups)) {
    message("NEWS ", version, " repeats headings -- consolidate them by hand, then count `* ` bullets before and after: ",
            paste(dups, collapse = ", "))
  }
  message("\nOn ", branch, " in ", path, " (uncommitted):")
  cat(release_git(path, "diff", "--stat"), sep = "\n")
  steps <- c(if (patch) "cherry-pick the fixes and resolve their NEWS entries under the new heading",
             paste0("rewrite cran-comments.md for ", version),
             paste0("commit, push ", branch, ", and run `just release-check`"))
  message("\nNext, by hand:\n", paste0("  ", seq_along(steps), ". ", steps, collapse = "\n"))
  invisible(branch)
}

#' Everything that can be checked before submission, in the submit worktree.
release_check <- function(path = "~/Dev/tidycreel-submit") {
  path <- normalizePath(path, mustWork = TRUE)
  version <- unname(read.dcf(file.path(path, "DESCRIPTION"), fields = "Version")[1, 1])
  release_check_version(version)

  news <- readLines(file.path(path, "NEWS.md"))
  sec <- release_news_section(news, release_version_rx(version))
  if (is.null(sec) || sec$start != 1L) release_refuse("NEWS.md does not start with a ", version, " heading.")
  if (!any(grepl("^[*] ", news[sec$start:sec$end]))) release_refuse("the NEWS ", version, " section has no entries.")
  dups <- release_dup_headings(news[sec$start:sec$end])
  if (length(dups)) release_refuse("NEWS ", version, " repeats headings: ", paste(dups, collapse = ", "))
  release_check_released_section(news, path)

  cff <- readLines(file.path(path, "CITATION.cff"))
  if (!paste0("version: ", version) %in% cff) release_refuse("CITATION.cff does not say version ", version, ".")

  # The guard first: it is fast, and it refuses an unpushed or dirty branch
  # before twenty minutes go into a check of the wrong commit.
  source(file.path("scripts", "cran-submit.R"), local = TRUE)
  cran_submit(path, dry_run = TRUE)

  res <- rcmdcheck::rcmdcheck(path, args = "--as-cran", error_on = "never", quiet = TRUE,
                              env = c("_R_CHECK_FORCE_SUGGESTS_" = "false"))
  cat("\n--as-cran:", length(res$errors), "errors |", length(res$warnings), "warnings |",
      length(res$notes), "notes\n")
  for (n in c(res$errors, res$warnings, res$notes)) cat("\n", n, "\n", sep = "")
  if (length(res$errors) || length(res$warnings)) {
    release_refuse("R CMD check --as-cran must give 0 errors and 0 warnings.")
  }
  message("\nEvery NOTE above must be explained in cran-comments.md. Then: devtools::check_win_devel(\"",
          path, "\"), record its result in cran-comments.md, push, and submit with cran_submit().")
  invisible(res)
}

# GitHub's size limits, in characters. Above them the API answers HTTP 422 and
# creates nothing. The 9.0.0 NEWS section alone was 156,166 characters (#748).
release_limits <- list(release = 125000L, discussion = 65536L)

# Run gh with stdout and stderr kept apart. gh writes hints to stderr -- `gh
# api repos/OWNER/REPO/pulls/N` adds "hint: if you need to wait for this pull
# request ..." -- and merged into stdout that hint broke the JSON parse of the
# board step for 9.0.0 (#748).
release_gh <- function(...) {
  err_file <- tempfile()
  on.exit(unlink(err_file))
  out <- suppressWarnings(system2("gh", shQuote(c(...)), stdout = TRUE, stderr = err_file))
  status <- attr(out, "status")
  err <- if (file.exists(err_file)) readLines(err_file, warn = FALSE) else character()
  list(ok = is.null(status) || identical(as.integer(status), 0L),
       out = paste(out, collapse = "\n"), err = paste(err, collapse = "\n"))
}

release_gh_json <- function(...) {
  r <- release_gh(...)
  if (!r$ok) stop("gh ", paste(c(...)[1:2], collapse = " "), " failed: ", r$err, call. = FALSE)
  jsonlite::fromJSON(r$out, simplifyVector = FALSE)
}

# A text file as one string with LF line ends and no trailing newline. The
# discussion body is measured AND sent in this form, so a file at the limit
# plus a trailing newline or CRLF line ends cannot pass the check and then be
# refused by GitHub after the release is out.
release_read_text <- function(file, what) {
  if (!file.exists(file)) release_refuse(what, " '", file, "' does not exist.")
  paste(readLines(file, warn = FALSE), collapse = "\n")
}

# GitHub's anchor for a markdown heading: lower case, punctuation other than
# `-` and `_` dropped, spaces to hyphens. In NEWS.md at the release tag the
# released section comes first, so the first heading of a name is its own.
release_anchor <- function(heading) {
  x <- tolower(trimws(sub("^#+", "", heading)))
  gsub(" ", "-", gsub("[^a-z0-9 _-]", "", x))
}

# Release notes from a NEWS section (its `# ` heading first), cut to fit
# `limit`. Whole `## ` subsections give way to one line linking the same
# heading in NEWS.md at the tag: bug fixes first, then new features, then any
# other, breaking changes last, because they are what a reader of the release
# must not miss. NULL when even that does not fit. `reserve` keeps room for the
# discussion link that release_discussion() puts on top.
release_notes_body <- function(section, news_url, limit = release_limits$release, reserve = 0L) {
  lines <- section[-1]
  footer <- sprintf("Full notes: [NEWS.md](%s).", news_url)
  starts <- grep("^## ", lines)
  pre <- if (length(starts)) lines[seq_len(starts[1] - 1L)] else lines
  subs <- Map(function(s, e) lines[s:e], starts, c(starts[-1] - 1L, length(lines))[seq_along(starts)])
  parts <- c(list(pre), subs)
  build <- function(p) paste(c(unlist(p), footer), collapse = "\n")
  fits <- function(p) nchar(build(p)) + reserve <= limit
  shortened <- character()
  if (!fits(parts)) {
    name <- vapply(subs, function(x) trimws(sub("^## ", "", x[1])), "")
    rank <- ifelse(name == "Bug fixes", 1L, ifelse(name == "New features", 2L,
                   ifelse(name == "Breaking changes", 4L, 3L)))
    for (i in order(rank, seq_along(rank))) {
      n <- sum(grepl("^[*] ", subs[[i]]))
      parts[[i + 1L]] <- c(subs[[i]][1], "",
                           sprintf("%d entr%s, too many for a GitHub release: see [%s in NEWS.md](%s#%s).",
                                   n, if (n == 1L) "y" else "ies", name[i], news_url,
                                   release_anchor(subs[[i]][1])), "")
      shortened <- c(shortened, name[i])
      if (fits(parts)) break
    }
    if (!fits(parts)) return(NULL)
  }
  list(body = build(parts), shortened = shortened)
}

# Did an item closed at `closed_at` ship in a release whose branch left main at
# `cut`? Closed by then: yes. Closed later: only when the commit that closed it
# is in the release branch. A "closes #N" merge closes its issue a second or
# two after the merge commit's own time, so the time rule alone left #696 out
# of 9.0.0, though its fix (#746) was the cut commit itself (#748).
release_item_shipped <- function(closed_at, cut, closer_sha, in_release) {
  if (closed_at <= cut) return(TRUE)
  !is.null(closer_sha) && !is.na(closer_sha) && nzchar(closer_sha) && isTRUE(in_release(closer_sha))
}

# The commit that closed an issue: the merge commit of the pull request that
# closed it, or the commit itself. The REST `closed` event has commit_id NULL
# for a PR-closed issue (checked on #696), so this asks GraphQL. NULL when the
# issue was closed by hand.
release_issue_closer <- function(repository, number) {
  own <- strsplit(repository, "/", fixed = TRUE)[[1]]
  q <- sprintf(paste0('{repository(owner:"%s",name:"%s"){issue(number:%s){timelineItems(',
                      'itemTypes:[CLOSED_EVENT],last:1){nodes{... on ClosedEvent{closer{__typename ',
                      '... on PullRequest{mergeCommit{oid}} ... on Commit{oid}}}}}}}}'), own[1], own[2], number)
  r <- release_gh("api", "graphql", "-f", paste0("query=", q))
  if (!r$ok) {
    message("  Could not look up what closed ", repository, "#", number, " (gh said: ", r$err,
            "); it is left in Done. Check it and move it by hand if it shipped.")
    return(NULL)
  }
  nodes <- jsonlite::fromJSON(r$out, simplifyVector = FALSE)$data$repository$issue$timelineItems$nodes
  if (!length(nodes) || is.null(nodes[[1]]$closer)) return(NULL)
  cl <- nodes[[1]]$closer
  if (identical(cl$`__typename`, "PullRequest")) cl$mergeCommit$oid else cl$oid
}

#' Post the release to the repository's Discussions, in `category`, and link the
#' discussion from the top of the GitHub release notes.
#'
#' The body is `discussion_file`, written by a person: a short summary of what
#' changes users' numbers, as in the [CRAN] email, never the NEWS section, which
#' would not fit (a discussion holds 65,536 characters). Idempotent: a
#' discussion with the same title is reused and an existing link is left alone,
#' so it is safe to run again after a failure.
release_discussion <- function(version, discussion_file, repo = "chrischizinski/tidycreel",
                               category = "Announcements", dry_run = FALSE) {
  release_check_version(version)
  tag <- paste0("v", version)
  body <- release_read_text(discussion_file, "discussion_file")
  if (nchar(body) > release_limits$discussion) {
    release_refuse("discussion_file is ", nchar(body), " characters; a GitHub discussion holds ",
                   release_limits$discussion, ". Post a summary and link the release.")
  }
  if (dry_run) {
    message("[dry run] would post a ", nchar(body), "-character discussion in '", category,
            "' and link it from the ", tag, " release notes.")
    return(invisible(NULL))
  }
  rel <- release_gh_json("api", sprintf("repos/%s/releases/tags/%s", repo, tag))
  rel_body <- if (is.null(rel$body)) "" else rel$body
  title <- paste(rel$name, "is on CRAN")
  own <- strsplit(repo, "/", fixed = TRUE)[[1]]
  q <- sprintf(paste0('{repository(owner:"%s",name:"%s"){id discussionCategories(first:25){nodes{id name}} ',
                      'discussions(first:50,orderBy:{field:CREATED_AT,direction:DESC}){nodes{number title url}}}}'),
               own[1], own[2])
  info <- release_gh_json("api", "graphql", "-f", paste0("query=", q))$data$repository
  cat_node <- Filter(function(x) identical(x$name, category), info$discussionCategories$nodes)
  if (length(cat_node) != 1L) release_refuse("no Discussions category named '", category, "' in ", repo, ".")
  found <- Filter(function(x) identical(x$title, title), info$discussions$nodes)
  if (length(found)) {
    d <- found[[1]]
    message("Discussion #", d$number, " already exists; left alone.")
  } else {
    body_file <- tempfile(fileext = ".md")
    on.exit(unlink(body_file), add = TRUE)
    writeLines(body, body_file, sep = "", useBytes = TRUE)
    m <- paste0("mutation($r:ID!,$c:ID!,$t:String!,$b:String!){createDiscussion(input:",
                "{repositoryId:$r,categoryId:$c,title:$t,body:$b}){discussion{number url}}}")
    d <- release_gh_json("api", "graphql", "-f", paste0("query=", m), "-f", paste0("r=", info$id),
                         "-f", paste0("c=", cat_node[[1]]$id), "-f", paste0("t=", title),
                         "-F", paste0("b=@", body_file))$data$createDiscussion$discussion
    message("Posted discussion ", d$url)
  }
  if (grepl(d$url, rel_body, fixed = TRUE)) {
    message("The ", tag, " release notes already link it.")
  } else {
    new_body <- paste0(sprintf("Questions and discussion: [#%s](%s).", d$number, d$url), "\n\n", rel_body)
    if (nchar(new_body) > release_limits$release) {
      message("Not linked from the release notes: they would exceed ", release_limits$release,
              " characters. Add the link by hand.")
    } else {
      json <- tempfile(fileext = ".json")
      jsonlite::write_json(list(body = new_body), json, auto_unbox = TRUE)
      r <- release_gh("api", "-X", "PATCH", sprintf("repos/%s/releases/%s", repo, rel$id), "--input", json)
      if (!r$ok) stop("could not link the discussion from the release notes: ", r$err, call. = FALSE)
      message("Linked it from the top of the ", tag, " release notes.")
    }
  }
  invisible(d$url)
}

#' After CRAN publishes `version`: tag the submitted commit, publish the GitHub
#' release, and bring main's NEWS, DESCRIPTION, CITATION.cff and CRAN-SUBMISSION
#' up to date on a new branch, UNCOMMITTED for review.
#'
#' Idempotent for the tag and the release: an existing one is reported, never
#' replaced. `dry_run = TRUE` skips the CRAN check and every push and API call.
#'
#' The release notes are the NEWS section, with whole subsections replaced by
#' links when it is too long for GitHub; `notes_file` replaces them outright.
#' `discussion_file`, when given, is posted with release_discussion(). Both
#' lengths are checked before the tag is pushed.
release_accepted <- function(version, main_path = ".", notes_file = NULL, discussion_file = NULL,
                             main_ref = "origin/main", dry_run = FALSE, repo = "chrischizinski/tidycreel") {
  release_check_version(version)
  main_path <- normalizePath(main_path, mustWork = TRUE)
  branch <- paste0("cran-", version)
  tag <- paste0("v", version)

  published <- as.character(Sys.Date())
  if (!dry_run) {
    page <- readLines(sprintf("https://cran.r-project.org/web/packages/%s/index.html", basename(repo)), warn = FALSE)
    field <- function(label) {
      i <- grep(paste0("<td>", label, ":</td>"), page)[1]
      if (is.na(i)) return(NA_character_)
      gsub("<[^>]+>|\\s", "", page[i + 1L])
    }
    on_cran <- field("Version")
    if (!identical(on_cran, version)) {
      release_refuse("CRAN shows version ", on_cran, ", not ", version, ". Run this once it is published.")
    }
    published <- field("Published")
  }

  release_git(main_path, "fetch", "--quiet", "--tags", "origin")
  commit <- release_git(main_path, "rev-parse", paste0("origin/", branch))
  at <- function(file) release_git(main_path, "show", paste0(commit, ":", file))
  desc_v <- sub("^Version: ", "", grep("^Version: ", at("DESCRIPTION"), value = TRUE))
  if (!identical(desc_v, version)) release_refuse("origin/", branch, " has DESCRIPTION version ", desc_v, ".")

  rel_news <- at("NEWS.md")
  sec <- release_news_section(rel_news, release_version_rx(version))
  if (is.null(sec)) release_refuse("origin/", branch, " NEWS.md has no ", version, " heading.")
  heading <- rel_news[sec$start]
  section <- rel_news[sec$start:sec$end]
  title <- sub("^# ", "", heading)

  # Release notes, checked before anything is pushed: for 9.0.0 the tag went out
  # and then GitHub refused the 156,166-character notes (#748).
  news_url <- sprintf("https://github.com/%s/blob/%s/NEWS.md", repo, tag)
  reserve <- if (is.null(discussion_file)) 0L else 200L
  if (is.null(notes_file)) {
    notes <- release_notes_body(section, news_url, reserve = reserve)
    if (is.null(notes)) {
      release_refuse("the NEWS ", version, " section does not fit in GitHub release notes (",
                     release_limits$release, " characters) even with every subsection linked; ",
                     "write them by hand and pass notes_file.")
    }
    body <- notes$body
    if (length(notes$shortened)) {
      message("Release notes: the NEWS section is over GitHub's ", release_limits$release,
              "-character limit, so these subsections are linked, not listed: ",
              paste(notes$shortened, collapse = ", "), ".")
    }
  } else {
    body <- release_read_text(notes_file, "notes_file")
    if (nchar(body) + reserve > release_limits$release) {
      release_refuse("notes_file is ", nchar(body), " characters; GitHub release notes hold ",
                     release_limits$release, if (reserve) " less room for the discussion link" else "", ".")
    }
  }
  if (!is.null(discussion_file)) {
    n <- nchar(release_read_text(discussion_file, "discussion_file"))
    if (n > release_limits$discussion) {
      release_refuse("discussion_file is ", n, " characters; a GitHub discussion holds ",
                     release_limits$discussion, ".")
    }
  }

  # Before anything is pushed: main must be clean and its NEWS sound, to be
  # updated after. A dirty checkout used to be found only after the tag, the
  # release and the board had all gone out.
  if (length(release_git(main_path, "status", "--porcelain", "--untracked-files=no")) > 0L) {
    release_refuse("'", main_path, "' has uncommitted changes to tracked files; nothing was pushed.")
  }
  release_check_released_section(release_git(main_path, "show", paste0(main_ref, ":NEWS.md")), main_path)

  # Tag ----------------------------------------------------------------------
  existing <- release_git(main_path, "ls-remote", "--tags", "origin", tag)
  if (length(existing)) {
    message("Tag ", tag, " already on origin; left alone.")
  } else if (dry_run) {
    message("[dry run] would tag ", tag, " on ", substr(commit, 1, 8), ' as "', title, '" and push it.')
  } else {
    release_git(main_path, "tag", "-a", tag, commit, "-m", shQuote(title))
    release_git(main_path, "push", "origin", tag)
    message("Tagged ", tag, " on ", substr(commit, 1, 8), ".")
  }

  # GitHub release -----------------------------------------------------------
  have_release <- !dry_run && identical(
    suppressWarnings(system2("gh", c("api", sprintf("repos/%s/releases/tags/%s", repo, tag), "--silent"),
                             stdout = FALSE, stderr = FALSE)), 0L)
  if (have_release) {
    message("GitHub release ", tag, " already exists; left alone.")
  } else if (dry_run) {
    message("[dry run] would publish GitHub release '", title, "' (", nchar(body), " chars), marked Latest.")
  } else {
    # `gh release create` is hook-blocked here; the API takes a JSON file.
    json <- tempfile(fileext = ".json")
    jsonlite::write_json(list(tag_name = tag, name = title,
                              body = body, draft = FALSE, prerelease = FALSE, make_latest = "true"),
                         json, auto_unbox = TRUE)
    r <- release_gh("api", "-X", "POST", sprintf("repos/%s/releases", repo),
                    "--input", json, "--jq", ".html_url")
    if (!r$ok) {
      release_refuse("GitHub did not create the release; main was not updated. gh said:\n",
                     r$err, "\nRe-run once fixed: the tag is kept and is not re-pushed.")
    }
    message("Published ", r$out)
  }

  # Discussion ---------------------------------------------------------------
  # A failure here leaves the release published; it is reported, not fatal.
  if (is.null(discussion_file)) {
    message("No discussion_file: nothing posted to Discussions. Post later with release_discussion().")
  } else {
    tryCatch(
      release_discussion(version, discussion_file, repo = repo, dry_run = dry_run),
      error = function(e) {
        message("The Discussions step did not finish: ", conditionMessage(e),
                "\nThe release is published. Retry (it reuses a discussion already posted) with:\n",
                '  source("scripts/release.R"); release_discussion("', version, '", "',
                normalizePath(discussion_file), '")')
      }
    )
  }

  # Roadmap board -------------------------------------------------------------
  # Only what was closed before the release branch left main shipped in it.
  cut <- release_git(main_path, "merge-base", paste0("origin/", branch), main_ref)
  cut_time <- release_git(main_path, "show", "-s", "--format=%cI", cut)
  release_board_released(cut_time, cut_sha = commit, path = main_path, dry_run = dry_run)

  # main (checked clean before the tag) ---------------------------------------
  post <- paste0("chore/post-release-", version)
  if (dry_run) {
    message("[dry run] main is updated in the working tree only, on no new branch; `git restore` undoes it.")
  } else {
    release_git(main_path, "switch", "--quiet", "--no-track", "-c", post, main_ref)
  }

  news_file <- file.path(main_path, "NEWS.md")
  news <- readLines(news_file)
  if (!is.null(release_news_section(news, release_version_rx(version)))) {
    message("main's NEWS.md already has a ", version, " section; NEWS left alone.")
  } else {
    dev <- release_news_section(news, "^# tidycreel [(]development version[)]")
    if (is.null(dev) || dev$start != 1L) release_refuse("main's NEWS.md does not start with the development heading.")
    released <- vapply(release_news_blocks(section[-1])$blocks, release_norm, "")
    released <- released[!grepl("^## ", released)]
    parts <- release_news_blocks(news[(dev$start + 1L):dev$end])
    is_bullet <- vapply(parts$blocks, function(b) grepl("^[*] ", b[1]), TRUE)
    shipped <- is_bullet & vapply(parts$blocks, release_norm, "") %in% released
    kept <- parts$blocks[!shipped]
    # Drop a heading left with no bullet under it.
    keep_block <- vapply(seq_along(kept), function(i) {
      if (!grepl("^## ", kept[[i]][1])) return(TRUE)
      nxt <- if (i < length(kept)) kept[[i + 1L]][1] else ""
      grepl("^[*] ", nxt)
    }, TRUE)
    kept <- kept[keep_block]
    new_dev <- c(news[dev$start], parts$head, unlist(kept))
    news <- c(new_dev, if (length(kept)) character() else "", section, news[(dev$end + 1L):length(news)])
    writeLines(news, news_file)
    n_rel <- length(released)
    message("NEWS: ", sum(shipped), " of ", n_rel, " released entries removed from the development section; ",
            sum(is_bullet) - sum(shipped), " remain there. ", version, " section inserted below it.")
    if (sum(shipped) < n_rel) {
      message("  ", n_rel - sum(shipped), " released entr", if (n_rel - sum(shipped) == 1) "y was" else "ies were",
              " not found verbatim on main (written on the release branch?). Check none is duplicated in the dev section.")
    }
  }

  desc_file <- file.path(main_path, "DESCRIPTION")
  desc <- readLines(desc_file)
  current <- sub("^Version: ", "", grep("^Version: ", desc, value = TRUE))
  base <- sub("[.]9[0-9]{3,}$", "", current)
  if (package_version(version) >= package_version(base)) {
    desc <- sub("^Version: .*$", paste0("Version: ", version, ".9000"), desc)
    writeLines(desc, desc_file)
    message("DESCRIPTION: ", current, " -> ", version, ".9000")
  }

  cff_file <- file.path(main_path, "CITATION.cff")
  cff <- readLines(cff_file)
  cff <- sub("^version: .*$", paste0("version: ", version), cff)
  cff <- sub("^date-released: .*$", paste0("date-released: ", published), cff)
  writeLines(cff, cff_file)

  # devtools writes this at submission, except inside a git worktree, where
  # `.git` is a file and it silently skips (8.0.0). Written here instead, so
  # Date is the acceptance run, not the submission; Version and SHA are exact.
  writeLines(c(paste0("Version: ", version),
               paste0("Date: ", format(Sys.time(), "%Y-%m-%d %H:%M:%S", tz = "UTC"), " UTC"),
               paste0("SHA: ", commit)),
             file.path(main_path, "CRAN-SUBMISSION"))

  message("\nmain updated", if (!dry_run) paste0(" on ", post), " (uncommitted):")
  cat(release_git(main_path, "diff", "--stat"), sep = "\n")
  message("Review the NEWS diff, then commit and open the PR.")
  invisible(commit)
}

#' Move roadmap items into "Released (on CRAN)" after a release is accepted.
#'
#' An item in the "Done" column was merged into the development version, which
#' is not the same as shipped: anything closed after the release branch left
#' main is in Done but not in the release. So only items closed at or before
#' `cut_time` (the release branch's merge-base with main) move, plus any item
#' closed later by a commit that is in the release (`cut_sha`, the submitted
#' commit, so a fix made on the release branch itself counts; checked in
#' the checkout at `path`; see release_item_shipped()). A patch release,
#' cut from an older branch, therefore moves nothing new; its cherry-picked
#' fixes are moved by hand. Columns are matched by name prefix ("Done",
#' "Released"), so the labels can be reworded on the board.
release_board_released <- function(cut_time, cut_sha = NULL, path = ".", owner = "chrischizinski",
                                   number = 2, dry_run = FALSE) {
  gh_json <- function(...) {
    r <- release_gh(...)
    if (!r$ok) {
      message("Roadmap board not updated (gh said: ", r$err, "). Move items by hand.")
      return(NULL)
    }
    jsonlite::fromJSON(r$out, simplifyVector = FALSE)
  }
  if (!is.null(cut_sha)) path <- normalizePath(path, mustWork = TRUE)
  in_release <- function(sha) {
    !is.null(cut_sha) && identical(suppressWarnings(system2(
      "git", c("-C", shQuote(path), "merge-base", "--is-ancestor", sha, cut_sha),
      stdout = FALSE, stderr = FALSE)), 0L)
  }
  proj <- gh_json("project", "view", number, "--owner", owner, "--format", "json")
  fields <- gh_json("project", "field-list", number, "--owner", owner, "--format", "json")
  items <- gh_json("project", "item-list", number, "--owner", owner, "--limit", "1000", "--format", "json")
  if (is.null(proj) || is.null(fields) || is.null(items)) return(invisible(NULL))
  status <- Filter(function(f) identical(f$name, "Status"), fields$fields)[[1]]
  opt <- function(prefix) Filter(function(o) startsWith(o$name, prefix), status$options)
  done <- opt("Done"); rel <- opt("Released")
  if (length(done) != 1L || length(rel) != 1L) {
    message("Roadmap board: need exactly one 'Done...' and one 'Released...' status; found ",
            length(done), " and ", length(rel), ". Nothing moved.")
    return(invisible(NULL))
  }
  in_done <- Filter(function(i) identical(i$status, done[[1]]$name) && !is.null(i$content$url), items$items)
  cut <- as.POSIXct(sub("([+-]\\d{2}):(\\d{2})$", "\\1\\2", cut_time), format = "%Y-%m-%dT%H:%M:%S%z", tz = "UTC")
  moved <- character()
  for (it in in_done) {
    c <- it$content
    api <- sprintf("repos/%s/%s/%s", c$repository, if (identical(c$type, "PullRequest")) "pulls" else "issues", c$number)
    closed <- gh_json("api", api)
    if (is.null(closed) || is.null(closed$closed_at)) next
    when <- as.POSIXct(closed$closed_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    # The closing commit is looked up only for the few items closed after the cut.
    closer <- if (when <= cut || is.null(cut_sha)) NULL else if (identical(c$type, "PullRequest")) {
      if (is.null(closed$merged_at)) NULL else closed$merge_commit_sha
    } else {
      release_issue_closer(c$repository, c$number)
    }
    if (!release_item_shipped(when, cut, closer, in_release)) next
    if (!dry_run) {
      ok <- gh_json("project", "item-edit", "--id", it$id, "--project-id", proj$id,
                    "--field-id", status$id, "--single-select-option-id", rel[[1]]$id, "--format", "json")
      if (is.null(ok)) next
    }
    moved <- c(moved, sprintf("#%s", c$number))
  }
  message(if (dry_run) "[dry run] would move " else "Roadmap board: moved ", length(moved), " of ",
          length(in_done), " '", done[[1]]$name, "' item(s) to '", rel[[1]]$name, "'",
          if (length(moved)) paste0(": ", paste(moved, collapse = " ")) else "", ".")
  if (length(in_done) > length(moved)) {
    message("  The rest closed after the release branch left main (", cut_time,
            "), by no commit in it, so they are not in this release.")
  }
  invisible(moved)
}
