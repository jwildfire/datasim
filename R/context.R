# Run context.
#
# workr calls the step functions Sql() and Call() with only the parameters
# written in the YAML. The connection, the workflow registry and the current
# event table are kept here, in a stack of frames, so a workflow file never
# names a connection. ds_run() and ds_snapshot() push the first frame; every
# Call() pushes a frame for its callee and pops it when the callee is done.

.ds <- new.env(parent = emptyenv())
.ds$stack <- list()

ds_frame <- function(step = "A sim.data step") {
  n <- length(.ds$stack)
  if (n == 0L) {
    stop(
      step, " can only run inside ds_run(), ds_run_workflow() or ds_snapshot(): ",
      "there is no active sim.data run.",
      call. = FALSE
    )
  }
  .ds$stack[[n]]
}

bind_ev <- function(con, table) {
  DBI::dbExecute(
    con,
    paste0("CREATE OR REPLACE TEMP VIEW ev AS SELECT * FROM ", table)
  )
  invisible(NULL)
}

# Run one workflow with workr over the event table `ev_table`. A frame is
# pushed for it so its steps find the run, and popped when it ends.
run_workflow_in <- function(run, id, ev_table, depth, chain, n_events, trace = TRUE) {
  wf <- run$workflows$workflows[[id]]
  frame <- new.env(parent = emptyenv())
  frame$run <- run
  frame$wf <- wf
  frame$workflow <- id
  frame$ev_table <- ev_table
  frame$n_events <- n_events
  frame$depth <- depth
  frame$chain <- chain
  frame$step_i <- 0L
  frame$trace <- trace

  n <- length(.ds$stack)
  .ds$stack[[n + 1L]] <- frame
  on.exit(.ds$stack <- .ds$stack[seq_len(n)], add = TRUE)
  bind_ev(run$con, ev_table)

  lWorkflow <- list(meta = wf$meta, steps = wf$steps %||% list())
  if (isTRUE(run$verbose)) {
    workr::RunWorkflow(lWorkflow, lData = list())
  } else {
    suppressMessages(workr::RunWorkflow(lWorkflow, lData = list()))
  }
  invisible(NULL)
}

# Called at the start of every step: advance the frame's step counter and
# return the step's output name (workr runs the steps in file order).
next_step <- function(frame) {
  frame$step_i <- frame$step_i + 1L
  st <- frame$wf$steps[[frame$step_i]]
  st$output %||% paste0("step", frame$step_i)
}

add_trace <- function(frame, step, kind, target, statement, rows, ms) {
  if (!isTRUE(frame$trace)) {
    return(invisible(NULL))
  }
  run <- frame$run
  run$n_trace <- run$n_trace + 1L
  run$trace[[run$n_trace]] <- list(
    seq = run$n_trace,
    workflow = frame$workflow,
    batch = frame$ev_table,
    events = as.numeric(frame$n_events),
    depth = as.integer(frame$depth),
    step = step,
    kind = kind,
    target = if (is.null(target)) NA_character_ else target,
    statement = statement,
    rows = as.numeric(rows),
    ms = as.numeric(ms)
  )
  invisible(NULL)
}

elapsed_ms <- function(t0) {
  as.numeric(difftime(Sys.time(), t0, units = "secs")) * 1000
}
