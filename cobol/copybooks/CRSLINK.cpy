      *----------------------------------------------------------------*
      * CRSLINK.cpy - COMMAREA / callable-service link area for CRSREG *
      *                                                                *
      * One contiguous area: no gaps, no edited PICTURE clauses        *
      * (no ZZ, 9(3), $$, commas etc. - every field is X, 9 or binary *
      * COMP so the layout is identical for COBOL batch callers, the   *
      * CICS wrapper CRSCICS and the z/OS Connect mapping).            *
      *                                                                *
      * Total length: 260 bytes.                                       *
      *   1 + 10 + 8 + 1 + 3 + 4 + 4 + 4 + (10 x 12) + 4 + 100 + 1     *
      *                                                                *
      * ACTION     'E' enroll / 'D' drop (input)                       *
      * LEARNER-ID X(10)  e.g. L000000001 (input, space padded)        *
      * COURSE-ID  X(8)   e.g. C0000001  (input, space padded)         *
      * COMMIT-MODE 'B' batch (CRSENAL commits) /                      *
      *             'C' CICS owns the transaction: CRSENAL does NOT    *
      *             COMMIT/ROLLBACK; it returns TXN-RESULT 'C'/'R' so  *
      *             CRSCICS can SYNCPOINT / SYNCPOINT ROLLBACK.        *
      * OUTCOME    code, space padded:                                 *
      *             EN enrolled (incl. reactivation of a dropped row)  *
      *             WL waitlisted (new live WAITLIST row)              *
      *             AE already enrolled (no new row)                   *
      *             AW already waitlisted (no new row)                 *
      *             NP prerequisite not met                            *
      *             AC course already completed                        *
      *             NF learner or course not found                     *
      *             CL course closed OR learner inactive               *
      *                (single "not open" code in the mandated code    *
      *                list; MESSAGE distinguishes the two cases)      *
      *             DR dropped (active enrollment dropped)             *
      *             DW dropped from waitlist (live W row cancelled)    *
      *             ND not dropped (already dropped / no enrollment)   *
      *             BRT blocked - retry transaction (SQLCODE -911/-913 *
      *                persisted after 3 attempts; caller retries)     *
      *             ER unexpected error (SQLCODE in LINK-SQLCODE)      *
      * WAIT-POS   1-based FIFO position among live waitlist rows;     *
      *            0 when not waitlisted.  For DW it is the position   *
      *            held at the moment of the waitlist drop.            *
      * PROMOTED-COUNT / SKIPPED-COUNT: promotion-scan result of a DR. *
      * PROMOTED-LEARNER: promoted learners in promotion order;        *
      *            PRO-RESULT is 'EN' for a promotion.                 *
      * SQLCODE    last Db2 SQLCODE (0 = ok).                          *
      * MESSAGE    human-readable detail (never parsed by callers).    *
      * TXN-RESULT 'C' committable / 'R' rolled back (or to roll back).*
      *----------------------------------------------------------------*
       01  CRSLINK.
           05  LINK-ACTION          PIC X.
           05  LINK-LEARNER-ID      PIC X(10).
           05  LINK-COURSE-ID       PIC X(8).
           05  LINK-COMMIT-MODE     PIC X.
           05  LINK-OUTCOME         PIC X(3).
           05  LINK-WAIT-POS        PIC S9(9) COMP.
           05  LINK-PROMOTED-COUNT  PIC S9(9) COMP.
           05  LINK-SKIPPED-COUNT   PIC S9(9) COMP.
           05  PROMOTED-LEARNER.
               10  PRO-30 OCCURS 10 TIMES.
                   15  PRO-LEARNER-ID   PIC X(10).
                   15  PRO-RESULT       PIC X(2).
           05  LINK-SQLCODE         PIC S9(9) COMP.
           05  LINK-MESSAGE         PIC X(100).
           05  LINK-TXN-RESULT      PIC X.
