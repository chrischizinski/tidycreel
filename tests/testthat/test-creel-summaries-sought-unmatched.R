# A RECORDED sought value that no catch row carries must not be scored as a
# precise zero -- GH #723, the branch of #336 that #338 did not cover.
#
# The while-sought numerator counts fish of the species the party targeted. A
# sought value with no catch row of any fate falls through the join, and the
# fill turned it into 0. That is right for a real species nobody caught
# (muskellunge) and wrong for a label that can never match ("sunfish spp."):
# relabelling the example's panfish parties "sunfish spp." took their CWS rate
# from 0.533 to 0.000 with SE 0, no message. The catch table cannot tell the
# two apart, so the user declares each such value in `sought_species`.

su_design <- function(iv_edit = identity, catch_edit = identity) {
  data(example_calendar, package = "tidycreel")
  data(example_interviews, package = "tidycreel")
  data(example_catch, package = "tidycreel")
  suppressWarnings(suppressMessages({
    d <- creel_design(example_calendar, date = date, strata = day_type)
    d <- add_interviews(d, iv_edit(example_interviews),
      catch = catch_total, effort = hours_fished, harvest = catch_kept,
      trip_status = trip_status, angler_type = angler_type,
      species_sought = species_sought
    )
    add_catch(d, catch_edit(example_catch),
      catch_uid = interview_id, interview_uid = interview_id,
      species = species, count = count, catch_type = catch_type
    )
  }))
}

relabel_panfish <- function(iv) {
  iv$species_sought[iv$species_sought == "panfish"] <- "sunfish spp."
  iv
}

rate_of <- function(result, sought) result$mean_rate[result$species_sought == sought]

# --- the #723 reproduction is refused, by name — SU-01 ------------------------

test_that("an unmatched sought value is refused and named, for all four summaries (SU-01)", {
  d <- su_design(relabel_panfish)
  for (fn in list(summarize_cws_rates, summarize_hws_rates, summarize_rws_rates)) {
    expect_error(fn(d, by = species_sought), class = "creel_error_sought_unmatched")
    expect_error(fn(d, by = species_sought), "sunfish spp.", fixed = TRUE)
  }
  # Ungrouped too: the zero went into the overall mean just the same.
  expect_error(summarize_cws_rates(d), class = "creel_error_sought_unmatched")
  # The success sibling: an undeclared label could never count as successful.
  expect_error(summarize_successful_parties(d), class = "creel_error_sought_unmatched")
})

test_that("shipped example data runs undeclared: every sought value matches (SU-02)", {
  # Pins that the refusal costs nothing where nothing is wrong.
  d <- su_design()
  expect_no_error(summarize_cws_rates(d, by = species_sought))
  expect_no_error(summarize_successful_parties(d))
})

# --- declarations resolve it — SU-03..05 --------------------------------------

test_that("a group declared to its species reproduces that species' rates (SU-03)", {
  # Relabelling changed nothing but the label, so mapping the label back to the
  # species must give the baseline numbers for every fate, not merely run.
  base <- su_design()
  d <- su_design(relabel_panfish)
  decl <- list(`sunfish spp.` = "panfish")
  for (fn in list(summarize_cws_rates, summarize_hws_rates, summarize_rws_rates)) {
    b <- fn(base, by = species_sought)
    r <- fn(d, by = species_sought, sought_species = decl)
    expect_equal(rate_of(r, "sunfish spp."), rate_of(b, "panfish"))
    expect_equal(r$se[r$species_sought == "sunfish spp."], b$se[b$species_sought == "panfish"])
  }
  s <- summarize_successful_parties(d, sought_species = decl)
  sb <- summarize_successful_parties(base)
  expect_equal(
    s$N_successful[s$species_sought == "sunfish spp."],
    sb$N_successful[sb$species_sought == "panfish"]
  )
})

test_that("a multi-species group sums its members per interview (SU-04)", {
  # Hand formula: each seeker's rate is (its panfish + its bass catch) / its
  # angler-hours, each species' count formed by the add_catch() rule.
  d <- su_design(relabel_panfish)
  r <- summarize_cws_rates(d, by = species_sought,
    sought_species = list(`sunfish spp.` = c("panfish", "bass"))
  )
  iv <- d$interviews
  seekers <- iv[iv$species_sought == "sunfish spp.", ]
  per_sp <- function(sp) {
    cnt <- species_counts_per_interview(d$catch, sp, "caught",
      uid_col = "interview_id", species_col = "species",
      type_col = "catch_type", count_col = "count"
    )
    cnt$count[match(seekers$interview_id, cnt$uid)]
  }
  totals <- rowSums(cbind(per_sp("panfish"), per_sp("bass")), na.rm = TRUE)
  hand <- mean(totals / seekers[[d$angler_effort_col]])
  expect_equal(rate_of(r, "sunfish spp."), hand)
  # Discriminating: the bass catch of these parties is not zero, so the sum
  # must exceed the panfish-only rate.
  expect_gt(rate_of(r, "sunfish spp."), rate_of(summarize_cws_rates(su_design(), by = species_sought), "panfish"))
})

test_that("a species mapped to itself confirms a true zero, counted in N (SU-05)", {
  iv_muskie <- function(iv) {
    iv$species_sought[iv$species_sought == "bass"] <- "muskellunge"
    iv
  }
  d <- su_design(iv_muskie)
  expect_error(summarize_cws_rates(d, by = species_sought), class = "creel_error_sought_unmatched")
  r <- summarize_cws_rates(d, by = species_sought,
    sought_species = list(muskellunge = "muskellunge")
  )
  row <- r[r$species_sought == "muskellunge", ]
  expect_equal(row$mean_rate, 0)
  expect_equal(row$N, 6L)
})

# --- the check is not a per-fate one — SU-06 ----------------------------------

test_that("a target caught but never harvested is a real HWS zero, not refused (SU-06)", {
  no_bass_harvest <- function(ct) ct[!(ct$species == "bass" & ct$catch_type == "harvested"), ]
  d <- su_design(catch_edit = no_bass_harvest)
  r <- summarize_hws_rates(d, by = species_sought)
  expect_equal(rate_of(r, "bass"), 0)
})

# --- malformed declarations — SU-07 -------------------------------------------

test_that("a declaration naming no sought value, or malformed, is refused (SU-07)", {
  d <- su_design(relabel_panfish)
  # A typo would otherwise leave the real label undeclared -- caught by SU-01's
  # refusal anyway -- but a stray name is refused on its own, by name.
  expect_error(
    summarize_cws_rates(d, sought_species = list(`sunfish spp.` = "panfish", `sunfsh` = "panfish")),
    "sunfsh", class = "creel_error_invalid_input"
  )
  expect_error(summarize_cws_rates(d, sought_species = c(`sunfish spp.` = "panfish")),
    class = "creel_error_invalid_input"
  )
  expect_error(summarize_cws_rates(d, sought_species = list(`sunfish spp.` = NA_character_)),
    class = "creel_error_invalid_input"
  )
  expect_error(summarize_cws_rates(d, sought_species = list("panfish")),
    class = "creel_error_invalid_input"
  )
})

test_that("a species repeated inside a group is refused, not counted twice (SU-08)", {
  # Summed per member, a repeat would double the group's catch and its rate
  # with no message -- the precise-but-wrong number this refusal exists to stop.
  d <- su_design(relabel_panfish)
  expect_error(
    summarize_cws_rates(d, sought_species = list(`sunfish spp.` = c("panfish", "panfish"))),
    class = "creel_error_invalid_input"
  )
})

test_that("an empty-string label matched in both tables is still counted (SU-09)", {
  # `[[` by name cannot find "", so the map is read by position. Before the map
  # existed, "" sought matched "" species like any other value.
  to_empty <- function(x) {
    x[x == "panfish"] <- ""
    x
  }
  base <- su_design()
  d <- su_design(
    function(iv) transform(iv, species_sought = to_empty(species_sought)),
    function(ct) transform(ct, species = to_empty(species))
  )
  r <- suppressWarnings(summarize_cws_rates(d, by = species_sought))
  b <- summarize_cws_rates(base, by = species_sought)
  expect_equal(
    sort(r$mean_rate[!is.na(r$mean_rate)]),
    sort(b$mean_rate)
  )
})

test_that("the report template stops on an undeclared sought value, not silently (SU-10)", {
  # The template wraps each summary in maybe(), which drops a table on any
  # error. An undeclared value is the analyst's decision, so it must stop the
  # render with the values named rather than leave the section blank.
  tpl <- readLines(system.file("quarto", "templates", "creel-report", "template.qmd",
    package = "tidycreel"
  ))
  from <- grep("^maybe <- function", tpl)
  to <- from + grep("^}", tpl[from:length(tpl)])[1] - 1L
  chunk <- tpl[from:to]
  design <- su_design(relabel_panfish) # nolint: object_usage_linter
  eval(parse(text = chunk))
  expect_error(maybe(summarize_cws_rates(design)), class = "creel_error_sought_unmatched")
  expect_null(maybe(stop("some other failure")))
})
