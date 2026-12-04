# Slice — Runnable One-Offering Waitlist Service

Minimal, dependency-free Java 17 implementation of the assessed
feature: enroll, drop and FIFO waitlist promotion for **one**
course offering (`C0000001`, capacity 2, prerequisite `C0000000`).
See `DESIGN.md` for the spec.

## Setup & run (no build tools, JDK 17+ only)

```bash
# run inside this folder

# Automated tests (15 tests, exit 1 on failure):
javac CourseWaitlistService.java CourseWaitlistTest.java
java CourseWaitlistTest
# Expected: "=== CourseWaitlistTest: 15 passed, 0 failed ==="

# Interactive CLI (single-file launch, no javac needed):
java CourseWaitlistService.java
```

CLI commands (one per line): `enroll <id>`, `drop <id>`,
`complete <id>`, `uncomplete <id>`, `pass <id>`, `deactivate <id>`,
`activate <id>`, `status`, `reset`, `help`, `exit`. Example:

```
complete A
complete B
complete C
enroll A        -> EN
enroll B        -> EN
enroll C        -> WL (position 1)
enroll C        -> AW
drop A          -> DR, promotedLearners=[C]
status          -> enrolled=[B, C] waitlist=[]
```

## Test-to-criterion map (Acceptance Criteria 1–6)

| Test | Criterion | What it proves |
|---|---|---|
| T1 | 1 | Enroll succeeds with capacity + prerequisite met |
| T2 | 1 | Prerequisite failure → `NP`, no record |
| T3 | 2 | Full → `WL` once, FIFO positions 1, 2 |
| T4 | 2 | Duplicates → `AE`/`AW`, single records |
| T5 | 3 | Drop promotes FIFO head (`DR`, promoted=[C]) |
| T6 | 4 | Ineligible front skipped, retained, skip counted |
| T7 | 4 | Exhausted queue → seat free, skips accumulate |
| T8 | 5 | Invalid/repeated drops → `ND`, counts intact |
| T9 | 5 | Waitlist drop → `DW`; drop + re-enroll → `EN` |
| T10 | 4–5 | Inactive → `CL`, never promoted |
| T11 | 6 | Concurrency: 20 threads → exactly 2 `EN`, capacity holds |
| T12 | 6 | Concurrency: same learner ×10 → 1 `EN` + 9 `AE` |
| T13 | 3 | Newcomer cannot take a free seat ahead of eligible waiters |
| T14 | 4 | Completed course → `AC`; completed waiter skipped |
| T15 | 4 | Inactive learner → `CL`, even if enrolled or waitlisted |

Every test also calls `assertInvariants()` (capacity, no duplicates,
no enrolled-and-waitlisted overlap).
