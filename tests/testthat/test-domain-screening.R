# Screening (Raw_IE, Raw_Baseline) and protocol deviations (Raw_PD).

run <- ds_run()
subj <- ds_table(run, "raw_subj")
ie <- ds_table(run, "raw_ie")
bl <- ds_table(run, "raw_baseline")
pd <- ds_table(run, "raw_pd")
log <- ds_event_log(run)
crit <- ds_table(run, "ie_criteria")
enrolled <- subj$subjid[subj$enrollyn == "Y"]
failed <- subj$subjid[subj$enrollyn == "N"]

# TRUE where the row records a criterion not met.
ie_violation <- function(x) {
  (x$iecat == "Inclusion" & x$ieorres == "No") | (x$iecat == "Exclusion" & x$ieorres == "Yes")
}

event_dt_of <- function(x) log$event_dt[match(x$event_id, log$event_id)]

test_that("the default run makes sane row counts", {
  expect_equal(nrow(crit), 10)
  expect_equal(nrow(ie), nrow(subj) * nrow(crit))
  expect_equal(nrow(bl), nrow(subj))
  # About pd_rate (0.25) per 30 days for about 6.5 months per enrolled participant.
  expect_gt(nrow(pd), length(enrolled) * 0.8)
  expect_lt(nrow(pd), length(enrolled) * 3)
  expect_equal(sum(log$event_type == "ie"), nrow(ie))
  expect_equal(sum(log$event_type == "baseline"), nrow(bl))
  expect_equal(sum(log$event_type == "pd"), nrow(pd))
})

test_that("keys are unique and every row is its own logged event", {
  expect_equal(anyDuplicated(paste(ie$subjid, ie$ietestcd)), 0)
  expect_equal(anyDuplicated(bl$subjid), 0)
  for (x in list(ie, bl, pd)) {
    expect_equal(anyDuplicated(x$event_id), 0)
    expect_false(anyNA(x$event_id))
    expect_false(anyNA(x$entered_dt))
    expect_true(all(x$event_id %in% log$event_id))
    expect_true(all(x$entered_dt >= event_dt_of(x)))
  }
})

test_that("rows belong to the right participants and stay inside their time", {
  expect_setequal(unique(ie$subjid), subj$subjid)
  expect_setequal(bl$subjid, subj$subjid)
  expect_true(all(pd$subjectenrollmentnumber %in% enrolled))
  i <- match(ie$subjid, subj$subjid)
  screen_dt <- event_dt_of(ie)
  expect_true(all(screen_dt <= subj$end_dt[i]))
  j <- match(bl$subjid, subj$subjid)
  expect_true(all(bl$scan_dt <= subj$end_dt[j]))
  expect_true(all(bl$scan_dt >= event_dt_of(ie)[match(bl$subjid, ie$subjid)]))
  k <- match(pd$subjectenrollmentnumber, subj$subjid)
  pd_dt <- as.Date(pd$deviationdate)
  expect_true(all(pd_dt >= subj$enrolldt[k]))
  expect_true(all(pd_dt <= subj$end_dt[k]))
  expect_true(all(pd_dt <= as.Date("2024-12-31")))
})

test_that("criteria results match the enrollment decision", {
  n_bad <- tapply(ie_violation(ie), ie$subjid, sum)
  expect_true(all(n_bad[failed] >= 1))
  expect_true(all(n_bad[enrolled] <= 1))
  # A small share of enrolled participants have one criterion not met.
  share <- mean(n_bad[enrolled] == 1)
  expect_gt(share, 0)
  expect_lt(share, 0.2)
  expect_true(all(ie$ieorres %in% c("Yes", "No")))
  expect_true(all(ie$iecat %in% c("Inclusion", "Exclusion")))
  expect_true(all(ie$tiver == "A1"))
  expect_true(all(grepl("^INCL", ie$ietestcd) == (ie$iecat == "Inclusion")))
})

test_that("deviations follow the declared lists, eligibility ones match a violation", {
  cats <- c("Informed Consent", "Missing Data", "Study Procedures", "Inclusion Criteria", "Exclusion Criteria")
  expect_true(all(pd$crocategory %in% cats))
  expect_true(all(pd$deemedimportant %in% c("Yes", "No")))
  expect_false(anyNA(pd$description))
  elig <- pd[grepl("/pd:eligibility$", pd$event_id), ]
  expect_gt(nrow(elig), 0)
  expect_true(all(elig$deemedimportant == "Yes"))
  bad <- ie[ie_violation(ie) & ie$subjid %in% enrolled, ]
  expect_true(all(elig$subjectenrollmentnumber %in% bad$subjid))
  b <- bad[match(elig$subjectenrollmentnumber, bad$subjid), ]
  expect_equal(elig$crocategory, paste(b$iecat, "Criteria"))
  expect_true(all(mapply(grepl, b$ietestcd, elig$description, fixed = TRUE)))
  expect_equal(as.Date(elig$deviationdate), subj$enrolldt[match(elig$subjectenrollmentnumber, subj$subjid)])
})

test_that("zero rates turn the optional parts off", {
  r <- ds_run(list(pd_rate = 0, ie_violation_rate = 0))
  on.exit(ds_close(r))
  expect_equal(nrow(ds_table(r, "raw_pd")), 0)
  x <- ds_table(r, "raw_ie")
  s <- ds_table(r, "raw_subj")
  expect_false(any(ie_violation(x) & x$subjid %in% s$subjid[s$enrollyn == "Y"]))
})

test_that("screening runs over a fixture", {
  ev <- data.frame(
    event_id = c("p1", "p2"), subjid = c("S0001", "S0002"), study_id = "DS-X",
    event_dt = as.Date("2024-02-01"), screen_dt = as.Date("2024-02-01"),
    end_dt = as.Date(c("2024-08-01", "2024-02-10")), enrolled = c(TRUE, FALSE),
    enroll_dt = as.Date(c("2024-02-02", NA)),
    ie_failed_n = c(NA, 7L), site_lag_factor = 1
  )
  r <- ds_run_workflow("screening", ev, seed = 7)
  on.exit(ds_close(r))
  x <- ds_table(r, "raw_ie")
  expect_equal(nrow(x), 20)
  expect_false(any(ie_violation(x[x$subjid == "S0001", ])))
  f <- x[x$subjid == "S0002", ]
  expect_equal(f$ieorres[f$ietestcd == "EXCL02"], "Yes")
  expect_true(all(x$entered_dt >= as.Date("2024-02-01")))
  b <- ds_table(r, "raw_baseline")
  expect_equal(nrow(b), 2)
  expect_true(all(b$scan_dt >= as.Date("2024-02-01") & b$scan_dt <= as.Date("2024-02-03")))
  # The scan comes no later than enrollment.
  expect_lte(b$scan_dt[b$subjid == "S0001"], as.Date("2024-02-02"))
  expect_setequal(ds_event_log(r)$event_type, c("screening", "ie", "baseline"))
})

test_that("deviations run over a fixture", {
  ev <- data.frame(
    event_id = c("p1", "p2"), subjid = c("S0001", "S0002"), study_id = "DS-X",
    event_dt = as.Date("2024-01-01"), enroll_dt = as.Date("2024-01-01"),
    end_dt = as.Date(c("2024-12-31", "2024-01-20")), ie_failed_n = c(NA, 2L),
    site_lag_factor = 1
  )
  r <- ds_run_workflow("deviations", ev, params = list(pd_rate = 1), seed = 7)
  on.exit(ds_close(r))
  x <- ds_table(r, "raw_pd")
  # pd_rate 1 fills every slot: 12 for p1 (365 days), none for p2 (19 days).
  expect_equal(sum(x$subjectenrollmentnumber == "S0001"), 12)
  expect_false(any(grepl("eligibility", x$event_id[x$subjectenrollmentnumber == "S0001"])))
  p2 <- x[x$subjectenrollmentnumber == "S0002", ]
  expect_true(nrow(p2) <= 1)
  if (nrow(p2) == 1) {
    expect_equal(p2$crocategory, "Inclusion Criteria")
    expect_equal(as.Date(p2$deviationdate), as.Date("2024-01-01"))
  }
  expect_true(all(as.Date(x$deviationdate) <= as.Date("2024-12-31")))
  expect_true(all(x$entered_dt >= as.Date(x$deviationdate)))
})

ds_close(run)
