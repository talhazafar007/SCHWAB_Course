       IDENTIFICATION DIVISION.
       PROGRAM-ID. CRSENAL.
       AUTHOR. CRSREG PROJECT.
       DATE-WRITTEN. 2025.
      *
      * CRSENAL - Callable course-registration service (unit of work).
      *
      * One CALL equals one unit of work.  The COURSE row is locked
      * with a no-op UPDATE first, held for the call, which serialises
      * enrollments/drops for the same course and makes the guarded
      * ENROLLED_COUNT updates race-free.  Deadlock / timeout
      * (SQLCODE -911 / -913) is retried up to 3 attempts in batch
      * mode; in CICS mode (LINK-COMMIT-MODE = 'C') CRSENAL never
      * COMMITs - it returns LINK-TXN-RESULT 'C'/'R' and CRSCICS
      * issues SYNCPOINT / SYNCPOINT ROLLBACK.
      *
      * Business outcomes are data, not errors: EN WL AE AW NP NF CL
      * DR DW ND AC BRT ER (see CRSLINK.cpy).  Only BRT/ER set
      * LINK-TXN-RESULT = 'R'.
      *
       ENVIRONMENT DIVISION.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01  WS-STATE.
           05  WS-ATTEMPT          PIC 9(4) COMP.
           05  WS-DONE             PIC X VALUE 'N'.
           05  WS-RETRY-FLAG       PIC X VALUE 'N'.
           05  WS-ROW-COUNT        PIC S9(9) COMP.
           05  WS-ERR-FLAG         PIC X VALUE 'N'.
           05  WS-COURSE-FOUND     PIC X VALUE 'N'.
           05  WS-LRN-FOUND        PIC X VALUE 'N'.
      *
       01  WS-COURSE.
           05  WS-CRSE-ID          PIC X(8).
           05  WS-CRSE-TITLE       PIC X(80).
           05  WS-CRSE-CAPACITY    PIC S9(9) COMP.
           05  WS-CRSE-ENROLLED    PIC S9(9) COMP.
           05  WS-CRSE-STATUS      PIC X.
      *
       01  WS-LEARNER.
           05  WS-LRN-ID           PIC X(10).
           05  WS-LRN-NAME         PIC X(60).
           05  WS-LRN-STATUS       PIC X.
      *
       01  WS-ENROLL.
           05  WS-ENR-STATUS       PIC X.
           05  WS-ENR-SOURCE       PIC X.
           05  WS-ENR-FOUND        PIC X VALUE 'N'.
      *
       01  WS-WAIT.
           05  WS-WL-SEQ           PIC S9(18) COMP.
           05  WS-WL-STATUS        PIC X.
           05  WS-WL-FOUND         PIC X VALUE 'N'.
           05  WS-WL-COUNT         PIC S9(9) COMP.
      *
       01  WS-PREREQ.
           05  WS-PRQ-COURSE       PIC X(8).
           05  WS-PRQ-MISSING      PIC X(8).
           05  WS-PRQ-OK           PIC X VALUE 'Y'.
           05  WS-PRQ-LRN          PIC X(10).
      *
       01  WS-FREE                 PIC S9(9) COMP.
       01  WS-SQLCODE-TEXT         PIC -(9)9.
      *
       01  WS-PROMOTE.
           05  WS-PRM-IDX          PIC 9(4) COMP.
           05  WS-PRM-LEARNER      PIC X(10).
           05  WS-PRM-STATUS       PIC X.
           05  WS-PRM-SKIP         PIC S9(9) COMP.
           05  WS-PRM-REASON       PIC X(200).
           05  WS-PRM-ELIGIBLE     PIC X VALUE 'N'.
      *
       01  WS-MISC.
           05  WS-TMP-COUNT        PIC S9(9) COMP.
           05  WS-OUTCOME          PIC X(2).
           05  WS-MESSAGE          PIC X(100).
           05  WS-ELIG-REASON      PIC X(200).
      *
           EXEC SQL
               INCLUDE SQLCA
           END-EXEC.
      *
       LINKAGE SECTION.
       COPY CRSLINK.
      *
       PROCEDURE DIVISION USING CRSLINK.
       MAIN-PARA.
           PERFORM INIT-LINK
           IF LINK-ACTION NOT = 'E' AND LINK-ACTION NOT = 'D'
               MOVE 'ER' TO LINK-OUTCOME
               MOVE 'INVALID ACTION - MUST BE E OR D' TO LINK-MESSAGE
               MOVE 'R' TO LINK-TXN-RESULT
               MOVE 0 TO LINK-SQLCODE
               GO TO COMMIT-AND-EXIT
           END-IF
           MOVE 0 TO WS-ATTEMPT
           MOVE 'N' TO WS-DONE
           PERFORM UNTIL WS-DONE = 'Y'
               ADD 1 TO WS-ATTEMPT
               MOVE 'N' TO WS-RETRY-FLAG
               MOVE 'N' TO WS-ERR-FLAG
               PERFORM INIT-LINK
               PERFORM DO-UNIT-OF-WORK
               IF WS-RETRY-FLAG = 'Y'
      *            CICS mode may not ROLLBACK here: CRSCICS issues
      *            SYNCPOINT ROLLBACK and calls again.
                   IF LINK-COMMIT-MODE = 'C' OR WS-ATTEMPT >= 3
                       PERFORM SET-BLOCKED
                       MOVE 'Y' TO WS-DONE
                   ELSE
                       EXEC SQL
                           ROLLBACK
                       END-EXEC
                       PERFORM BACKOFF
                   END-IF
               ELSE
                   MOVE 'Y' TO WS-DONE
               END-IF
           END-PERFORM.
       COMMIT-AND-EXIT.
           PERFORM APPLY-COMMIT-MODE
           EXIT PROGRAM.
      *
       INIT-LINK.
           STRING LINK-LEARNER-ID DELIMITED BY SIZE
                  INTO WS-LRN-ID
           END-STRING
           STRING LINK-COURSE-ID DELIMITED BY SIZE
                  INTO WS-CRSE-ID
           END-STRING
           MOVE SPACES TO LINK-OUTCOME LINK-MESSAGE
           MOVE 0 TO LINK-SQLCODE
           PERFORM CLEAR-RESULTS
           MOVE 'C' TO LINK-TXN-RESULT.
      *
       CLEAR-RESULTS.
           MOVE 0 TO LINK-WAIT-POS LINK-PROMOTED-COUNT
                      LINK-SKIPPED-COUNT
           PERFORM VARYING WS-PRM-IDX FROM 1 BY 1 UNTIL WS-PRM-IDX > 10
               MOVE SPACES TO PRO-LEARNER-ID(WS-PRM-IDX)
               MOVE SPACES TO PRO-RESULT(WS-PRM-IDX)
           END-PERFORM.
      *
       SET-BLOCKED.
           MOVE 'BRT' TO LINK-OUTCOME
           MOVE 'BLOCKED - RETRY TRANSACTION' TO LINK-MESSAGE
           MOVE 'R' TO LINK-TXN-RESULT
           PERFORM CLEAR-RESULTS.
      *
       DO-UNIT-OF-WORK.
           EVALUATE LINK-ACTION
               WHEN 'E'
                   PERFORM DO-ENROLL
               WHEN 'D'
                   PERFORM DO-DROP
           END-EVALUATE.
      *
      *================================================================
      * ENROLL (Action E)
      *================================================================
       DO-ENROLL.
           PERFORM LOCK-COURSE-ROW
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-COURSE-FOUND = 'N'
               PERFORM SET-NF
               EXIT PARAGRAPH
           END-IF
           PERFORM SELECT-LEARNER
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-LRN-FOUND = 'N'
               PERFORM SET-NF
               EXIT PARAGRAPH
           END-IF
      *    Open/active gate.  CL is the single "not open" code in the
      *    mandated code list; MESSAGE distinguishes course-closed
      *    from learner-inactive.
           IF WS-CRSE-STATUS NOT = 'O'
               MOVE 'CL' TO LINK-OUTCOME
               STRING 'COURSE ' DELIMITED BY SIZE
                      WS-CRSE-ID DELIMITED BY SIZE
                      ' IS CLOSED' DELIMITED BY SIZE
                      INTO LINK-MESSAGE
               END-STRING
               EXIT PARAGRAPH
           END-IF
           IF WS-LRN-STATUS NOT = 'A'
               MOVE 'CL' TO LINK-OUTCOME
               STRING 'LEARNER ' DELIMITED BY SIZE
                      WS-LRN-ID DELIMITED BY SIZE
                      ' IS INACTIVE' DELIMITED BY SIZE
                      INTO LINK-MESSAGE
               END-STRING
               EXIT PARAGRAPH
           END-IF
      *    Duplicate checks BEFORE prerequisite/seat logic: an
      *    already-enrolled or already-waitlisted learner gets AE/AW
      *    and no new row is created.
           PERFORM SELECT-ENROLLMENT
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-ENR-FOUND = 'Y' AND WS-ENR-STATUS = 'A'
               MOVE 'AE' TO LINK-OUTCOME
               MOVE 'ALREADY ENROLLED' TO LINK-MESSAGE
               EXIT PARAGRAPH
           END-IF
           PERFORM SELECT-WAITLIST
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-WL-FOUND = 'Y'
               MOVE 'AW' TO LINK-OUTCOME
               MOVE 'ALREADY WAITLISTED' TO LINK-MESSAGE
               MOVE WS-WL-COUNT TO LINK-WAIT-POS
               EXIT PARAGRAPH
           END-IF
      *    A passed course cannot be taken again.
           MOVE WS-LRN-ID TO WS-PRQ-LRN
           PERFORM CHECK-COMPLETED
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-TMP-COUNT > 0
               MOVE 'AC' TO LINK-OUTCOME
               MOVE 'COURSE ALREADY COMPLETED' TO LINK-MESSAGE
               EXIT PARAGRAPH
           END-IF
      *    Prerequisite gate (checked again at promotion time).
           PERFORM CHECK-PREREQS
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-PRQ-OK = 'N'
               MOVE 'NP' TO LINK-OUTCOME
               STRING 'PREREQ NOT MET: ' DELIMITED BY SIZE
                      WS-PRQ-MISSING DELIMITED BY SIZE
                      INTO LINK-MESSAGE
               END-STRING
               EXIT PARAGRAPH
           END-IF
      *    Waiting learners get any free seat before a newcomer.
           PERFORM PROMOTE-SCAN
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
      *    Promotion list full: the queue may not be exhausted.
           IF LINK-PROMOTED-COUNT >= 10
               PERFORM DO-WAITLIST-INSERT
               EXIT PARAGRAPH
           END-IF
      *    The scan reuses WS-ENROLL: read this learner's row again.
           PERFORM SELECT-ENROLLMENT
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           PERFORM GUARDED-INC-COUNT
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-ROW-COUNT = 0
               PERFORM DO-WAITLIST-INSERT
               EXIT PARAGRAPH
           END-IF
      *    Reactivate a dropped row, else insert new.
           IF WS-ENR-FOUND = 'Y' AND WS-ENR-STATUS = 'D'
               PERFORM REACTIVATE-ENROLLMENT
           ELSE
               PERFORM INSERT-ENROLLMENT
           END-IF
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           MOVE 'EN' TO LINK-OUTCOME
           MOVE 'ENROLLED' TO LINK-MESSAGE.
      *
      *================================================================
      * DROP (Action D)
      *================================================================
       DO-DROP.
           PERFORM LOCK-COURSE-ROW
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-COURSE-FOUND = 'N'
               PERFORM SET-NF
               EXIT PARAGRAPH
           END-IF
           PERFORM SELECT-LEARNER
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-LRN-FOUND = 'N'
               PERFORM SET-NF
               EXIT PARAGRAPH
           END-IF
           PERFORM SELECT-ENROLLMENT
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-ENR-FOUND = 'Y' AND WS-ENR-STATUS = 'A'
      *        Active enrollment: mark dropped, free the seat, then
      *        scan the FIFO waitlist for the next eligible learner.
               EXEC SQL
                   UPDATE CRSREG.ENROLLMENT
                      SET STATUS = 'D',
                          DROPPED_TS = CURRENT TIMESTAMP,
                          DROP_REASON = 'DROPPED BY LEARNER'
                    WHERE COURSE_ID = :WS-CRSE-ID
                      AND LEARNER_ID = :WS-LRN-ID
                      AND STATUS = 'A'
               END-EXEC
               PERFORM CHECK-SQLCODE
               IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
                   EXIT PARAGRAPH
               END-IF
               PERFORM GUARDED-DEC-COUNT
               IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
                   EXIT PARAGRAPH
               END-IF
               IF WS-ROW-COUNT = 0
                   MOVE 'Y' TO WS-ERR-FLAG
                   MOVE 'ER' TO LINK-OUTCOME
                   MOVE 'SEAT COUNT DRIFT - ENROLLED_COUNT WAS 0'
                       TO LINK-MESSAGE
                   MOVE 'R' TO LINK-TXN-RESULT
                   EXIT PARAGRAPH
               END-IF
               MOVE 'DR' TO LINK-OUTCOME
               MOVE 'DROPPED' TO LINK-MESSAGE
               PERFORM PROMOTE-SCAN
               EXIT PARAGRAPH
           END-IF
      *    Not actively enrolled: a live waitlist entry can be dropped
      *    (DW, no seat change, no promotion); anything else is ND and
      *    must never change the seat count.
           PERFORM SELECT-WAITLIST
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-WL-FOUND = 'Y'
               MOVE WS-WL-COUNT TO LINK-WAIT-POS
               EXEC SQL
                   UPDATE CRSREG.WAITLIST
                      SET STATUS = 'X'
                    WHERE WAIT_SEQ = :WS-WL-SEQ
                      AND STATUS = 'W'
               END-EXEC
               PERFORM CHECK-SQLCODE
               IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
                   EXIT PARAGRAPH
               END-IF
               MOVE 'DW' TO LINK-OUTCOME
               MOVE 'DROPPED FROM WAITLIST' TO LINK-MESSAGE
           ELSE
               MOVE 'ND' TO LINK-OUTCOME
               MOVE 'NOT DROPPED - NO ACTIVE ENROLLMENT' TO
                   LINK-MESSAGE
           END-IF.
      *
      *================================================================
      * FIFO waitlist promotion: fill free seats, earliest first
      *================================================================
       PROMOTE-SCAN.
           MOVE 0 TO LINK-PROMOTED-COUNT LINK-SKIPPED-COUNT
           EXEC SQL
               SELECT CAPACITY - ENROLLED_COUNT INTO :WS-FREE
                 FROM CRSREG.COURSE
                WHERE COURSE_ID = :WS-CRSE-ID
           END-EXEC
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           EXEC SQL
               DECLARE WAIT-CUR CURSOR FOR
                   SELECT LEARNER_ID, STATUS
                     FROM CRSREG.WAITLIST
                    WHERE COURSE_ID = :WS-CRSE-ID
                      AND STATUS = 'W'
                    ORDER BY WAIT_SEQ ASC
           END-EXEC
           EXEC SQL
               OPEN WAIT-CUR
           END-EXEC
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
      * shortcut: at most 10 promotions per call (link area size);
      * the next request on this course promotes the rest.
           PERFORM UNTIL WS-FREE NOT > 0
                      OR LINK-PROMOTED-COUNT >= 10
               EXEC SQL
                   FETCH WAIT-CUR INTO :WS-PRM-LEARNER, :WS-PRM-STATUS
               END-EXEC
               IF SQLCODE = 100
                   EXIT PERFORM
               END-IF
               PERFORM CHECK-SQLCODE
               IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
                   EXIT PERFORM
               END-IF
      *        Re-check eligibility AT PROMOTION TIME (learner active,
      *        course open, prerequisites, not already enrolled).
               PERFORM CHECK-PROMOTION-ELIGIBILITY
               IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
                   EXIT PERFORM
               END-IF
               IF WS-PRM-ELIGIBLE = 'Y'
                   PERFORM DO-PROMOTE
                   SUBTRACT 1 FROM WS-FREE
               ELSE
      *        Ineligible: keep FIFO position (STATUS stays 'W'),
      *        bump SKIP_COUNT, stamp reason, keep scanning.
                   EXEC SQL
                       UPDATE CRSREG.WAITLIST
                          SET SKIP_COUNT = SKIP_COUNT + 1,
                              LAST_SKIP_TS = CURRENT TIMESTAMP,
                              LAST_SKIP_REASON = :WS-PRM-REASON
                        WHERE COURSE_ID = :WS-CRSE-ID
                          AND LEARNER_ID = :WS-PRM-LEARNER
                          AND STATUS = 'W'
                   END-EXEC
                   PERFORM CHECK-SQLCODE
                   IF WS-ERR-FLAG = 'N' AND WS-RETRY-FLAG = 'N'
                       ADD 1 TO LINK-SKIPPED-COUNT
                   END-IF
               END-IF
               IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
                   EXIT PERFORM
               END-IF
           END-PERFORM
           EXEC SQL
               CLOSE WAIT-CUR
           END-EXEC.
      *
       CHECK-PROMOTION-ELIGIBILITY.
      *    Input: WS-PRM-LEARNER (set by PROMOTE-SCAN).
           MOVE 'Y' TO WS-PRM-ELIGIBLE
           MOVE SPACES TO WS-PRM-REASON
           EXEC SQL
               SELECT STATUS INTO :WS-PRM-STATUS
                 FROM CRSREG.LEARNER
                WHERE LEARNER_ID = :WS-PRM-LEARNER
           END-EXEC
           IF SQLCODE = 100
               MOVE 'N' TO WS-PRM-ELIGIBLE
               MOVE 'LEARNER NOT FOUND' TO WS-PRM-REASON
               EXIT PARAGRAPH
           END-IF
           PERFORM CHECK-SQLCODE
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               MOVE 'N' TO WS-PRM-ELIGIBLE
               MOVE 'SQL ERROR DURING ELIGIBILITY CHECK'
                   TO WS-PRM-REASON
               EXIT PARAGRAPH
           END-IF
           IF WS-PRM-STATUS NOT = 'A'
               MOVE 'N' TO WS-PRM-ELIGIBLE
               MOVE 'LEARNER INACTIVE' TO WS-PRM-REASON
               EXIT PARAGRAPH
           END-IF
           IF WS-CRSE-STATUS NOT = 'O'
               MOVE 'N' TO WS-PRM-ELIGIBLE
               MOVE 'COURSE CLOSED' TO WS-PRM-REASON
               EXIT PARAGRAPH
           END-IF
      *    Already actively enrolled? (defensive - V06 forbids this,
      *    but a concurrent direct enroll reactivation is re-checked)
           EXEC SQL
               SELECT STATUS INTO :WS-PRM-STATUS
                 FROM CRSREG.ENROLLMENT
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND LEARNER_ID = :WS-PRM-LEARNER
           END-EXEC
           IF SQLCODE = 0 AND WS-PRM-STATUS = 'A'
               MOVE 'N' TO WS-PRM-ELIGIBLE
               MOVE 'ALREADY ENROLLED' TO WS-PRM-REASON
               EXIT PARAGRAPH
           END-IF
           IF SQLCODE NOT = 0 AND SQLCODE NOT = 100
               PERFORM CHECK-SQLCODE
               MOVE 'N' TO WS-PRM-ELIGIBLE
               EXIT PARAGRAPH
           END-IF
           MOVE WS-PRM-LEARNER TO WS-PRQ-LRN
           PERFORM CHECK-COMPLETED
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               MOVE 'N' TO WS-PRM-ELIGIBLE
               EXIT PARAGRAPH
           END-IF
           IF WS-TMP-COUNT > 0
               MOVE 'N' TO WS-PRM-ELIGIBLE
               MOVE 'COURSE ALREADY COMPLETED' TO WS-PRM-REASON
               EXIT PARAGRAPH
           END-IF
           PERFORM CHECK-PREREQS
           IF WS-PRQ-OK = 'N'
               MOVE 'N' TO WS-PRM-ELIGIBLE
               STRING 'PREREQ NOT MET: ' DELIMITED BY SIZE
                      WS-PRQ-MISSING DELIMITED BY SIZE
                      INTO WS-PRM-REASON
               END-STRING
           END-IF.
      *
       DO-PROMOTE.
      *    Input: WS-PRM-LEARNER.
      *    Reactivate a dropped enrollment row if one exists, else
      *    insert; flip the waitlist row to P; guarded seat increment.
           EXEC SQL
               SELECT STATUS INTO :WS-ENR-STATUS
                 FROM CRSREG.ENROLLMENT
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND LEARNER_ID = :WS-PRM-LEARNER
           END-EXEC
           IF SQLCODE = 0 AND WS-ENR-STATUS = 'D'
               EXEC SQL
                   UPDATE CRSREG.ENROLLMENT
                      SET STATUS = 'A', SOURCE = 'W',
                          ENROLLED_TS = CURRENT TIMESTAMP,
                          DROPPED_TS = NULL,
                          PROMOTED_TS = CURRENT TIMESTAMP,
                          DROP_REASON = NULL
                    WHERE COURSE_ID = :WS-CRSE-ID
                      AND LEARNER_ID = :WS-PRM-LEARNER
               END-EXEC
           ELSE
               IF SQLCODE = 100
                   EXEC SQL
                       INSERT INTO CRSREG.ENROLLMENT
                         (COURSE_ID, LEARNER_ID, STATUS, SOURCE,
                          ENROLLED_TS, DROPPED_TS, PROMOTED_TS)
                       VALUES
                         (:WS-CRSE-ID, :WS-PRM-LEARNER, 'A', 'W',
                          CURRENT TIMESTAMP, NULL,
                          CURRENT TIMESTAMP)
                   END-EXEC
               END-IF
           END-IF
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           EXEC SQL
               UPDATE CRSREG.WAITLIST
                  SET STATUS = 'P',
                      PROMOTED_TS = CURRENT TIMESTAMP
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND LEARNER_ID = :WS-PRM-LEARNER
                  AND STATUS = 'W'
           END-EXEC
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           PERFORM GUARDED-INC-COUNT
           IF WS-RETRY-FLAG = 'Y' OR WS-ERR-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           IF WS-ROW-COUNT = 0
               MOVE 'Y' TO WS-ERR-FLAG
               MOVE 'ER' TO LINK-OUTCOME
               MOVE 'SEAT COUNT DRIFT ON PROMOTION' TO LINK-MESSAGE
               MOVE 'R' TO LINK-TXN-RESULT
               EXIT PARAGRAPH
           END-IF
           ADD 1 TO LINK-PROMOTED-COUNT
           IF LINK-PROMOTED-COUNT <= 10
               MOVE WS-PRM-LEARNER TO
                   PRO-LEARNER-ID(LINK-PROMOTED-COUNT)
               MOVE 'EN' TO PRO-RESULT(LINK-PROMOTED-COUNT)
           END-IF.
      *
      *================================================================
      * Shared helpers
      *================================================================
       LOCK-COURSE-ROW.
      *    A no-op UPDATE holds an X lock on the row until commit.
           MOVE 'N' TO WS-COURSE-FOUND
           EXEC SQL
               UPDATE CRSREG.COURSE
                  SET ENROLLED_COUNT = ENROLLED_COUNT
                WHERE COURSE_ID = :WS-CRSE-ID
           END-EXEC
           IF SQLCODE = 100
               EXIT PARAGRAPH
           END-IF
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           EXEC SQL
               SELECT COURSE_ID, TITLE, CAPACITY, ENROLLED_COUNT,
                      STATUS
                 INTO :WS-CRSE-ID, :WS-CRSE-TITLE,
                      :WS-CRSE-CAPACITY, :WS-CRSE-ENROLLED,
                      :WS-CRSE-STATUS
                 FROM CRSREG.COURSE
                WHERE COURSE_ID = :WS-CRSE-ID
           END-EXEC
           IF SQLCODE = 100
               MOVE 'N' TO WS-COURSE-FOUND
               EXIT PARAGRAPH
           END-IF
           PERFORM CHECK-SQLCODE
           MOVE 'Y' TO WS-COURSE-FOUND.
      *
       SELECT-LEARNER.
           MOVE 'N' TO WS-LRN-FOUND
           EXEC SQL
               SELECT LEARNER_ID, FULL_NAME, STATUS
                 INTO :WS-LRN-ID, :WS-LRN-NAME, :WS-LRN-STATUS
                 FROM CRSREG.LEARNER
                WHERE LEARNER_ID = :WS-LRN-ID
           END-EXEC
           IF SQLCODE = 100
               MOVE 'N' TO WS-LRN-FOUND
               EXIT PARAGRAPH
           END-IF
           PERFORM CHECK-SQLCODE
           MOVE 'Y' TO WS-LRN-FOUND.
      *
       SELECT-ENROLLMENT.
           MOVE 'N' TO WS-ENR-FOUND
           EXEC SQL
               SELECT STATUS, SOURCE
                 INTO :WS-ENR-STATUS, :WS-ENR-SOURCE
                 FROM CRSREG.ENROLLMENT
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND LEARNER_ID = :WS-LRN-ID
           END-EXEC
           IF SQLCODE = 100
               MOVE 'N' TO WS-ENR-FOUND
               EXIT PARAGRAPH
           END-IF
           PERFORM CHECK-SQLCODE
           MOVE 'Y' TO WS-ENR-FOUND.
      *
       SELECT-WAITLIST.
           MOVE 'N' TO WS-WL-FOUND
           MOVE 0 TO WS-WL-COUNT
           EXEC SQL
               SELECT WAIT_SEQ INTO :WS-WL-SEQ
                 FROM CRSREG.WAITLIST
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND LEARNER_ID = :WS-LRN-ID
                  AND STATUS = 'W'
           END-EXEC
           IF SQLCODE = 100
               MOVE 'N' TO WS-WL-FOUND
           ELSE
               PERFORM CHECK-SQLCODE
               MOVE 'Y' TO WS-WL-FOUND
           END-IF
      *    The learner's own 1-based position among live rows.
           IF WS-WL-FOUND = 'Y' AND WS-ERR-FLAG = 'N'
               AND WS-RETRY-FLAG = 'N'
               EXEC SQL
                   SELECT COUNT(*) INTO :WS-WL-COUNT
                     FROM CRSREG.WAITLIST
                    WHERE COURSE_ID = :WS-CRSE-ID
                      AND STATUS = 'W'
                      AND WAIT_SEQ <= :WS-WL-SEQ
               END-EXEC
               PERFORM CHECK-SQLCODE
           END-IF.
      *
       CHECK-COMPLETED.
      *    Has learner WS-PRQ-LRN passed course WS-CRSE-ID?
           MOVE 0 TO WS-TMP-COUNT
           EXEC SQL
               SELECT COUNT(*) INTO :WS-TMP-COUNT
                 FROM CRSREG.LEARNER_COMPLETED
                WHERE LEARNER_ID = :WS-PRQ-LRN
                  AND COURSE_ID = :WS-CRSE-ID
           END-EXEC
           PERFORM CHECK-SQLCODE.
      *
       CHECK-PREREQS.
      *    Input: WS-PRQ-LRN (course in WS-CRSE-ID). Caller sets
      *    WS-PRQ-LRN = WS-LRN-ID (enroll) or = WS-PRM-LEARNER
      *    (promotion re-check).
           MOVE 'Y' TO WS-PRQ-OK
           MOVE SPACES TO WS-PRQ-MISSING
           EXEC SQL
               DECLARE PRQ-CUR CURSOR FOR
                   SELECT PREREQ_COURSE_ID
                     FROM CRSREG.COURSE_PREREQ
                    WHERE COURSE_ID = :WS-CRSE-ID
           END-EXEC
           EXEC SQL
               OPEN PRQ-CUR
           END-EXEC
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
               MOVE 'N' TO WS-PRQ-OK
               EXIT PARAGRAPH
           END-IF
           PERFORM UNTIL WS-PRQ-OK = 'N'
               EXEC SQL
                   FETCH PRQ-CUR INTO :WS-PRQ-COURSE
               END-EXEC
               IF SQLCODE = 100
                   EXIT PERFORM
               END-IF
               PERFORM CHECK-SQLCODE
               IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
                   MOVE 'N' TO WS-PRQ-OK
                   EXIT PERFORM
               END-IF
               EXEC SQL
                   SELECT COUNT(*) INTO :WS-TMP-COUNT
                     FROM CRSREG.LEARNER_COMPLETED
                    WHERE LEARNER_ID = :WS-PRQ-LRN
                      AND COURSE_ID = :WS-PRQ-COURSE
               END-EXEC
               PERFORM CHECK-SQLCODE
               IF WS-TMP-COUNT = 0
                   MOVE 'N' TO WS-PRQ-OK
                   MOVE WS-PRQ-COURSE TO WS-PRQ-MISSING
               END-IF
           END-PERFORM
           EXEC SQL
               CLOSE PRQ-CUR
           END-EXEC.
      *
       GUARDED-INC-COUNT.
           EXEC SQL
               UPDATE CRSREG.COURSE
                  SET ENROLLED_COUNT = ENROLLED_COUNT + 1,
                      UPDATED_TS = CURRENT TIMESTAMP
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND ENROLLED_COUNT < CAPACITY
           END-EXEC
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'N' AND WS-RETRY-FLAG = 'N'
               EXEC SQL
                   GET DIAGNOSTICS :WS-ROW-COUNT = ROW_COUNT
               END-EXEC
           END-IF.
      *
       GUARDED-DEC-COUNT.
           EXEC SQL
               UPDATE CRSREG.COURSE
                  SET ENROLLED_COUNT = ENROLLED_COUNT - 1,
                      UPDATED_TS = CURRENT TIMESTAMP
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND ENROLLED_COUNT > 0
           END-EXEC
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'N' AND WS-RETRY-FLAG = 'N'
               EXEC SQL
                   GET DIAGNOSTICS :WS-ROW-COUNT = ROW_COUNT
               END-EXEC
           END-IF.
      *
       INSERT-ENROLLMENT.
           EXEC SQL
               INSERT INTO CRSREG.ENROLLMENT
                 (COURSE_ID, LEARNER_ID, STATUS, SOURCE, ENROLLED_TS)
               VALUES
                 (:WS-CRSE-ID, :WS-LRN-ID, 'A', 'D',
                  CURRENT TIMESTAMP)
           END-EXEC
           PERFORM CHECK-SQLCODE.
      *
       REACTIVATE-ENROLLMENT.
           EXEC SQL
               UPDATE CRSREG.ENROLLMENT
                  SET STATUS = 'A', SOURCE = 'D',
                      ENROLLED_TS = CURRENT TIMESTAMP,
                      DROPPED_TS = NULL, DROP_REASON = NULL
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND LEARNER_ID = :WS-LRN-ID
                  AND STATUS = 'D'
           END-EXEC
           PERFORM CHECK-SQLCODE.
      *
       DO-WAITLIST-INSERT.
           EXEC SQL
               INSERT INTO CRSREG.WAITLIST
                 (COURSE_ID, LEARNER_ID, STATUS)
               VALUES (:WS-CRSE-ID, :WS-LRN-ID, 'W')
           END-EXEC
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           EXEC SQL
               SELECT COUNT(*) INTO :WS-WL-COUNT
                 FROM CRSREG.WAITLIST
                WHERE COURSE_ID = :WS-CRSE-ID
                  AND STATUS = 'W'
           END-EXEC
           PERFORM CHECK-SQLCODE
           IF WS-ERR-FLAG = 'Y' OR WS-RETRY-FLAG = 'Y'
               EXIT PARAGRAPH
           END-IF
           MOVE WS-WL-COUNT TO LINK-WAIT-POS
           MOVE 'WL' TO LINK-OUTCOME
           MOVE 'WAITLISTED' TO LINK-MESSAGE.
      *
       SET-NF.
           MOVE 'NF' TO LINK-OUTCOME
           MOVE 'LEARNER OR COURSE NOT FOUND' TO LINK-MESSAGE.
      *
      * SQLCODE -911 (deadlock victim) / -913 (lock timeout) -> retry.
      * Any other non-zero SQLCODE is a hard error (ER, rollback).
       CHECK-SQLCODE.
           MOVE SQLCODE TO LINK-SQLCODE
           EVALUATE SQLCODE
               WHEN 0
                   CONTINUE
               WHEN 100
                   CONTINUE
               WHEN -911
                   MOVE 'Y' TO WS-RETRY-FLAG
               WHEN -913
                   MOVE 'Y' TO WS-RETRY-FLAG
               WHEN OTHER
                   MOVE 'Y' TO WS-ERR-FLAG
                   MOVE 'ER' TO LINK-OUTCOME
                   MOVE SQLCODE TO WS-SQLCODE-TEXT
                   STRING 'SQL ERROR ' DELIMITED BY SIZE
                          WS-SQLCODE-TEXT DELIMITED BY SIZE
                          INTO LINK-MESSAGE
                   END-STRING
                   MOVE 'R' TO LINK-TXN-RESULT
           END-EVALUATE.
      *
       BACKOFF.
      *    Short deterministic pause between retries (no CEE call, so
      *    the program stays self-contained).  ~small busy loop.
           PERFORM 1000 TIMES
               CONTINUE
           END-PERFORM.
      *
       APPLY-COMMIT-MODE.
      *    A rolled-back unit reports no positions or promotions.
           IF LINK-TXN-RESULT = 'R'
               PERFORM CLEAR-RESULTS
           END-IF
      *    CICS mode: CRSCICS acts on LINK-TXN-RESULT.
           IF LINK-COMMIT-MODE NOT = 'C'
               IF LINK-TXN-RESULT = 'R'
                   EXEC SQL
                       ROLLBACK
                   END-EXEC
               ELSE
                   EXEC SQL
                       COMMIT
                   END-EXEC
                   IF SQLCODE NOT = 0
                       PERFORM COMMIT-FAILED
                   END-IF
               END-IF
           END-IF.
      *
       COMMIT-FAILED.
           MOVE SQLCODE TO LINK-SQLCODE
           MOVE 'ER' TO LINK-OUTCOME
           MOVE 'COMMIT FAILED - NOTHING SAVED' TO LINK-MESSAGE
           MOVE 'R' TO LINK-TXN-RESULT
           PERFORM CLEAR-RESULTS
           EXEC SQL
               ROLLBACK
           END-EXEC.
