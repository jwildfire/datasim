call_step <- function(params, output = "go") {
  paste0(
    "  - name: sim.data::Call\n",
    "    output: ", output, "\n",
    "    params:\n",
    paste0("      ", params, collapse = "\n"), "\n"
  )
}

test_that("Sql runs each statement, traces it and honors when", {
  sql_steps <- paste0(
    "  - name: sim.data::Sql\n",
    "    output: two\n",
    "    params:\n",
    "      sql: |\n",
    "        INSERT INTO rec BY NAME SELECT 'a' AS note, ev.event_id, ev.event_dt AS entered_dt FROM ev;\n",
    "        INSERT INTO rec BY NAME SELECT 'b' AS note, ev.event_id, ev.event_dt AS entered_dt\n",
    "        FROM ev CROSS JOIN range(2) t(i)\n",
    "  - name: sim.data::Sql\n",
    "    output: never\n",
    "    params:\n",
    "      when: n_kids > 100\n",
    "      sql: INSERT INTO rec BY NAME SELECT 'c' AS note, ev.event_id, ev.event_dt AS entered_dt FROM ev\n"
  )
  leaf <- paste0(sub("steps:\n.*$", "steps:\n", rec_leaf), sql_steps)
  r <- run_steps(call_step("workflow: rec"), leaf = leaf)
  on.exit(ds_close(r))
  x <- rec_rows(r)
  expect_equal(sort(x$note), c("a", "b", "b"))
  tr <- ds_trace(r)
  expect_equal(tr$rows[tr$step == "two"], c(1, 2))
  expect_match(tr$statement[tr$step == "never"], "skipped")
})

test_that("Sql outside a run is an error", {
  expect_error(Sql("SELECT 1"), "no active sim.data run")
})

test_that("Call with as makes child ids, parent ids and event_log rows", {
  r <- run_steps(call_step(c("workflow: rec", "as: kid", "repeat: ev.n_kids", "with: {note: \"'x'\"}")))
  on.exit(ds_close(r))
  x <- rec_rows(r)
  expect_equal(x$event_id, paste0("study/kid:", 1:3))
  expect_true(all(x$parent == "study"))
  expect_true(all(x$etype == "kid"))
  expect_equal(x$rep, 1:3)
  log <- ds_event_log(r)
  expect_equal(log$event_id, c("study", paste0("study/kid:", 1:3)))
  expect_equal(log$seq, 1:4)
  expect_equal(log$workflow, c("study", rep("rec", 3)))
  expect_equal(log$event_dt, rep(as.Date("2024-01-01"), 4))
})

test_that("Call without as keeps the event ids", {
  r <- run_steps(call_step(c("workflow: rec", "repeat: 2", "with: {note: \"'x'\"}")))
  on.exit(ds_close(r))
  x <- rec_rows(r)
  expect_equal(x$event_id, c("study", "study"))
  expect_equal(x$rep, 1:2)
  expect_equal(nrow(ds_event_log(r)), 1)
})

test_that("repeat of zero or less drops the row; where sees rep and the new id", {
  r <- run_steps(call_step(c(
    "workflow: rec", "as: kid", "repeat: ev.n_kids - 3",
    "with: {note: \"'x'\"}"
  )))
  expect_equal(nrow(rec_rows(r)), 0)
  ds_close(r)
  r <- run_steps(call_step(c(
    "workflow: rec", "as: kid", "repeat: 5",
    "where: \"ev.rep % 2 = 1 AND ev.event_id <> 'study/kid:5'\"",
    "with: {note: ev.event_id}"
  )))
  on.exit(ds_close(r))
  x <- rec_rows(r)
  expect_equal(x$rep, c(1L, 3L))
  expect_equal(x$note, x$event_id)
})

test_that("with adds and replaces columns, and its entries do not see each other", {
  r <- run_steps(call_step(c(
    "workflow: rec", "as: kid", "repeat: 2",
    "with:",
    "  note: \"ev.event_id || '|' || CAST(ev.n_kids AS VARCHAR)\"",
    "  n_kids: ev.n_kids * 10"
  )))
  on.exit(ds_close(r))
  x <- rec_rows(r)
  # note was computed from the inherited n (3), not the replaced one (30).
  expect_equal(x$note, c("study/kid:1|3", "study/kid:2|3"))
  expect_error(
    run_steps(call_step(c("workflow: rec", "with:", "  a: 1", "  note: CAST(ev.a AS VARCHAR)"))),
    "Call of 'rec' failed"
  )
})

test_that("key names the child; duplicate ids are refused", {
  r <- run_steps(call_step(c(
    "workflow: rec", "as: kid", "repeat: 2", "key: \"'k' || CAST(rep * 10 AS VARCHAR)\"",
    "with: {note: \"'x'\"}"
  )))
  x <- rec_rows(r)
  expect_equal(x$event_id, c("study/kid:k10", "study/kid:k20"))
  ds_close(r)
  expect_error(
    run_steps(call_step(c("workflow: rec", "as: kid", "repeat: 2", "key: \"'same'\"", "with: {note: \"'x'\"}"))),
    "not unique"
  )
})

letters_ref <- paste0(
  "meta: {Type: reference, ID: letters_ref, Description: Letters.}\n",
  "table:\n  name: letters_ref\n  columns:\n    - {name: letter, type: VARCHAR}\n",
  "rows:\n  - [a]\n  - [b]\n"
)

test_that("from joins a table and adds its columns", {
  r <- run_steps(
    call_step(c(
      "workflow: rec", "as: kid", "from: letters_ref l", "repeat: 2",
      "key: \"l.letter || CAST(rep AS VARCHAR)\"",
      "with: {note: \"ev.letter || CAST(ev.rep AS VARCHAR)\"}"
    )),
    reads = "[ev, letters_ref]",
    extra = list("reference/letters_ref.yaml" = letters_ref)
  )
  on.exit(ds_close(r))
  x <- rec_rows(r)
  expect_equal(x$event_id, paste0("study/kid:", c("a1", "a2", "b1", "b2")))
  expect_equal(x$note, c("a1", "a2", "b1", "b2"))
})

test_that("a from column that clashes with an event column is refused", {
  clash <- sub("{name: letter,", "{name: n_kids,", letters_ref, fixed = TRUE)
  expect_error(
    run_steps(
      call_step(c("workflow: rec", "as: kid", "from: letters_ref", "key: rep", "with: {note: \"'x'\"}")),
      reads = "[ev, letters_ref]",
      extra = list("reference/letters_ref.yaml" = clash)
    ),
    "clash with event columns: n_kids"
  )
})

test_that("when switches a whole Call off", {
  r <- run_steps(call_step(c("workflow: rec", "when: prob > 0.9", "with: {note: \"'x'\"}")))
  expect_equal(nrow(rec_rows(r)), 0)
  ds_close(r)
  r <- run_steps(
    call_step(c("workflow: rec", "when: prob > 0.9", "with: {note: \"'x'\"}")),
    params = list(prob = 0.95)
  )
  on.exit(ds_close(r))
  expect_equal(nrow(rec_rows(r)), 1)
})

test_that("an empty event table stops the branch", {
  r <- run_steps(call_step(c("workflow: rec", "as: kid", "where: FALSE", "with: {note: \"'x'\"}")))
  on.exit(ds_close(r))
  tr <- ds_trace(r)
  expect_equal(tr$rows[tr$step == "go"], 0)
  expect_false("rec" %in% tr$workflow)
  expect_equal(nrow(ds_event_log(r)), 1)
})

chain_wf <- function(where) {
  paste0(
    "meta:\n  Type: event\n  ID: chain\n  Description: Calls itself.\n",
    "  Reads: [ev]\n  Appends: []\n  Calls: [chain, rec]\n",
    "steps:\n",
    "  - name: sim.data::Call\n    output: record\n    params:\n      workflow: rec\n",
    "  - name: sim.data::Call\n    output: again\n    params:\n      workflow: chain\n      as: link\n",
    "      where: \"", where, "\"\n"
  )
}

test_that("a self-calling chain runs depth first and ends when where empties", {
  r <- run_steps(
    call_step(c("workflow: chain", "as: link", "repeat: 40", "with: {note: \"'x'\"}")),
    calls = "[chain]",
    extra = list("event/chain.yaml" = chain_wf("u(ev.event_id, 'again') < 0.5"))
  )
  on.exit(ds_close(r))
  x <- rec_rows(r)
  depth <- lengths(regmatches(x$event_id, gregexpr("link:", x$event_id)))
  expect_true(max(depth) >= 2)
  expect_equal(nrow(x), nrow(ds_event_log(r)) - 1)
  expect_true(all(x$parent %in% c("study", x$event_id)))
  # Every link's rows come before the next link's call (depth first).
  tr <- ds_trace(r)
  expect_true(all(diff(tr$depth[tr$workflow == "chain" & tr$step == "again"]) >= 0))
})

test_that("max_depth stops a chain that never empties, naming the chain", {
  expect_error(
    run_steps(
      call_step(c("workflow: chain", "as: link", "with: {note: \"'x'\"}")),
      calls = "[chain]",
      extra = list("event/chain.yaml" = chain_wf("TRUE")),
      max_depth = 5
    ),
    "exceeds max_depth = 5. Chain: study > chain > chain > chain > chain"
  )
})

test_that("ev.col in a correlated lookup reads the event, not the inner table", {
  steps <- paste0(
    call_step(c("workflow: rec", "as: kid", "repeat: 3", "with: {note: \"'x'\"}"), output = "first"),
    call_step(c(
      "workflow: rec", "as: again", "repeat: 1",
      "with: {note: \"(SELECT r.event_id FROM rec r WHERE r.event_id = 'study/kid:' || CAST(ev.n_kids AS VARCHAR))\"}"
    ), output = "second")
  )
  r <- run_steps(steps, reads = "[ev, rec]")
  on.exit(ds_close(r))
  x <- rec_rows(r)
  expect_equal(x$note[x$etype == "again"], "study/kid:3")
})

test_that("Sql runs dollar-quoted and E'' strings that hold a semicolon", {
  sql_steps <- paste0(
    "  - name: sim.data::Sql\n",
    "    output: two\n",
    "    params:\n",
    "      sql: |\n",
    "        INSERT INTO rec BY NAME SELECT $$p;q$$ AS note, ev.event_id, ev.event_dt AS entered_dt FROM ev;\n",
    "        INSERT INTO rec BY NAME SELECT E'r\\';s' AS note, ev.event_id, ev.event_dt AS entered_dt FROM ev\n"
  )
  leaf <- paste0(sub("steps:\n.*$", "steps:\n", rec_leaf), sql_steps)
  r <- run_steps(call_step("workflow: rec"), leaf = leaf)
  on.exit(ds_close(r))
  expect_setequal(rec_rows(r)$note, c("p;q", "r';s"))
})

test_that("repeat and key see the parent's rep as ev.parent_rep, and bare rep is the new one", {
  kid <- paste0(
    "meta:\n  Type: event\n  ID: kid\n  Description: Calls rec per parent rep.\n",
    "  Reads: [ev]\n  Appends: []\n  Calls: [rec]\n",
    "steps:\n",
    call_step(c(
      "workflow: rec", "as: g", "repeat: ev.parent_rep",
      "key: \"CAST(ev.parent_rep AS VARCHAR) || '.' || CAST(rep AS VARCHAR)\"",
      "with: {note: CAST(ev.rep AS VARCHAR)}"
    ), output = "recs")
  )
  r <- run_steps(
    call_step(c("workflow: kid", "repeat: 3")),
    calls = "[kid]",
    extra = list("event/kid.yaml" = kid)
  )
  on.exit(ds_close(r))
  x <- rec_rows(r)
  expect_equal(x$event_id, paste0("study/g:", c("1.1", "2.1", "2.2", "3.1", "3.2", "3.3")))
  expect_equal(x$rep, c(1L, 1L, 2L, 1L, 2L, 3L))
  # parent_rep does not reach the new events.
  expect_false("parent_rep" %in% DBI::dbListFields(r$con, "rec"))
})

test_that("a from alias of r works, and ev as an alias is refused", {
  r <- run_steps(
    call_step(c(
      "workflow: rec", "as: kid", "from: letters_ref r", "key: r.letter",
      "with: {note: ev.letter}"
    )),
    reads = "[ev, letters_ref]",
    extra = list("reference/letters_ref.yaml" = letters_ref)
  )
  on.exit(ds_close(r))
  expect_equal(rec_rows(r)$event_id, c("study/kid:a", "study/kid:b"))
  for (from in c("letters_ref ev", "letters_ref _x", "letters_ref AS parent_rep")) {
    expect_error(
      run_steps(
        call_step(c("workflow: rec", "as: kid", paste("from:", from), "key: rep", "with: {note: \"'x'\"}")),
        reads = "[ev, letters_ref]",
        extra = list("reference/letters_ref.yaml" = letters_ref)
      ),
      "from may not use the names ev"
    )
  }
})

test_that("a NULL key is reported as NULL, not as a duplicate", {
  expect_error(
    run_steps(call_step(c(
      "workflow: rec", "as: g", "repeat: 1", "key: \"CAST(NULL AS VARCHAR)\"", "with: {note: \"'x'\"}"
    ))),
    "the `key` is NULL for 1 of 1 new events"
  )
  # Also when `where` reads the event id, which is NULL for those rows and
  # would drop them before any later check.
  expect_error(
    run_steps(call_step(c(
      "workflow: rec", "as: g", "repeat: 3", "key: \"CASE WHEN rep > 1 THEN rep END\"",
      "where: \"u(ev.event_id, 'keep') < 2\"", "with: {note: \"'x'\"}"
    ))),
    "the `key` is NULL for 1 of 3 new events"
  )
  # The check runs before `where`, as documented: a NULL key stops the run
  # even on a row that `where` would drop.
  expect_error(
    run_steps(call_step(c(
      "workflow: rec", "as: g", "repeat: 3", "key: \"CASE WHEN rep > 1 THEN rep END\"",
      "where: \"rep > 1\"", "with: {note: \"'x'\"}"
    ))),
    "the `key` is NULL for 1 of 3 new events"
  )
})

test_that("max_depth counts only Calls that select rows", {
  # Each link records itself only at the first link, and links stop at
  # three: the Calls at depth 5 select no rows, so a max_depth of 4 is
  # enough.
  links <- "(length(ev.event_id) - length(replace(ev.event_id, 'link:', ''))) / 5"
  chain <- paste0(
    "meta:\n  Type: event\n  ID: chain\n  Description: Calls itself.\n",
    "  Reads: [ev]\n  Appends: []\n  Calls: [chain, rec]\n",
    "steps:\n",
    call_step(c("workflow: rec", paste0("where: \"", links, " = 1\"")), output = "record"),
    call_step(c("workflow: chain", "as: link", paste0("where: \"", links, " <= 3\"")), output = "again")
  )
  go <- call_step(c("workflow: chain", "as: link", "with: {note: \"'x'\"}"))
  r <- run_steps(go, calls = "[chain]", extra = list("event/chain.yaml" = chain), max_depth = 4)
  on.exit(ds_close(r))
  expect_equal(rec_rows(r)$event_id, "study/link:1")
  tr <- ds_trace(r)
  expect_equal(max(tr$depth), 4L)
  expect_error(
    run_steps(go, calls = "[chain]", extra = list("event/chain.yaml" = chain), max_depth = 3),
    "exceeds max_depth = 3"
  )
})
