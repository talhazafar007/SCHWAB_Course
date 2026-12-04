/***************************************************************************/
/* 03_maintenance.sql - CRSREG operational maintenance scripts             */
/*                                                                         */
/* Sections are independent; run only the section needed.  Each section   */
/* ends with COMMIT.  Re-run 03_verify.sql after any maintenance.         */
/***************************************************************************/

-- ---------------------------------------------------------------------
-- M1. Recompute ENROLLED_COUNT from ACTIVE enrollments (repair drift
--     after manual fixes; normally CRSENAL keeps this exact).
-- ---------------------------------------------------------------------
UPDATE CRSREG.COURSE C
   SET ENROLLED_COUNT =
       (SELECT COUNT(*)
          FROM CRSREG.ENROLLMENT E
         WHERE E.COURSE_ID = C.COURSE_ID
           AND E.STATUS = 'A'),
       UPDATED_TS = CURRENT TIMESTAMP;
COMMIT;

-- ---------------------------------------------------------------------
-- M2. Deactivate a learner (STATUS I).  Live waitlist entries are kept;
--     the learner will be skipped (LEARNER INACTIVE) at promotion.
-- ---------------------------------------------------------------------
UPDATE CRSREG.LEARNER
   SET STATUS = 'I', UPDATED_TS = CURRENT TIMESTAMP
 WHERE LEARNER_ID = 'L000000006';
COMMIT;

-- ---------------------------------------------------------------------
-- M3. Reactivate a learner (STATUS A).
-- ---------------------------------------------------------------------
UPDATE CRSREG.LEARNER
   SET STATUS = 'A', UPDATED_TS = CURRENT TIMESTAMP
 WHERE LEARNER_ID = 'L000000006';
COMMIT;

-- ---------------------------------------------------------------------
-- M4. Close a course (STATUS C).  Active enrollments are untouched;
--     new enrollments return CL and promotion scans skip everyone
--     with reason COURSE CLOSED (see DESIGN.md).
-- ---------------------------------------------------------------------
UPDATE CRSREG.COURSE
   SET STATUS = 'C', UPDATED_TS = CURRENT TIMESTAMP
 WHERE COURSE_ID = 'C0000006';
COMMIT;

-- ---------------------------------------------------------------------
-- M5. Reopen a course (STATUS O).
-- ---------------------------------------------------------------------
UPDATE CRSREG.COURSE
   SET STATUS = 'O', UPDATED_TS = CURRENT TIMESTAMP
 WHERE COURSE_ID = 'C0000006';
COMMIT;

-- ---------------------------------------------------------------------
-- M6. Full prerequisite-cycle check (recursive CTE, any length).
--     Must return zero rows.  A row means a cycle exists and the
--     listed course can never be satisfied.
-- ---------------------------------------------------------------------
WITH CYCLE_PATH(COURSE_ID, PREREQ_COURSE_ID, DEPTH) AS (
    SELECT COURSE_ID, PREREQ_COURSE_ID, 1
      FROM CRSREG.COURSE_PREREQ
    UNION ALL
    SELECT CP.COURSE_ID, P.PREREQ_COURSE_ID, CP.DEPTH + 1
      FROM CYCLE_PATH CP, CRSREG.COURSE_PREREQ P
     WHERE P.COURSE_ID = CP.PREREQ_COURSE_ID
       AND CP.DEPTH < 20
)
SELECT COURSE_ID, PREREQ_COURSE_ID, DEPTH
  FROM CYCLE_PATH
 WHERE COURSE_ID = PREREQ_COURSE_ID;

-- ---------------------------------------------------------------------
-- M7. Waitlist queue report (FIFO order, live rows only).
-- ---------------------------------------------------------------------
SELECT COURSE_ID, WAIT_SEQ, LEARNER_ID, STATUS, SKIP_COUNT,
       LAST_SKIP_TS, LAST_SKIP_REASON, ENQUEUED_TS
  FROM CRSREG.WAITLIST
 WHERE STATUS = 'W'
 ORDER BY COURSE_ID, WAIT_SEQ;

-- ---------------------------------------------------------------------
-- M8. Seat report (capacity vs. enrolled vs. available vs. waiting).
-- ---------------------------------------------------------------------
SELECT C.COURSE_ID, C.TITLE, C.CAPACITY, C.ENROLLED_COUNT,
       (C.CAPACITY - C.ENROLLED_COUNT) AS AVAILABLE_SEATS,
       (SELECT COUNT(*)
          FROM CRSREG.WAITLIST W
         WHERE W.COURSE_ID = C.COURSE_ID
           AND W.STATUS = 'W') AS WAITING
  FROM CRSREG.COURSE C
 ORDER BY C.COURSE_ID;

-- End of 03_maintenance.sql
