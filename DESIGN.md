# DESIGN.md — Course Registration System (z/OS)

## 1. Architecture and components

```
                        HTTPS (200 + outcome body)
Java client ───────────────┐
tests.http ────────────────┤
ui/index.html (simulation) ┘
                             v
              z/OS Connect  (/crs/v1/*, openapi.yaml)
                             | IPIC, TRANSID CRSR, 260-byte COMMAREA
                             v
              CRSCICS  (CICS wrapper: COMMAREA copy, BRT retry,
                             SYNCPOINT / SYNCPOINT ROLLBACK)
                             | CALL CRSENAL USING CRSLINK
                             v
              CRSENAL  ──SQL──>  Db2 CRSREG.*   (batch: CRSDRY → CRSENAL)
                             |
              CRSRTN  (validates/formats return area; called by CRSCICS)

              Reads:  z/OS Connect → CRSQ → CRSINQ → Db2
```

| Component | File | Responsibility |
|---|---|---|
| `CRSENAL` | `cobol/CRSENAL.cbl` | All enroll/drop rules and their SQL. One CALL = one unit of work. |
| `CRSINQ` | `cobol/CRSINQ.cbl` | Read-only program for the four GET requests; layout `CRSILINK.cpy`. |
| `CRSLINK` | `cobol/copybooks/CRSLINK.cpy` | 260-byte contiguous link area (no gaps, no edited PICs). |
| `CRSDRY` | `cobol/CRSDRY.cbl` | Batch driver: fixed-column file → `CRSENAL` → PASS/FAIL, RC 8 on failure. |
| `CRSCICS` | `cobol/CRSCICS.cbl` | CICS wrapper: forces commit mode `C`, retries `BRT` (rollback + re-call, ≤3), SYNCPOINT per `TXN-RESULT`. |
| `CRSRTN` | `cobol/CRSRTN.cbl` | Validates `OUTCOME` ∈ mandated codes; formats flat response for z/OS Connect. |
| CSD | `cics/CRSGRP.csd` | 4 programs, transactions `CRSR` and `CRSQ`, Db2 connection/entry, IPIC listener and connection. |
| REST | `zosconnect/openapi.yaml`, `server.xml` | 5 paths / 6 operations; outcome mapping; service properties. |
| Java | `java/.../CrsClient.java` | JDK-only client; BRT retry; ID validation; outcome mapping. |
| UI | `ui/index.html` | Offline registrar workspace implementing the same rules in JS; professional responsive app shell, no backend connection. |

**REST surface**

| Method | Path | CRSENAL action |
|---|---|---|
| GET | `/crs/v1/courses` | `CRSINQ` L (catalog) |
| GET | `/crs/v1/courses/{courseId}` | `CRSINQ` C (seats + prerequisites) |
| GET | `/crs/v1/learners/{learnerId}` | `CRSINQ` S |
| GET | `/crs/v1/learners/{learnerId}/enrollments` | `CRSINQ` E (history + live FIFO waitlist) |
| POST | `/crs/v1/learners/{learnerId}/enrollments/{courseId}` | `E` |
| DELETE | `/crs/v1/learners/{learnerId}/enrollments/{courseId}` | `D` |

All POST/DELETE business outcomes return HTTP 200; `NF` on
enroll/drop is HTTP 200 (404 is used only by the GETs).

## 2. Database tables (schema `CRSREG`)

| Table | Key columns | Notes |
|---|---|---|
| `LEARNER` | PK `LEARNER_ID` CHAR(10); `STATUS` A/I; unique `EMAIL` | A learner must be `A` to enroll/promote. |
| `COURSE` | PK `COURSE_ID` CHAR(8); `CAPACITY`; `ENROLLED_COUNT` CHECK 0..CAPACITY; `STATUS` O/C | The seat counter; updated only via guarded `±1` under a row lock. |
| `COURSE_PREREQ` | PK `(COURSE_ID, PREREQ_COURSE_ID)`; FKs to `COURSE` ×2; `<>` self-check | A course may have many prerequisites; all must be completed. |
| `LEARNER_COMPLETED` | PK `(LEARNER_ID, COURSE_ID)`; FKs to both parents | The *only* prerequisite evidence. |
| `ENROLLMENT` | PK `(COURSE_ID, LEARNER_ID)`; `STATUS` A/D; `SOURCE` D/W; `ENROLLED_TS`/`DROPPED_TS`/`PROMOTED_TS` | **Dropped rows retained** (`STATUS='D'`) and reactivated by UPDATE. |
| `WAITLIST` | PK `WAIT_SEQ` identity `NO CACHE`/`ORDER`; `STATUS` W/P/X; `SKIP_COUNT`; `LAST_SKIP_TS`; `LAST_SKIP_REASON` | Promoted (`P`) / cancelled (`X`) rows retained for audit; only `W` is live. Index `(COURSE_ID, STATUS, WAIT_SEQ)` drives the FIFO scan. Deliberately no unique `(COURSE_ID, LEARNER_ID)` — history rows plus at most one live `W` row, enforced by `CRSENAL` under the course lock. |

`db2/03_verify.sql` (V01–V13) checks: count drift, over-enrollment,
inactive-learner enrollments, missing prerequisites, duplicate live
waitlist rows, enrolled+waitlisted overlap, missed promotions,
orphans, promoted-row/enrollment consistency, duplicate `WAIT_SEQ`,
2-cycles, skip-audit consistency, dropped-without-timestamp.

## 3. Business decisions

1. **`CL` covers both closed courses and inactive learners.** The
   mandated outcome list has no separate "inactive" code; `CL`
   ("closed/not open") is the single gate code and `MESSAGE`
   distinguishes `COURSE … IS CLOSED` from `LEARNER … IS INACTIVE`.
   The Java client, OpenAPI, UI and tests all use this mapping.
2. **`DW` = dropped from waitlist.** A drop for a learner with no
   active enrollment but a live waitlist row cancels that row
   (`STATUS='X'`), returns `DW` with the held position, changes no
   seat count and triggers no promotion. `ND` is everything else
   (already dropped / never enrolled) and *never* changes the count.
3. **`BRT` = blocked, retry transaction.** Returned (with
   `TXN-RESULT='R'`) when SQLCODE `-911`/`-913` persists after 3
   attempts in `CRSENAL`. Because the unit rolled back, a caller
   retry is safe and idempotent — the Java client and `CRSCICS`
   both retry it.
4. **Duplicates short-circuit.** `AE` (active enrollment exists)
   and `AW` (live waitlist row exists) are checked *before*
   prerequisites/seats, after the NF/CL gates. No new row is ever
   created for a duplicate. Corollary: a waitlisted learner who
   re-requests enrollment gets `AW` even if a seat has since freed;
   promotion happens on a drop (`DR`) or on another learner's enroll.
5. **Prerequisites gate waitlisting too.** A learner missing a
   prerequisite gets `NP` and is *not* waitlisted. Ineligible
   waitlisters therefore arise only when eligibility lapses *after*
   enqueue (deactivation, prereq added, course closed) — exactly
   what the seeded TEST2 queue models.
6. **Free seats go to the queue first.** Both a
   drop and an enroll first promote eligible waitlisters, earliest
   first, until no seat is free (at most 10 per call, the
   `PROMOTED-LEARNER` array). A newcomer takes a seat only if one
   remains afterwards, so it never jumps an eligible waitlister.
7. **Commit ownership.** `LINK-COMMIT-MODE='B'` (batch/`CRSDRY`):
   `CRSENAL` COMMITs on success, ROLLBACKs on `BRT`/`ER`.
   `'C'` (CICS): `CRSENAL` never COMMITs; it returns
   `TXN-RESULT='C'`/`'R'` and `CRSCICS` issues
   `SYNCPOINT`/`SYNCPOINT ROLLBACK`. Business outcomes
   (`EN`…`ND`) are `TXN-RESULT='C'` — they are results, not errors.
8. **Wait position** is the 1-based count of live waitlist rows for
   the course (a new entry is last, so its position is the new
   count; `AW` re-reads the current position; `DW` returns the
   position held at drop time).

9. **A completed course cannot be taken again.** A learner with a
   `LEARNER_COMPLETED` row for the course gets `AC`; a waiting learner
   who has since completed it is skipped but kept.

## 4. Transaction flows

**Enroll (`E`)** — lock `COURSE` row → learner exists?
(`NF`) → course open + learner active? (`CL`) → duplicate? (`AE`/`AW`)
→ course already completed? (`AC`)
→ prerequisites? (`NP`) → promotion scan → seat free? guarded `ENROLLED_COUNT+1`
(`WHERE ENROLLED_COUNT < CAPACITY`) then insert/reactivate
`ENROLLMENT` (`EN`) : insert `WAITLIST` (`WL`). Commit per §3.7.

**Drop (`D`)** — lock `COURSE` row → learner/course exist?
(`NF`) → active enrollment? mark `D`, guarded `ENROLLED_COUNT−1`,
then promotion scan (`DR`) : live waitlist row? cancel it (`DW`) :
`ND` (no count change, no promotion).

**Promotion scan (on `DR`)** — cursor over live waitlist rows
`ORDER BY WAIT_SEQ`; per candidate, re-check eligibility
(learner active → course open → not already enrolled →
prerequisites); eligible ⇒ reactivate/insert `ENROLLMENT`
(`SOURCE='W'`, `PROMOTED_TS`), flip waitlist row to `P`, guarded
`ENROLLED_COUNT+1`, record in `PROMOTED-LEARNER`, continue while
seats are free; ineligible
⇒ `SKIP_COUNT+1`, stamp `LAST_SKIP_TS`/`LAST_SKIP_REASON`, keep
scanning. Queue exhausted ⇒ seat stays free.

**CICS** — z/OS Connect → IPIC → `CRSR`/`CRSCICS` copies COMMAREA,
forces mode `C`, CALLs `CRSENAL`; on `BRT` it `SYNCPOINT ROLLBACK`
and retries (≤3); then `CRSRTN` validates/formats, and
`SYNCPOINT`/`SYNCPOINT ROLLBACK` follows `TXN-RESULT`.

## 5. FIFO waitlist promotion algorithm

```
on DROP (after the guarded decrement) and on ENROLL:
  for w in SELECT * FROM WAITLIST
            WHERE course=? AND status='W' ORDER BY WAIT_SEQ:
      if eligible(w):            # active, open, prereqs, not enrolled, not completed
          promote(w); record              # until seats or 10 used up
      else:
          w.skip_count++; w.last_skip_ts=now; w.last_skip_reason=why
          continue                        # position + order preserved
  # exhausted: seat remains free; ineligible rows stay 'W'
```

`WAIT_SEQ` identity (`NO CACHE`, `ORDER`) makes insertion order
authoritative across cache loss/restarts; the `(COURSE_ID, STATUS,
WAIT_SEQ)` index serves the scan. Skips never reorder the queue —
skipped learners keep their `WAIT_SEQ` and are re-evaluated (and
counted again) on every later scan until they become eligible,
promote, or drop (`DW`).

## 6. Locking strategy

- **One lock order, always:** no-op `UPDATE` of the `COURSE` row
  first, held to end of unit; then `ENROLLMENT`/`WAITLIST` row
  updates in FIFO order. A single lock order ⇒ no lock-ordering
  deadlocks between CRS units (genuine deadlocks with *other*
  applications still surface as `-911` and are retried).
- The course lock serialises all enrolls/drops for that course, so
  the guarded `ENROLLED_COUNT` updates (`+1 WHERE < CAPACITY`,
  `−1 WHERE > 0`, row-count checked via `GET DIAGNOSTICS`) cannot
  race: two concurrent drops of the same learner yield one `DR`
  (with one promotion) and one `ND` (see CONC).
- `LEARNER` is read without an update lock (status changes are rare
  maintenance operations; a promotion re-reads it inside the scan).

## 7. Retry handling

| Layer | Trigger | Behaviour |
|---|---|---|
| `CRSENAL` | SQLCODE `-911` (deadlock victim) / `-913` (lock timeout) | Batch: roll back and retry, max 3 attempts. CICS: no retry here. Then `BRT` + `TXN-RESULT='R'`. |
| `CRSCICS` | Outcome `BRT` | `SYNCPOINT ROLLBACK`, re-CALL `CRSENAL`, max 3 attempts. |
| Java `CrsClient` | Body outcome `BRT`; GETs also lost replies and HTTP 502/503/504 | Linear backoff, 3 attempts; exhausted `BRT` is returned. |

Enroll and drop are retried only after `BRT`, which follows a
rollback. After a lost reply the Java client throws. Duplicate guards
mean re-executing the
unit cannot double-enroll, double-waitlist or double-promote —
duplicate guards (`AE`/`AW`) make even a hypothetical
commit-then-retry safe.

## 8. Test matrix

| Suite | Cases | Outcomes / properties |
|---|---|---|
| `TEST1.in` (23) | Happy path, duplicates, gates, FIFO, reactivation, invalid/repeated drops | EN WL AE AW NP NF CL DR DW ND; promotion order Carol→Liam→(none); Liam reactivated *via promotion*, Karen *directly*; counts never drift |
| `TEST2.in` (5) | Seeded C0000008 queue [Frank inactive, Carol no-prereq, David ✓, Bob ✓] | DR promotes David (2 skipped, positions kept) → DR promotes Bob (skips again, counts 2) → DR no promotion (counts 3, seat free) → NP → EN into the free seat |
| `CONC.in` (2) + parallel jobs | C0000007 cap 1, 1 enrolled, 9 waitlisted; same drop twice concurrently | Exactly one DR + one promotion (Bob, head of FIFO); other drop ND; final count 1, 8 still waiting in order |
| `tests.http` (15 reqs) | REST equivalents of the above | HTTP 200 + outcome body for every business case |
| `CrsClientTest` (16) | Mock-server Java tests | EN/WL/AE/AW/NP/NF(200)/CL/DR(+promotion)/DW/ND, BRT retry→EN (3 calls), BRT exhausted (3 calls, returns BRT), ID validation with 0 HTTP calls, course/learner mapping, HTTP 500 → `CrsException` |
| `03_verify.sql` (V01–V13) | After every suite | Zero rows: counts, eligibility, duplicates, orphans, skip audit |
| SQL retry (manual) | Deadlock injection | No batch fixture can force `-911` deterministically; covered by the retry loop + Java BRT tests. On z/OS, reproduce with two jobs updating `CRSREG` in opposite lock order and confirm `BRT`→retry→success and V01 still 0 rows. |

Expected batch result: all PASS, RC 0; any FAIL ⇒ RC 8.

## 8.1 UI simulation: registrar workspace

`ui/index.html` is the demonstration surface. It is deliberately an
application workspace, not a marketing page: a 1320 px shell on a
light canvas, a thin utility strip for environment/term/status, a
masthead for identity and section navigation, a four-column summary
strip, then a catalog + detail workspace with a learner record and
activity log below.

| Decision | Implementation |
|---|---|
| Visual system | Deep navy ink `#0e1f34`, institutional blue `#155eef`, quiet slate text, warm white surfaces and 1 px hairlines. No gradients, glows, stock images or decorative charts. |
| Typography | System UI stack with a display weight for headings; small uppercase labels for data columns; tabular numerals for IDs, counts and queue positions. |
| Layout | Desktop grid with catalog and detail columns; below 1000 px they stack. |
| Catalog | Search (title, ID, subject, instructor), availability filters with live counts (All, Open, Seats, Waitlist, Closed) and sort (course code, seats available, waitlist length). Each row is a real button with `aria-pressed`; selection updates detail without navigation. |
| Detail | Course code/status, title, description, instructor, capacity/enrolled/free/waiting, prerequisite chips, seat inventory, reserved-seat meter and FIFO queue order (head, next eligible, queued). Business outcomes appear in a `role="status"` banner. |
| Record | Active / Waiting / Dropped / Complete tabs with counts. Waitlisted rows show retained queue position; drop actions call the same guarded rule engine. |
| Status language | The page shows outcome messages only; codes are used internally. |
| Accessibility | Skip link, landmarks, visible focus rings, 40 px minimum button targets, `aria-live` banner, labelled tabs, `aria-expanded` mobile menu, `/` search shortcut, Escape to close, reduced-motion support. |
| Test seam | The complete rule engine remains in `<script id="rules">`; `ui.test.js` extracts and executes it without a browser. |

An earlier version of the page was browser-checked with Chrome headless at 1440×900, 1024×768,
768×900, 390×844 and 320×900. Checks covered zero horizontal
overflow, catalog-before-detail ordering on narrow screens, mobile
menu open/close, keyboard focus, search/filter/sort counts, enroll,
drop, waitlist join/leave, promotion and the inactive-learner gate.

## 9. Known limitations

**Open defects**

- `server.xml` service settings are unverified and likely need IBM
  z/OS Connect tooling.
- `CRSINQ` has no paging (40 courses, 50 enrollments, 50 waitlist
  entries per reply).

**Design limits**

- **First build is unverified on real z/OS**: COBOL compile, bind, CSD install and z/OS
  Connect deployment must be done on site; JCL/CSD/syntax details
  (proc names, `IN DATABASE`, identity-column options, IPIC
  connection fields) are site-adjusted.
- **No event on capacity change.** If capacity is *increased* while a
  queue exists, extra seats are only filled by subsequent
  enroll/drop activity (no bulk promotion job). `M8` in
  `03_maintenance.sql` reports this state (V07 flags it).
- **`CL` conflation** (§3.1): callers needing to distinguish
  closed-course from inactive-learner must read `message`.
- **Waitlist `DW` keeps history** (`STATUS='X'`); there is no
  un-drop for a waitlist entry — re-enrolling creates a *new*
  waitlist row at the tail (tail position is by design).
- **No authentication/authorization** on the REST API as specified;
  add z/OS Connect security (HTTP basic / registry) before exposing
  it beyond a trusted network.
- **Identity gaps:** Db2 identity values may skip (rollback, cache);
  only *relative* `WAIT_SEQ` order is meaningful — code and tests
  never assume contiguity.
- **UI workspace is a simulation**, not a client of the REST API; its
  state resets on reload. It mirrors `CRSENAL` in JavaScript for
  demonstration, including FIFO waitlists, prerequisite gates,
  inactive/closed gates and automatic promotion.
