/***************************************************************************/
/* 03_verify.sql - Integrity verification for CRSREG                       */
/*                                                                         */
/* Every query below MUST return ZERO ROWS on a valid database.  Run      */
/* after seed, after each test suite, and after maintenance scripts.      */
/* Each query is labelled V01..Vn; a returned row is a violation and      */
/* the label identifies which invariant was broken.                        */
/*                                                                         */
/* Db2 for z/OS: run with a SELECT privilege on CRSREG.*                   */
/***************************************************************************/

-- V01: ENROLLED_COUNT does not match the number of ACTIVE enrollments.
SELECT C.COURSE_ID, C.CAPACITY, C.ENROLLED_COUNT,
       (SELECT COUNT(*)
          FROM CRSREG.ENROLLMENT E
         WHERE E.COURSE_ID = C.COURSE_ID
           AND E.STATUS = 'A') AS ACTUAL_ACTIVE
  FROM CRSREG.COURSE C
 WHERE C.ENROLLED_COUNT <>
       (SELECT COUNT(*)
          FROM CRSREG.ENROLLMENT E
         WHERE E.COURSE_ID = C.COURSE_ID
           AND E.STATUS = 'A');

-- V02: Over-enrollment (defensive; CK_COURSE_ENROLLED also guards this).
SELECT COURSE_ID, CAPACITY, ENROLLED_COUNT
  FROM CRSREG.COURSE
 WHERE ENROLLED_COUNT > CAPACITY
    OR ENROLLED_COUNT < 0;

-- V03: Active enrollment for a learner who is not ACTIVE.
SELECT E.COURSE_ID, E.LEARNER_ID, L.STATUS AS LEARNER_STATUS
  FROM CRSREG.ENROLLMENT E
  JOIN CRSREG.LEARNER L
    ON L.LEARNER_ID = E.LEARNER_ID
 WHERE E.STATUS = 'A'
   AND L.STATUS <> 'A';

-- V04: Active enrollment without the completed prerequisite(s).
--      (Anti-join against COURSE_PREREQ / LEARNER_COMPLETED.)
SELECT E.COURSE_ID, E.LEARNER_ID, P.PREREQ_COURSE_ID
  FROM CRSREG.ENROLLMENT E
  JOIN CRSREG.COURSE_PREREQ P
    ON P.COURSE_ID = E.COURSE_ID
 WHERE E.STATUS = 'A'
   AND NOT EXISTS
       (SELECT 1
          FROM CRSREG.LEARNER_COMPLETED LC
         WHERE LC.LEARNER_ID = E.LEARNER_ID
           AND LC.COURSE_ID = P.PREREQ_COURSE_ID);

-- V05: More than one LIVE waitlist row for the same course+learner.
SELECT COURSE_ID, LEARNER_ID, COUNT(*) AS LIVE_ROWS
  FROM CRSREG.WAITLIST
 WHERE STATUS = 'W'
 GROUP BY COURSE_ID, LEARNER_ID
HAVING COUNT(*) > 1;

-- V06: Learner both actively enrolled AND live-waitlisted (same course).
SELECT W.COURSE_ID, W.LEARNER_ID, W.WAIT_SEQ
  FROM CRSREG.WAITLIST W
  JOIN CRSREG.ENROLLMENT E
    ON E.COURSE_ID = W.COURSE_ID
   AND E.LEARNER_ID = W.LEARNER_ID
   AND E.STATUS = 'A'
 WHERE W.STATUS = 'W';

-- V07: Live waitlist row while a seat is free AND the learner is
--      eligible (active learner, open course, prereqs met).  Such a row
--      means promotion was missed.  Ineligible rows are NOT violations
--      (they are correctly skipped and keep their position).
SELECT W.COURSE_ID, W.LEARNER_ID, W.WAIT_SEQ
  FROM CRSREG.WAITLIST W
  JOIN CRSREG.COURSE C
    ON C.COURSE_ID = W.COURSE_ID
  JOIN CRSREG.LEARNER L
    ON L.LEARNER_ID = W.LEARNER_ID
 WHERE W.STATUS = 'W'
   AND C.STATUS = 'O'
   AND L.STATUS = 'A'
   AND C.ENROLLED_COUNT < C.CAPACITY
   AND NOT EXISTS
       (SELECT 1
          FROM CRSREG.LEARNER_COMPLETED D
         WHERE D.LEARNER_ID = W.LEARNER_ID
           AND D.COURSE_ID = W.COURSE_ID)
   AND NOT EXISTS
       (SELECT 1
          FROM CRSREG.COURSE_PREREQ P
         WHERE P.COURSE_ID = W.COURSE_ID
           AND NOT EXISTS
               (SELECT 1
                  FROM CRSREG.LEARNER_COMPLETED LC
                 WHERE LC.LEARNER_ID = W.LEARNER_ID
                   AND LC.COURSE_ID = P.PREREQ_COURSE_ID));

-- V08: Orphan rows (defensive; foreign keys should prevent these).
SELECT 'ENROLLMENT_COURSE' AS KIND, E.COURSE_ID, E.LEARNER_ID
  FROM CRSREG.ENROLLMENT E
 WHERE NOT EXISTS
       (SELECT 1 FROM CRSREG.COURSE C
         WHERE C.COURSE_ID = E.COURSE_ID);

SELECT 'ENROLLMENT_LEARNER' AS KIND, E.COURSE_ID, E.LEARNER_ID
  FROM CRSREG.ENROLLMENT E
 WHERE NOT EXISTS
       (SELECT 1 FROM CRSREG.LEARNER L
         WHERE L.LEARNER_ID = E.LEARNER_ID);

SELECT 'WAITLIST_COURSE' AS KIND, W.WAIT_SEQ, W.LEARNER_ID
  FROM CRSREG.WAITLIST W
 WHERE NOT EXISTS
       (SELECT 1 FROM CRSREG.COURSE C
         WHERE C.COURSE_ID = W.COURSE_ID);

SELECT 'WAITLIST_LEARNER' AS KIND, W.WAIT_SEQ, W.COURSE_ID
  FROM CRSREG.WAITLIST W
 WHERE NOT EXISTS
       (SELECT 1 FROM CRSREG.LEARNER L
         WHERE L.LEARNER_ID = W.LEARNER_ID);

SELECT 'PREREQ_COURSE' AS KIND, P.COURSE_ID, P.PREREQ_COURSE_ID
  FROM CRSREG.COURSE_PREREQ P
 WHERE NOT EXISTS
       (SELECT 1 FROM CRSREG.COURSE C
         WHERE C.COURSE_ID = P.COURSE_ID)
    OR NOT EXISTS
       (SELECT 1 FROM CRSREG.COURSE C
         WHERE C.COURSE_ID = P.PREREQ_COURSE_ID);

SELECT 'COMPLETED_LEARNER' AS KIND, LC.LEARNER_ID, LC.COURSE_ID
  FROM CRSREG.LEARNER_COMPLETED LC
 WHERE NOT EXISTS
       (SELECT 1 FROM CRSREG.LEARNER L
         WHERE L.LEARNER_ID = LC.LEARNER_ID)
    OR NOT EXISTS
       (SELECT 1 FROM CRSREG.COURSE C
         WHERE C.COURSE_ID = LC.COURSE_ID);

-- V09: Promoted waitlist row without a matching active enrollment, or
--      an enrollment with SOURCE='W' without a promoted waitlist row.
SELECT W.WAIT_SEQ, W.COURSE_ID, W.LEARNER_ID
  FROM CRSREG.WAITLIST W
 WHERE W.STATUS = 'P'
   AND NOT EXISTS
       (SELECT 1
          FROM CRSREG.ENROLLMENT E
         WHERE E.COURSE_ID = W.COURSE_ID
           AND E.LEARNER_ID = W.LEARNER_ID
           AND E.SOURCE = 'W'
           AND E.PROMOTED_TS IS NOT NULL);

SELECT E.COURSE_ID, E.LEARNER_ID
  FROM CRSREG.ENROLLMENT E
 WHERE E.SOURCE = 'W'
   AND E.PROMOTED_TS IS NULL;

-- V10: Duplicate WAIT_SEQ (defensive; PK should prevent this).
SELECT WAIT_SEQ, COUNT(*) AS N
  FROM CRSREG.WAITLIST
 GROUP BY WAIT_SEQ
HAVING COUNT(*) > 1;

-- V11: Prerequisite cycle of length 2 (A requires B, B requires A).
--      Longer cycles need the recursive check in
--      prerequisite/03_maintenance.sql.
SELECT P1.COURSE_ID, P1.PREREQ_COURSE_ID
  FROM CRSREG.COURSE_PREREQ P1
  JOIN CRSREG.COURSE_PREREQ P2
    ON P2.COURSE_ID = P1.PREREQ_COURSE_ID
   AND P2.PREREQ_COURSE_ID = P1.COURSE_ID;

-- V12: SKIP audit fields inconsistent (skip count > 0 without a
--      timestamp/reason, or a timestamp without a count).
SELECT WAIT_SEQ, COURSE_ID, LEARNER_ID, SKIP_COUNT, LAST_SKIP_TS
  FROM CRSREG.WAITLIST
 WHERE (SKIP_COUNT > 0 AND LAST_SKIP_TS IS NULL)
    OR (SKIP_COUNT = 0 AND LAST_SKIP_TS IS NOT NULL)
    OR (SKIP_COUNT > 0 AND LAST_SKIP_REASON IS NULL);

-- V13: Dropped enrollment without a drop timestamp (CK also guards).
SELECT COURSE_ID, LEARNER_ID, STATUS, DROPPED_TS
  FROM CRSREG.ENROLLMENT
 WHERE STATUS = 'D' AND DROPPED_TS IS NULL;

-- End of 03_verify.sql - all queries above must return zero rows.
