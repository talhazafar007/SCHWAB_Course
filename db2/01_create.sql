/***************************************************************************/
/* 01_create.sql - CRSREG schema creation (Db2 for z/OS)                   */
/* Course Registration System - IBM z/OS                                   */
/*                                                                         */
/* Run in a DB2 batch job or interactive session with the target           */
/* subsystem.  The schema owner should be the application ID.              */
/*                                                                         */
/* Conventions used consistently across the whole project:                 */
/*   LEARNER_ID  CHAR(10)  e.g. L000000001                                 */
/*   COURSE_ID   CHAR(8)   e.g. C0000001                                   */
/*   LEARNER.STATUS  'A'=active, 'I'=inactive                             */
/*   COURSE.STATUS   'O'=open,    'C'=closed                               */
/*   ENROLLMENT.STATUS 'A'=active, 'D'=dropped                             */
/*   ENROLLMENT.SOURCE 'D'=direct, 'W'=waitlist-promoted                   */
/*   WAITLIST.STATUS 'W'=waiting, 'P'=promoted, 'X'=cancelled (dropped)    */
/***************************************************************************/

-- Schema: CRSREG is the object qualifier; the creating ID needs
-- authority to create objects under it.
-- No CREATE SCHEMA: the CRSREG qualifier on each object is enough.

-- ---------------------------------------------------------------------
-- 1. LEARNER
-- ---------------------------------------------------------------------
CREATE TABLE CRSREG.LEARNER (
    LEARNER_ID   CHAR(10)     NOT NULL,
    FULL_NAME    VARCHAR(60)  NOT NULL,
    EMAIL        VARCHAR(80)  NOT NULL,
    STATUS       CHAR(1)      NOT NULL DEFAULT 'A',
    CREATED_TS   TIMESTAMP    NOT NULL WITH DEFAULT,
    UPDATED_TS   TIMESTAMP    NOT NULL WITH DEFAULT,
    CONSTRAINT PK_LEARNER
        PRIMARY KEY (LEARNER_ID),
    CONSTRAINT UQ_LEARNER_EMAIL
        UNIQUE (EMAIL),
    CONSTRAINT CK_LEARNER_STATUS
        CHECK (STATUS IN ('A', 'I'))
) IN DATABASE CRSREGDB;

CREATE INDEX IXLRNEML
    ON CRSREG.LEARNER (EMAIL);

-- ---------------------------------------------------------------------
-- 2. COURSE   (CAPACITY + ENROLLED_COUNT live here; ENROLLED_COUNT is
--    the guarded seat counter: 0 <= ENROLLED_COUNT <= CAPACITY)
-- ---------------------------------------------------------------------
CREATE TABLE CRSREG.COURSE (
    COURSE_ID      CHAR(8)      NOT NULL,
    TITLE          VARCHAR(80)  NOT NULL,
    DESCRIPTION    VARCHAR(500),
    CAPACITY       INTEGER      NOT NULL,
    ENROLLED_COUNT INTEGER      NOT NULL DEFAULT 0,
    STATUS         CHAR(1)      NOT NULL DEFAULT 'O',
    INSTRUCTOR     VARCHAR(60),
    CREATED_TS     TIMESTAMP    NOT NULL WITH DEFAULT,
    UPDATED_TS     TIMESTAMP    NOT NULL WITH DEFAULT,
    CONSTRAINT PK_COURSE
        PRIMARY KEY (COURSE_ID),
    CONSTRAINT CK_COURSE_CAPACITY
        CHECK (CAPACITY >= 0 AND CAPACITY <= 10000),
    CONSTRAINT CK_COURSE_ENROLLED
        CHECK (ENROLLED_COUNT >= 0 AND ENROLLED_COUNT <= CAPACITY),
    CONSTRAINT CK_COURSE_STATUS
        CHECK (STATUS IN ('O', 'C'))
) IN DATABASE CRSREGDB;

CREATE INDEX IXCRSSTAT
    ON CRSREG.COURSE (STATUS);

-- ---------------------------------------------------------------------
-- 3. COURSE_PREREQ  (a course may have many prerequisites; a learner
--    must have a LEARNER_COMPLETED row for every prereq course)
-- ---------------------------------------------------------------------
CREATE TABLE CRSREG.COURSE_PREREQ (
    COURSE_ID         CHAR(8)  NOT NULL,
    PREREQ_COURSE_ID  CHAR(8)  NOT NULL,
    CONSTRAINT PK_PREREQ
        PRIMARY KEY (COURSE_ID, PREREQ_COURSE_ID),
    CONSTRAINT FK_PREREQ_COURSE
        FOREIGN KEY (COURSE_ID)
        REFERENCES CRSREG.COURSE (COURSE_ID)
        ON DELETE RESTRICT,
    CONSTRAINT FK_PREREQ_PREREQ
        FOREIGN KEY (PREREQ_COURSE_ID)
        REFERENCES CRSREG.COURSE (COURSE_ID)
        ON DELETE RESTRICT,
    CONSTRAINT CK_PREREQ_NOT_SELF
        CHECK (COURSE_ID <> PREREQ_COURSE_ID)
) IN DATABASE CRSREGDB;

CREATE INDEX IXPRQPCRS
    ON CRSREG.COURSE_PREREQ (PREREQ_COURSE_ID);

-- ---------------------------------------------------------------------
-- 4. LEARNER_COMPLETED  (proof a learner passed a course; the only
--    evidence consulted by the prerequisite check)
-- ---------------------------------------------------------------------
CREATE TABLE CRSREG.LEARNER_COMPLETED (
    LEARNER_ID     CHAR(10) NOT NULL,
    COURSE_ID      CHAR(8)  NOT NULL,
    COMPLETED_DATE DATE     NOT NULL,
    GRADE          CHAR(2),
    CONSTRAINT PK_COMPLETED
        PRIMARY KEY (LEARNER_ID, COURSE_ID),
    CONSTRAINT FK_CMP_LEARNER
        FOREIGN KEY (LEARNER_ID)
        REFERENCES CRSREG.LEARNER (LEARNER_ID)
        ON DELETE RESTRICT,
    CONSTRAINT FK_CMP_COURSE
        FOREIGN KEY (COURSE_ID)
        REFERENCES CRSREG.COURSE (COURSE_ID)
        ON DELETE RESTRICT
) IN DATABASE CRSREGDB;

CREATE INDEX IXCMPCRS
    ON CRSREG.LEARNER_COMPLETED (COURSE_ID);

-- ---------------------------------------------------------------------
-- 5. ENROLLMENT  PK (COURSE_ID, LEARNER_ID).  Dropped rows are RETAINED
--    (STATUS='D') and reactivated by UPDATE, never DELETE+INSERT, so
--    history (ENROLLED_TS / DROPPED_TS / PROMOTED_TS) survives a drop.
-- ---------------------------------------------------------------------
CREATE TABLE CRSREG.ENROLLMENT (
    COURSE_ID    CHAR(8)     NOT NULL,
    LEARNER_ID   CHAR(10)    NOT NULL,
    STATUS       CHAR(1)     NOT NULL,          -- A active / D dropped
    SOURCE       CHAR(1)     NOT NULL,          -- D direct / W waitlist
    ENROLLED_TS  TIMESTAMP    NOT NULL WITH DEFAULT,
    DROPPED_TS   TIMESTAMP,
    PROMOTED_TS  TIMESTAMP,
    DROP_REASON  VARCHAR(100),
    CONSTRAINT PK_ENROLLMENT
        PRIMARY KEY (COURSE_ID, LEARNER_ID),
    CONSTRAINT FK_ENR_COURSE
        FOREIGN KEY (COURSE_ID)
        REFERENCES CRSREG.COURSE (COURSE_ID)
        ON DELETE RESTRICT,
    CONSTRAINT FK_ENR_LEARNER
        FOREIGN KEY (LEARNER_ID)
        REFERENCES CRSREG.LEARNER (LEARNER_ID)
        ON DELETE RESTRICT,
    CONSTRAINT CK_ENR_STATUS
        CHECK (STATUS IN ('A', 'D')),
    CONSTRAINT CK_ENR_SOURCE
        CHECK (SOURCE IN ('D', 'W')),
    CONSTRAINT CK_ENR_DROPPED_TS
        CHECK ((STATUS = 'D' AND DROPPED_TS IS NOT NULL)
               OR (STATUS = 'A' AND DROPPED_TS IS NULL))
) IN DATABASE CRSREGDB;

CREATE INDEX IXENRLRN
    ON CRSREG.ENROLLMENT (LEARNER_ID);

CREATE INDEX IXENRSTAT
    ON CRSREG.ENROLLMENT (STATUS);

-- ---------------------------------------------------------------------
-- 6. WAITLIST  WAIT_SEQ is a Db2 identity (NO CACHE, ORDER) so FIFO
--    order is the order rows were inserted, immune to cache loss.
--    Promoted/cancelled rows are RETAINED for audit (STATUS P/X);
--    only STATUS='W' rows are live queue entries.  There is deliberately
--    NO unique (COURSE_ID, LEARNER_ID) constraint: a learner may have
--    historic P/X rows plus at most one live W row - CRSENAL enforces
--    the "at most one W" rule under the COURSE row lock.
-- ---------------------------------------------------------------------
CREATE TABLE CRSREG.WAITLIST (
    WAIT_SEQ          BIGINT NOT NULL
        GENERATED ALWAYS AS IDENTITY
        (START WITH 1 INCREMENT BY 1 NO CACHE ORDER),
    COURSE_ID         CHAR(8)     NOT NULL,
    LEARNER_ID        CHAR(10)    NOT NULL,
    STATUS            CHAR(1)     NOT NULL DEFAULT 'W',
    ENQUEUED_TS       TIMESTAMP   NOT NULL WITH DEFAULT,
    PROMOTED_TS       TIMESTAMP,
    SKIP_COUNT        INTEGER     NOT NULL DEFAULT 0,
    LAST_SKIP_TS      TIMESTAMP,
    LAST_SKIP_REASON  VARCHAR(200),
    CONSTRAINT PK_WAITLIST
        PRIMARY KEY (WAIT_SEQ),
    CONSTRAINT FK_WL_COURSE
        FOREIGN KEY (COURSE_ID)
        REFERENCES CRSREG.COURSE (COURSE_ID)
        ON DELETE RESTRICT,
    CONSTRAINT FK_WL_LEARNER
        FOREIGN KEY (LEARNER_ID)
        REFERENCES CRSREG.LEARNER (LEARNER_ID)
        ON DELETE RESTRICT,
    CONSTRAINT CK_WL_STATUS
        CHECK (STATUS IN ('W', 'P', 'X')),
    CONSTRAINT CK_WL_SKIP
        CHECK (SKIP_COUNT >= 0),
    CONSTRAINT CK_WL_PROMOTED_TS
        CHECK ((STATUS = 'P' AND PROMOTED_TS IS NOT NULL)
               OR (STATUS <> 'P' AND PROMOTED_TS IS NULL))
) IN DATABASE CRSREGDB;

-- FIFO scan index: all waiting rows for a course in WAIT_SEQ order.
CREATE INDEX IXWLFIFO
    ON CRSREG.WAITLIST (COURSE_ID, STATUS, WAIT_SEQ);

CREATE INDEX IXWLLRN
    ON CRSREG.WAITLIST (LEARNER_ID, STATUS);

-- End of 01_create.sql
