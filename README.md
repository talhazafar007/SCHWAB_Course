# Course Registration System for IBM z/OS

A complete, production-style course-registration system built on
IBM z/OS: **Enterprise COBOL** (callable service `CRSENAL`), **Db2 for
z/OS** (schema `CRSREG`), **CICS** (transaction `CRSR`), **z/OS Connect**
(REST API `/crs/v1`), and a dependency-free **Java 17** client.

Learners enroll in courses, are waitlisted (FIFO) when a course is
full, and drop courses. Dropping frees a seat and automatically
promotes the next *eligible* waitlisted learner; ineligible learners
are skipped but keep their queue position. Prerequisites are checked
at enrollment and re-checked at promotion. Every business outcome
returns **HTTP 200** through the REST API with the outcome code in
the response body.

---

## 1. Project overview

| Concern | Implementation |
|---|---|
| Business logic | `cobol/CRSENAL.cbl` — one CALL = one Db2 unit of work |
| Link area | `cobol/copybooks/CRSLINK.cpy` — 260-byte contiguous COMMAREA |
| Batch tests | `cobol/CRSDRY.cbl` — fixed-column driver, RC 8 on failure |
| CICS | `cobol/CRSCICS.cbl` (wrapper) + `cobol/CRSRTN.cbl` (return formatter), `cics/CRSGRP.csd` |
| Read requests | `cobol/CRSINQ.cbl` + `cobol/copybooks/CRSILINK.cpy` (transaction `CRSQ`) |
| Database | `db2/01_create.sql`, `02_seed.sql`, `03_verify.sql`, `db2/prerequisite/*` |
| REST API | `zosconnect/openapi.yaml` + `zosconnect/server.xml` |
| Java client | `java/` — JDK `HttpClient` only, zero dependencies |
| Tests | `tests/TEST1.in`, `TEST2.in`, `CONC.in`, `tests.http` |
| UI | `ui/index.html` — offline registrar workspace (same rules, in JS); professional responsive app shell, no backend connection |

Outcome codes (identical in COBOL, REST, Java and the UI):

`EN` enrolled/reactivated · `WL` waitlisted · `AE` already enrolled ·
`AW` already waitlisted · `NP` prerequisite not met · `NF` learner or
course not found · `CL` course closed **or** learner inactive (the
single "not open" code in the mandated code list; `message`
distinguishes the two) · `DR` dropped · `DW` dropped from waitlist ·
`ND` not dropped · `AC` course already completed · `BRT` blocked — retry transaction · `ER` error.

**Documentation map:** `README.md` (build, deploy, run), `DESIGN.md`
(requirements and design), `DEMO_PROMPTS.md` (prompt design) and
`slice/` (assessed work with its own documents). The source files are
authoritative.

## 2. Architecture

```
Java client / tests.http / ui mockup
        |  HTTPS (HTTP 200 + outcome code in body)
        v
z/OS Connect  (/crs/v1, openapi.yaml, server.xml)
        |  IPIC, CICS transaction CRSR, 260-byte COMMAREA (CRSLINK)
        v
CRSCICS (CICS wrapper: SYNCPOINT / SYNCPOINT ROLLBACK, BRT retry)
        |  CALL CRSENAL USING CRSLINK
        v
CRSENAL  <-->  Db2 for z/OS  (CRSREG.*)     batch: CRSDRY -> CRSENAL
        |  COURSE row locked (no-op UPDATE); guarded ENROLLED_COUNT;
        |  FIFO WAITLIST scan with skip policy; -911/-913 retried x3
        v
CRSRTN (validates/formats the return area for z/OS Connect)
```

See `DESIGN.md` for the full design: tables, transaction flows, the
FIFO promotion algorithm, locking strategy and retry handling.

## 3. Directory structure

```
course-registration/
├── db2/
│   ├── 01_create.sql            schema + 6 tables, constraints, indexes
│   ├── 02_seed.sql              deterministic seed (incl. TEST2/CONC fixtures)
│   ├── 03_verify.sql            V01..V13 integrity queries (0 rows = valid)
│   └── prerequisite/
│       ├── 01_add_prereq.sql
│       ├── 02_remove_prereq.sql
│       └── 03_maintenance.sql   (count repair, close/open, cycle check…)
├── cobol/
│   ├── CRSENAL.cbl              callable service
│   ├── CRSDRY.cbl               batch test driver
│   ├── CRSCICS.cbl              CICS COMMAREA wrapper
│   ├── CRSRTN.cbl               return-area formatter
│   ├── CRSINQ.cbl               read-only program for the GETs
│   └── copybooks/
│       ├── CRSLINK.cpy          260-byte COMMAREA
│       └── CRSILINK.cpy         29834-byte read COMMAREA
├── cics/
│   └── CRSGRP.csd               PROGRAM / TRANSACTION / DB2ENTRY / IPIC
├── zosconnect/
│   ├── openapi.yaml             /crs/v1/courses, /courses/{id},
│   │                            /learners/{id}, /learners/{id}/enrollments,
│   │                            POST + DELETE …/enrollments/{courseId}
│   └── server.xml               service properties + Liberty fragment
├── java/
│   ├── src/main/java/com/ibm/crs/client/
│   │   ├── CrsClient.java       HTTP client, BRT retry, ID validation
│   │   ├── CrsEnrollmentResult.java
│   │   ├── CrsOutcome.java      CrsException.java
│   │   ├── model/               Course, Learner, Enrollment, LearnerEnrollments
│   │   └── internal/Json.java   dependency-free JSON parser
│   └── src/test/java/com/ibm/crs/client/
│       └── CrsClientTest.java   mock-server tests (main runner)
├── tests/
│   ├── TEST1.in                 23 functional tests (fixed-column)
│   ├── TEST2.in                 5 skip-policy tests (seeded C0000008 queue)
│   ├── CONC.in                  2 concurrency/idempotency tests (C0000007)
│   └── tests.http               REST requests (IntelliJ/VS Code/curl)
├── ui/
│   └── index.html               professional registrar workspace (self-contained)
├── slice/                       bounded one-offering runnable slice
│   ├── CourseWaitlistService.java  in-memory service + CLI (Java 17)
│   ├── CourseWaitlistTest.java     15 focused tests (Criteria 1-6)
│   ├── DESIGN.md  README.md
├── DEMO_PROMPTS.md              orchestrated prompt design
├── README.md
├── DESIGN.md
```

## 4. Prerequisites

**On z/OS**

- IBM z/OS (3.x), Enterprise COBOL compiler, Db2 for z/OS (13.x),
  CICS TS (6.x), z/OS Connect (2023.x+) with Liberty.
- A Db2 subsystem with a database `CRSREGDB` (or adjust the
  `IN DATABASE CRSREGDB` clauses), and an application ID with
  table-creation privileges for `CRSREG`, later the bind owner.
- SDSF/ISPF, JCL, and a CICS region that can be installed with a
  CSD group; TCP/IP for IPIC between z/OS Connect and CICS.

**Off z/OS (this checkout)**

- Java 17+ (`javac`/`java`) to build and test the Java client.
- Any text editor; a browser for `ui/index.html`.
- No Maven/Gradle, no npm, no Python packages — the Java client and
  tests use only the JDK.

## 5. Build instructions

There is no build system to set up. The Java client builds with
`javac` directly (§9). The COBOL programs build on z/OS with the
procedure in §7; the SQL runs in Db2 (§6); the CICS and z/OS Connect
pieces deploy with §8/§9. The UI needs no build at all.

## 6. DB2 setup

1. Create the database (once, as DBA):
   ```sql
   CREATE DATABASE CRSREGDB
     STOGROUP SYSSTOGY
     BUFFERPOOL BP0;
   ```
   Or delete `IN DATABASE CRSREGDB` from `01_create.sql` to use the
   default database.
2. Run `db2/01_create.sql` (qualifier `CRSREG`, exactly six tables:
   `LEARNER`, `COURSE`, `COURSE_PREREQ`, `LEARNER_COMPLETED`,
   `ENROLLMENT` with PK `(COURSE_ID, LEARNER_ID)`, and `WAITLIST`
   with identity `WAIT_SEQ` `NO CACHE`/`ORDER`, plus
   `SKIP_COUNT`/`LAST_SKIP_TS`/`LAST_SKIP_REASON`).
3. Run `db2/02_seed.sql` to load the deterministic seed (15 learners,
   8 courses, prerequisites, completed courses, the C0000007 CONC
   fixture — capacity 1, 1 enrolled, 9 waitlisted — and the C0000008
   TEST2 skip-policy queue).
4. Run `db2/03_verify.sql`. **Every query must return zero rows.**
   Re-run it after every test suite and maintenance script.

Prerequisite maintenance lives in `db2/prerequisite/`:
`01_add_prereq.sql` / `02_remove_prereq.sql` (edit the two literals
first) and `03_maintenance.sql` (§M1–M8: recompute `ENROLLED_COUNT`,
activate/deactivate learners, close/reopen courses, recursive
prerequisite-cycle check, queue and seat reports).

**Re-seeding between test suites is mandatory:** drop and recreate
the schema (steps 2–3) before each of `TEST1`, `TEST2`, `CONC`, or
run them once in that order on a fresh seed (TEST1 does not touch
C0000007/C0000008, so TEST1 → TEST2 → CONC on one seed also works —
see `DESIGN.md`).

## 7. DB2 bind procedures

`CRSENAL` embeds SQL, so it must be bound (or rebound after any SQL
change) with the correct plan/package and the `CRSREG` qualifier:

```jcl
//BINDSTP JOB CLASS=A,MSGCLASS=X
//BIND    EXEC PGM=IKJEFT01
//SYSPRINT DD SYSOUT=*
//SYSIN DD *
  BIND PACKAGE(CRSENAL) MEMBER(CRSENAL) -
    QUALIFIER(CRSREG) ACTION(REPLACE) LIST(*) -
    OWNER(<APPID>) ENCODING(UTF-8)
  BIND PACKAGE(CRSENAL) MEMBER(CRSINQ) -
    QUALIFIER(CRSREG) ACTION(REPLACE) -
    OWNER(<APPID>) ENCODING(UTF-8)
  BIND PLAN(CRSENAL) PKLIST(CRSENAL.*) -
    QUALIFIER(CRSREG) ACTION(REPLACE) LIST(*)
  REBIND PLAN(CRSENAL) RESOLVE(*) LIST(*)
```

SQL is in two programs: `CRSENAL` (enroll and drop) and `CRSINQ`
(reads). `CRSDRY`, `CRSCICS` and `CRSRTN` contain no SQL. Always
`REBIND` after running `01_create.sql` or any `ALTER`.

## 8. COBOL compile instructions

Compile with Enterprise COBOL, `SQL=DB2`, and the copybook library
containing `CRSLINK.cpy`:

```jcl
//CRSLOAD JOB CLASS=A,MSGCLASS=X
//COB     EXEC PROC=IGYWC,PARM='SQL,OPT(0),APSYNTX'
//         PARM.COB='SQL,LIB(CRS.COBOL.COPYLIB)'
//COB.CRSENAL.SYSIN DD DSN=CRS.COBOL.SOURCE(CRSENAL),DISP=SHR
//COB.CRSENAL.SYSLIB DD DSN=CRS.COBOL.COPYLIB,DISP=SHR
//COB.CRSENAL.SYSLIN DD DSN=CRS.LOADLIB(CRSENAL),DISP=SHR
//COB.CRSENAL.SYSPRINT DD SYSOUT=*
//COB.CRSENAL.SYSUT1 DD SYSOUT=*
//         EXEC PROC=IGYWC,PARM='SQL,OPT(0)'
//COB.CRSDRY.SYSIN DD DSN=CRS.COBOL.SOURCE(CRSDRY),DISP=SHR
//COB.CRSDRY.SYSLIB DD DSN=CRS.COBOL.COPYLIB,DISP=SHR
//COB.CRSDRY.SYSLIN DD DSN=CRS.LOADLIB(CRSDRY),DISP=SHR
//COB.CRSDRY.SYSPRINT DD SYSOUT=*
//         EXEC PROC=IGYWC,PARM='SQL,OPT(0)'
//COB.CRSCICS.SYSIN DD DSN=CRS.COBOL.SOURCE(CRSCICS),DISP=SHR
//COB.CRSCICS.SYSLIB DD DSN=CRS.COBOL.COPYLIB,DISP=SHR
//COB.CRSCICS.SYSLIN DD DSN=CRS.LOADLIB(CRSCICS),DISP=SHR
//COB.CRSCICS.SYSPRINT DD SYSOUT=*
//         EXEC PROC=IGYWC,PARM='SQL,OPT(0)'
//COB.CRSRTN.SYSIN DD DSN=CRS.COBOL.SOURCE(CRSRTN),DISP=SHR
//COB.CRSRTN.SYSLIB DD DSN=CRS.COBOL.COPYLIB,DISP=SHR
//COB.CRSRTN.SYSLIN DD DSN=CRS.LOADLIB(CRSRTN),DISP=SHR
//COB.CRSRTN.SYSPRINT DD SYSOUT=*
//         EXEC PROC=IGYWC,PARM='SQL,OPT(0)'
//COB.CRSINQ.SYSIN DD DSN=CRS.COBOL.SOURCE(CRSINQ),DISP=SHR
//COB.CRSINQ.SYSLIB DD DSN=CRS.COBOL.COPYLIB,DISP=SHR
//COB.CRSINQ.SYSLIN DD DSN=CRS.LOADLIB(CRSINQ),DISP=SHR
//COB.CRSINQ.SYSPRINT DD SYSOUT=*
```

(Adapt the procedure/step names to your site's `IGYWC` proc; the
essential options are `SQL` and a `SYSLIB` concatenation that
contains `CRSLINK.cpy`.) Link-edit each object into `CRS.LOADLIB`
(`CRSENAL`, `CRSDRY`, `CRSCICS`, `CRSRTN`, `CRSINQ`) with `PGM=IEWL`,
then bind per §7.

Batch test job (`CRSDRY`): allocate `TESTIN` to the test file
(e.g. `TEST1.in`, 80-byte records) and `SYSOUT` for the report.
The driver prints `PASS`/`FAIL` per request, a summary, and ends
with **return code 8 if any test fails**.

## 9. CICS deployment steps

1. Change the site values named at the top of `cics/CRSGRP.csd`, run
   it through DFHCSDUP as `SYSIN`, then:
   ```
   CEDA INSTALL GROUP(CRSGRP)
   ```
   This defines PROGRAMs `CRSCICS`/`CRSENAL`/`CRSRTN`/`CRSINQ`,
   TRANSACTIONs `CRSR` and `CRSQ`, the Db2 connection, entry and
   transaction definitions, and the IPIC listener and connection.
2. Ensure the Db2 connection and plan `CRSENAL` (§7) is active and the
   CICS region user has Db2 update authority on `CRSREG.*`.
3. Start the region (or `CEDA SET` the group; new transactions
   pick it up without a restart in most setups).
4. Smoke-test from a CICS terminal/bridge: invoke transaction
   `CRSR` with a 260-byte CRSLINK COMMAREA (Action `E`, a learner,
   a course, commit mode `C`) and confirm `OUTCOME`/`TXN-RESULT`
   come back and the Db2 row appears after SYNCPOINT.

## 10. z/OS Connect deployment

1. Copy `zosconnect/openapi.yaml` and `server.xml` to the z/OS
   Connect server directory, merging the `server.xml` fragment
   (feature `zosconnect-1.0`, `crsService`, `CRSIPIC` connection)
   into the server's `server.xml`.
2. Set `host`/`port` (and the CICS host/port in the IPIC
   connection) to your site's values; confirm the IPIC listener in
   CICS matches `CRSIPIC`.
3. Restart the z/OS Connect server (or use its admin console to
   re-read the configuration).
4. Verify: `GET /crs/v1/courses` returns the seeded catalog, and
   `POST /crs/v1/learners/L000000011/enrollments/C0000001`
   returns HTTP 200 with `"outcome":"EN"`. Run the full request
   list in `tests/tests.http`.

## 11. Java client build and run instructions

No Maven, no dependencies — JDK 17+ only:

```bash
cd course-registration/java
# Compile main + tests
find src -name '*.java' > sources.txt          # or list files manually
javac -d out @sources.txt
# Run the mock-server tests (16 tests)
java -cp out com.ibm.crs.client.CrsClientTest
# Expected: "=== CrsClientTest: 16 passed, 0 failed ===" (exit 0)
```

Usage from your own Java 17 program:

```java
CrsClient client = new CrsClient("https://zosconnect.example.com:9443");
CrsEnrollmentResult r = client.enroll("L000000001", "C0000001");
System.out.println(r.outcome());          // "EN"
Course c = client.getCourse("C0000001");  // seats + prerequisites
```

`CrsClient` validates IDs (learner 10 chars, course 8 chars, A–Z/0–9)
*before* any HTTP call, returns every business outcome as a
`CrsEnrollmentResult` (never throws for EN/WL/AE/…), retries `BRT`
(and, for reads, HTTP 502/503/504) up to 3 times, and throws
`CrsException` only for transport/HTTP failures.

## 12. Test execution instructions

**Db2 batch suites (on z/OS).** Fresh-seed first (§6), then run
`CRSDRY` once per file with `TESTIN` allocated accordingly:

| File | Tests | What it proves |
|---|---|---|
| `TEST1.in` | 23 | EN/WL/AE/AW/NP/NF/CL/DR/DW/ND, FIFO promotion, reactivation (direct + via promotion), repeated/invalid drops |
| `TEST2.in` | 5 | Skip policy on seeded C0000008 queue: inactive + prereq-missing learners skipped (positions kept, skip counts 1→3), seat stays free when the queue is exhausted |
| `CONC.in` | 2 | C0000007 (cap 1, 1 enrolled, 9 waitlisted): first drop DR promotes Bob only; duplicate concurrent drop ND — one promotion, no over-enrollment |

Expected: all `PASS`, summary shows 0 failed, **RC 0**. Any `FAIL`
→ **RC 8**. After each suite, run `db2/03_verify.sql` (0 rows) and
check C0000007: `ENROLLED_COUNT = 1`, exactly one `STATUS='P'`
waitlist row (Bob, first in FIFO order), 8 rows still `STATUS='W'`.

**Concurrency (two parallel jobs).** Run two `CRSDRY` jobs in
parallel against the same Db2 subsystem, each reading `CONC.in`.
Exactly one job's `CNC-0001` gets `DR` + promotion of
`L000000002`; the other's concurrent drop of the same (already
dropped) learner gets `ND`. The COURSE row lock serialises
the two units of work, so the seat count can never exceed capacity.
Verify with the queries above and `03_verify.sql` V01/V02.

**REST tests.** Run `tests/tests.http` (IntelliJ HTTP Client,
VS Code REST Client, or the curl equivalents at the bottom of the
file) against a deployed z/OS Connect (§10).

**Java tests.** `java -cp out com.ibm.crs.client.CrsClientTest`
(§11) — mock server, 16 tests: all outcomes, BRT retry success and
exhaustion, validation without HTTP, course/learner mapping, HTTP
500 handling.

**UI.** Open `ui/index.html` in any browser (no server needed). It is
signed in as the candidate Talha Zafar (`L000000016`, page only, not in
the Db2 seed), who starts with two enrollments and one completed
course. A completed course cannot be taken again. Run the rule tests
with `node ui/ui.test.js` (16 tests). The page is **not connected to a
backend**.

## 13. z/OS-specific assumptions

See
`DESIGN.md` §"Known limitations". In short: COBOL/SQL/CICS/z/OS
Connect code was authored and cross-checked off-mainframe (Java
compiled and tested locally; test expectations simulated) but has
not been compiled or executed on a real z/OS system in this
environment — first compile/bind/deploy on your subsystem and run
`03_verify.sql` + the three batch suites before trusting it in
production.

## 14. Current state (4 December 2026)

| Part | State |
|---|---|
| Assessment slice | 15/15 tests pass |
| Java client | 16/16 tests pass against a mock server |
| Demo page rules | 16/16 tests pass |
| COBOL, Db2, CICS, z/OS Connect | Never compiled or run |

Open issues are listed in `DESIGN.md` §9. No ZIP archive is kept in
this folder.
