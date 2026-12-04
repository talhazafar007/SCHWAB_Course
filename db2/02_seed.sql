/***************************************************************************/
/* 02_seed.sql - Deterministic seed data for CRSREG                        */
/*                                                                         */
/* Re-running the test suites (TEST1 / TEST2 / CONC) requires a fresh      */
/* seed: drop and recreate the schema (01_create.sql) and re-run this      */
/* file before each suite.  WAIT_SEQ identity values are assigned in      */
/* INSERT order, so the WAITLIST rows below are inserted strictly in      */
/* FIFO order - do not reorder them.                                       */
/*                                                                         */
/* Seed design (see DESIGN.md "Test matrix"):                              */
/*   C0000001 INTRO TO COBOL        cap 2, open,   no prereq               */
/*   C0000002 ADVANCED COBOL        cap 2, open,   prereq C0000001         */
/*   C0000003 DB2 FOR Z/OS          cap 1, open,   prereq C0000002         */
/*   C0000004 CICS FUNDAMENTALS     cap 1, open,   prereq C0000001         */
/*   C0000005 JAVA FOR Z/OS         cap 2, open,   no prereq               */
/*   C0000006 LEGACY SYSTEMS        cap 5, CLOSED, no prereq               */
/*   C0000007 CONCURRENCY LAB       cap 1, open,   no prereq, 1 enrolled, */
/*                                  9 waitlisted (CONC test)               */
/*   C0000008 SYSTEMS PROGRAMMING   cap 1, open,   prereq C0000001,       */
/*                                  1 enrolled + 4 waitlisted, two of     */
/*                                  them ineligible (TEST2 skip policy)   */
/*                                                                         */
/* Completed-course seed (prerequisite evidence):                          */
/*   L000000001 Alice  C0000001     L000000002 Bob    C0000001             */
/*   L000000004 David  C0000001     (Carol L000000003, Eve L000000005,     */
/*   Grace L000000007 etc. have NO completed rows -> NP for C0000002/4/8) */
/*   Frank L000000006 is INACTIVE (STATUS I) -> CL on any enroll, and a   */
/*   pre-existing waitlist entry for C0000008 to exercise skip policy.   */
/***************************************************************************/

-- ---------------------------------------------------------------------
-- Learners (15).  L000000006 Frank Foster is inactive.
-- ---------------------------------------------------------------------
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000001', 'ALICE ANDERSON', 'alice.anderson@example.com', 'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000002', 'BOB BROWN',      'bob.brown@example.com',      'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000003', 'CAROL CLARK',    'carol.clark@example.com',    'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000004', 'DAVID DIAZ',     'david.diaz@example.com',    'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000005', 'EVE EVANS',      'eve.evans@example.com',      'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000006', 'FRANK FOSTER',   'frank.foster@example.com',   'I');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000007', 'GRACE GREEN',    'grace.green@example.com',    'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000008', 'HENRY HILL',     'henry.hill@example.com',     'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000009', 'IVY IRVING',     'ivy.irving@example.com',     'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000010', 'JACK JONES',     'jack.jones@example.com',     'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000011', 'KAREN KING',     'karen.king@example.com',     'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000012', 'LIAM LEE',       'liam.lee@example.com',       'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000013', 'MIA MOORE',      'mia.moore@example.com',      'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000014', 'NINA NASH',      'nina.nash@example.com',      'A');
INSERT INTO CRSREG.LEARNER
  (LEARNER_ID, FULL_NAME, EMAIL, STATUS)
  VALUES ('L000000015', 'OMAR ORTIZ',     'omar.ortiz@example.com',     'A');

-- ---------------------------------------------------------------------
-- Courses
-- ---------------------------------------------------------------------
INSERT INTO CRSREG.COURSE
  (COURSE_ID, TITLE, DESCRIPTION, CAPACITY, ENROLLED_COUNT, STATUS, INSTRUCTOR)
  VALUES ('C0000001', 'INTRO TO COBOL',   'Enterprise COBOL fundamentals for z/OS applications.', 2, 0, 'O',   'A. ANDERSON');
INSERT INTO CRSREG.COURSE
  (COURSE_ID, TITLE, DESCRIPTION, CAPACITY, ENROLLED_COUNT, STATUS, INSTRUCTOR)
  VALUES ('C0000002', 'ADVANCED COBOL',   'Callable services, COMMAREA design and Db2 access.', 2, 0, 'O',   'B. BROWN');
INSERT INTO CRSREG.COURSE
  (COURSE_ID, TITLE, DESCRIPTION, CAPACITY, ENROLLED_COUNT, STATUS, INSTRUCTOR)
  VALUES ('C0000003', 'DB2 FOR Z/OS',   'Db2 SQL, constraints, indexes and transaction design.', 1, 0, 'O',   'C. CLARK');
INSERT INTO CRSREG.COURSE
  (COURSE_ID, TITLE, DESCRIPTION, CAPACITY, ENROLLED_COUNT, STATUS, INSTRUCTOR)
  VALUES ('C0000004', 'CICS FUNDAMENTALS',   'CICS transactions, COMMAREA wrappers and SYNCPOINT.', 1, 0, 'O',   'D. DIAZ');
INSERT INTO CRSREG.COURSE
  (COURSE_ID, TITLE, DESCRIPTION, CAPACITY, ENROLLED_COUNT, STATUS, INSTRUCTOR)
  VALUES ('C0000005', 'JAVA FOR Z/OS',   'Java 17 HTTP clients for z/OS Connect REST APIs.', 2, 0, 'O',   'E. EVANS');
INSERT INTO CRSREG.COURSE
  (COURSE_ID, TITLE, DESCRIPTION, CAPACITY, ENROLLED_COUNT, STATUS, INSTRUCTOR)
  VALUES ('C0000006', 'LEGACY SYSTEMS',   'Legacy mainframe systems survey. Closed for enrollment.', 5, 0, 'C',   'F. FOSTER');
INSERT INTO CRSREG.COURSE
  (COURSE_ID, TITLE, DESCRIPTION, CAPACITY, ENROLLED_COUNT, STATUS, INSTRUCTOR)
  VALUES ('C0000007', 'CONCURRENCY LAB',   'Seat-count concurrency and FIFO promotion lab.', 1, 1, 'O',   'G. GREEN');
INSERT INTO CRSREG.COURSE
  (COURSE_ID, TITLE, DESCRIPTION, CAPACITY, ENROLLED_COUNT, STATUS, INSTRUCTOR)
  VALUES ('C0000008', 'SYSTEMS PROGRAMMING',   'Systems programming. Requires INTRO TO COBOL.', 1, 1, 'O',   'H. HILL');

-- ---------------------------------------------------------------------
-- Prerequisites
-- ---------------------------------------------------------------------
INSERT INTO CRSREG.COURSE_PREREQ
  (COURSE_ID, PREREQ_COURSE_ID)
  VALUES ('C0000002', 'C0000001');
INSERT INTO CRSREG.COURSE_PREREQ
  (COURSE_ID, PREREQ_COURSE_ID)
  VALUES ('C0000003', 'C0000002');
INSERT INTO CRSREG.COURSE_PREREQ
  (COURSE_ID, PREREQ_COURSE_ID)
  VALUES ('C0000004', 'C0000001');
INSERT INTO CRSREG.COURSE_PREREQ
  (COURSE_ID, PREREQ_COURSE_ID)
  VALUES ('C0000008', 'C0000001');

-- ---------------------------------------------------------------------
-- Completed courses (prerequisite evidence)
-- ---------------------------------------------------------------------
INSERT INTO CRSREG.LEARNER_COMPLETED
  (LEARNER_ID, COURSE_ID, COMPLETED_DATE, GRADE)
  VALUES ('L000000001', 'C0000001', DATE '2025-06-15', 'A');
INSERT INTO CRSREG.LEARNER_COMPLETED
  (LEARNER_ID, COURSE_ID, COMPLETED_DATE, GRADE)
  VALUES ('L000000002', 'C0000001', DATE '2025-07-01', 'B');
INSERT INTO CRSREG.LEARNER_COMPLETED
  (LEARNER_ID, COURSE_ID, COMPLETED_DATE, GRADE)
  VALUES ('L000000004', 'C0000001', DATE '2025-07-20', 'A');

-- ---------------------------------------------------------------------
-- Enrollments
--   C0000007: Alice active (fills capacity 1) - CONC fixture.
--   C0000008: Alice active (fills capacity 1) - TEST2 fixture.
--   C0000005: Grace DROPPED row retained (STATUS D) - demonstrates
--             retained-row / reactivation behaviour; not counted in
--             ENROLLED_COUNT (C0000005 count stays 0).
-- ---------------------------------------------------------------------
INSERT INTO CRSREG.ENROLLMENT
  (COURSE_ID, LEARNER_ID, STATUS, SOURCE, ENROLLED_TS, DROPPED_TS, PROMOTED_TS, DROP_REASON)
  VALUES ('C0000007', 'L000000001', 'A', 'D', CURRENT TIMESTAMP, NULL, NULL, NULL);
INSERT INTO CRSREG.ENROLLMENT
  (COURSE_ID, LEARNER_ID, STATUS, SOURCE, ENROLLED_TS, DROPPED_TS, PROMOTED_TS, DROP_REASON)
  VALUES ('C0000008', 'L000000001', 'A', 'D', CURRENT TIMESTAMP, NULL, NULL, NULL);
INSERT INTO CRSREG.ENROLLMENT
  (COURSE_ID, LEARNER_ID, STATUS, SOURCE, ENROLLED_TS, DROPPED_TS, PROMOTED_TS, DROP_REASON)
  VALUES ('C0000005', 'L000000007', 'D', 'D', CURRENT TIMESTAMP,   CURRENT TIMESTAMP, NULL, 'SEED: HISTORIC DROP');

-- ---------------------------------------------------------------------
-- Waitlist - inserted STRICTLY in FIFO order per course.
--
-- C0000007 (CONC): 9 eligible learners, all active, no prereq.
--   1 Bob, 2 Carol, 3 David, 4 Eve, 5 Grace, 6 Henry, 7 Ivy, 8 Jack,
--   9 Karen.  Dropping Alice must promote Bob only.
--
-- C0000008 (TEST2 skip policy): eligibility lapses AFTER enqueue
-- (modelled here as pre-existing queue rows, as if a prereq was added
-- or a learner deactivated after they waitlisted - see DESIGN.md):
--   1 Frank (INACTIVE)            -> skipped: LEARNER INACTIVE
--   2 Carol (no C0000001 done)    -> skipped: PREREQ NOT MET
--   3 David (C0000001 done)       -> PROMOTED on first drop
--   4 Bob   (C0000001 done)       -> PROMOTED on second drop
--   After Bob drops, Frank+Carol are skipped a 3rd time and the seat
--   stays free (queue exhausted of eligible learners).
-- ---------------------------------------------------------------------
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000002', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000003', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000004', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000005', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000007', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000008', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000009', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000010', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000007', 'L000000011', 'W');

INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000008', 'L000000006', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000008', 'L000000003', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000008', 'L000000004', 'W');
INSERT INTO CRSREG.WAITLIST
  (COURSE_ID, LEARNER_ID, STATUS)
  VALUES ('C0000008', 'L000000002', 'W');

-- End of 02_seed.sql
