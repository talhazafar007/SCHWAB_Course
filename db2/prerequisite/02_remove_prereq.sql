/***************************************************************************/
/* 02_remove_prereq.sql - Remove a prerequisite from a course              */
/*                                                                         */
/* Edit the two literals before running.  Removal never deletes learner    */
/* history; it only stops the prerequisite gate for future enrollments    */
/* and promotion scans.  Live waitlisters who were being skipped for     */
/* this prerequisite become eligible at the next promotion scan.         */

DELETE FROM CRSREG.COURSE_PREREQ
 WHERE COURSE_ID = 'C0000005'
   AND PREREQ_COURSE_ID = 'C0000001';

-- Confirm removal (must return zero rows).
SELECT COURSE_ID, PREREQ_COURSE_ID
  FROM CRSREG.COURSE_PREREQ
 WHERE COURSE_ID = 'C0000005'
   AND PREREQ_COURSE_ID = 'C0000001';

COMMIT;

-- End of 02_remove_prereq.sql
