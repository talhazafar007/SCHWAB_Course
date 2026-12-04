/***************************************************************************/
/* 01_add_prereq.sql - Add a prerequisite to a course                      */
/*                                                                         */
/* Edit the two literals below (COURSE_ID, PREREQ_COURSE_ID) before       */
/* running, or run interactively with host variables.  The script:        */
/*   1. reports and blocks self-prerequisites and 2-cycles (V11);          */
/*   2. inserts the prerequisite row (PK rejects duplicates);            */
/*   3. reports live waitlisters who are now ineligible - they are NOT    */
/*      removed; CRSENAL will skip them (preserving FIFO position) at     */
/*      the next promotion scan, per the skip policy in DESIGN.md.        */
/* Run in a single Db2 unit of work.                                       */

-- >>> EDIT THESE TWO VALUES <<<
-- Course that gains a prerequisite:   e.g. 'C0000005'
-- New prerequisite course:            e.g. 'C0000001'

-- Pre-check: self-reference or immediate 2-cycle would result.
SELECT 'SELF_PREREQ' AS PROBLEM
  FROM CRSREG.COURSE
 WHERE COURSE_ID = 'C0000005'
   AND 'C0000005' = 'C0000001'
UNION ALL
SELECT 'TWO_CYCLE' AS PROBLEM
  FROM CRSREG.COURSE_PREREQ
 WHERE COURSE_ID = 'C0000001'
   AND PREREQ_COURSE_ID = 'C0000005';

-- Insert only if it creates no 2-cycle (SQLCODE +100 = blocked;
-- -803 = pair already exists). Run M6 to find longer cycles.
INSERT INTO CRSREG.COURSE_PREREQ (COURSE_ID, PREREQ_COURSE_ID)
SELECT 'C0000005', 'C0000001'
  FROM SYSIBM.SYSDUMMY1
 WHERE NOT EXISTS
       (SELECT 1
          FROM CRSREG.COURSE_PREREQ
         WHERE COURSE_ID = 'C0000001'
           AND PREREQ_COURSE_ID = 'C0000005');

-- Impact report: live waitlisters now missing the new prerequisite.
SELECT W.WAIT_SEQ, W.LEARNER_ID, W.COURSE_ID
  FROM CRSREG.WAITLIST W
 WHERE W.COURSE_ID = 'C0000005'
   AND W.STATUS = 'W'
   AND NOT EXISTS
       (SELECT 1
          FROM CRSREG.LEARNER_COMPLETED LC
         WHERE LC.LEARNER_ID = W.LEARNER_ID
           AND LC.COURSE_ID = 'C0000001')
 ORDER BY W.WAIT_SEQ;

COMMIT;

-- End of 01_add_prereq.sql
