# Slice Design — One Offering: Enroll, Drop, FIFO Waitlist Promotion

Proportionate design spec for the bounded assessment slice in this
folder: the minimal, independently runnable version of one feature.
It was derived from a larger mainframe design (program `CRSENAL`)
that is not part of this submission and has not been run.

## Service boundary

- **In:** `enroll(learnerId)`, `drop(learnerId)` (business
  operations); `markCompleted/unmarkCompleted`, `markPassed`,
  `activate/deactivate` (eligibility administration for tests/CLI);
  read-only introspection (`enrolledLearners`, `waitlistedLearners`,
  `waitPosition`, `skipCount`, `assertInvariants`); a stdin CLI.
- **Out:** `Result(outcome, waitPosition, promotedLearners,
  skippedCount, message)` with outcome codes
  `EN WL AE AW NP CL DR DW ND AC` (same codes as CRSENAL, minus the
  z/OS-only `NF/BRT/ER` — blank IDs throw `IllegalArgumentException`).
- **Not in scope:** other courses, catalog, frontend, payments,
  identity, multi-term, database, deployment, configurable policy.

## The one offering

`COURSE_ID=C0000001`, `CAPACITY=2`, `PREREQ_COURSE_ID=C0000000`.
One offering only, by design (assessment scope boundary).

## Data (in-memory)

- `enrolled`: ordered map learner → enrolled (insertion order).
- `waitlist`: FIFO queue of entries `{learnerId, skipCount,
  lastSkipReason}`; head is the earliest `WAIT_SEQ` equivalent.
- `completed`: set of learner IDs with prerequisite evidence.
- `passed`: set of learners who already completed this offering.
- `inactive`: set of deactivated learner IDs (empty = all active).

## Invariants (checked by `assertInvariants()` in every test)

1. `enrolled.size() <= CAPACITY` (never over-enrolled).
2. No learner appears twice, and no learner is both enrolled and
   waitlisted (duplicates return `AE`/`AW`, never a second record).
3. Waitlist order is insertion (FIFO) order; promotions and skips
   never reorder it.

## Prerequisite & waitlist assumptions (stated, per rubric)

- **Prerequisite rule:** a learner must have completed
  `C0000000` before enrolling *or* being waitlisted. Missing it
  returns `NP` and creates no record. Eligibility is re-checked at
  promotion time, so a learner who completes the prerequisite
  *after* waitlisting (impossible here — `NP` blocks waitlisting)
  or who *loses* eligibility after waitlisting (uncomplete /
  deactivate) is handled by the skip policy below.
- **Ineligible at the front of the queue: SKIP BUT RETAIN.**
  The learner keeps their FIFO position, `skipCount` increments,
  `lastSkipReason` is stamped (`PREREQ NOT MET…` /
  `LEARNER INACTIVE`), and scanning continues to the next learner.
  They are re-evaluated on every later drop or new enroll. This is applied
  consistently in `enroll` (gate), `drop` (promotion scan) and
  the tests (T6/T7/T10).
- **Completed course:** a learner who already passed this offering
  (`markPassed`) gets `AC`; if waitlisted, they are skipped but kept.
- Any non-blank ID is a valid learner; there is no learner
  registry in this slice. A learner is inactive only after
  `deactivate(id)`.

## Promotion rule

On dropping an enrolled learner (`DR`): remove them, then scan the
waitlist from the head — skip ineligible (retain + count) and
promote eligible learners (add to enrolled, remove from waitlist,
record in `promotedLearners`) while a seat is free. If the queue is
exhausted, the seat stays free. `enroll` runs the same scan before
giving a newcomer a seat, so an eligible waiter is never overtaken.
Dropping a waitlisted learner (`DW`) frees no seat and promotes
nobody. Dropping anyone else returns `ND` and changes nothing.

## Concurrency / persistence approach

- **Concurrency:** all public methods are `synchronized` on the
  service instance — one lock, the direct analogue of CRSENAL's
  `COURSE` row lock. No lock ordering, no race on the
  capacity check. Proven by T11 (20 threads, exactly 2 `EN`) and
  T12 (10 threads, same learner, exactly 1 `EN` + 9 `AE`).
- **Persistence:** none (in-memory, per the "small service or CLI
  prototype with an in-memory store is sufficient" fallback — no
  starter project was supplied for this slice). A `reset` CLI
  command / new instance restores the initial empty state.

## Key tradeoffs

- Single global lock is simple and correct for one offering; it
  would not scale to many offerings (CRSENAL locks per-course).
- No persistence means a restart loses state — acceptable for the
  slice, explicitly not for production.
- Fixed policy (skip-but-retain) instead of a configurable policy
  engine, per the scope boundary.

## Limitations / follow-up risks

- No authentication, validation beyond non-blank IDs, or audit log
  beyond the activity of the caller; the CLI is for demonstration.
- `assertInvariants` is a test aid, not a production monitor.
- Eligibility lapses are simulated via `unmarkCompleted` /
  `deactivate`; in production these would be DB updates observed
  at promotion time (as in CRSENAL).
