dump_run <- function(r) {
  tabs <- c(names(r$workflows$tables), "event_log")
  out <- lapply(setNames(tabs, tabs), function(t) ds_table(r, t))
  ds_close(r)
  out
}

test_that("the same seed gives the same rows; thread count does not matter", {
  a <- dump_run(ds_run(seed = 11, con = test_con(threads = 1)))
  b <- dump_run(ds_run(seed = 11, con = test_con(threads = 4)))
  c <- dump_run(ds_run(seed = 11))
  expect_identical(a, b)
  expect_identical(a, c)
})

test_that("another seed gives other rows", {
  a <- dump_run(ds_run(seed = 11))
  b <- dump_run(ds_run(seed = 12))
  expect_false(identical(a$raw_subj, b$raw_subj))
  expect_false(identical(a$raw_ae, b$raw_ae))
  # The structure is the same: one row per participant.
  expect_equal(nrow(a$raw_subj), nrow(b$raw_subj))
})

test_that("a string seed works", {
  a <- dump_run(ds_run(list(n_participants = 10, n_sites = 2), seed = "trial-a"))
  b <- dump_run(ds_run(list(n_participants = 10, n_sites = 2), seed = "trial-a"))
  expect_identical(a, b)
})
