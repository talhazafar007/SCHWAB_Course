       IDENTIFICATION DIVISION.
       PROGRAM-ID. CRSINQ.
       AUTHOR. CRSREG PROJECT.
      *
      * CRSINQ - read-only CICS program (TRANSID CRSQ) behind the four
      * GET requests in zosconnect/openapi.yaml. COMMAREA: CRSILINK.
      * It never changes data, so it needs no SYNCPOINT.
      *
      * shortcut: one reply, no paging: 40 courses, 10 prerequisites,
      * 50 enrollments, 50 waitlist rows. INQ-MORE = 'Y' when cut;
      * add a start key to the COMMAREA when a site outgrows this.
      *
       ENVIRONMENT DIVISION.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01  WS-EOF                  PIC X.
       01  WS-PRQ-EOF              PIC X.
       01  WS-ONE-COURSE           PIC X(8).
       01  WS-LEARNER-ID           PIC X(10).
       01  WS-IDX                  PIC S9(9) COMP.
       01  WS-PRQ                  PIC X(8).
       01  WS-COURSE.
           05  WS-C-ID             PIC X(8).
           05  WS-C-TITLE          PIC X(80).
           05  WS-C-DESC           PIC X(500).
           05  WS-C-CAPACITY       PIC S9(9) COMP.
           05  WS-C-ENROLLED       PIC S9(9) COMP.
           05  WS-C-STATUS         PIC X.
           05  WS-C-INSTRUCTOR     PIC X(60).
       01  WS-LEARNER.
           05  WS-L-NAME           PIC X(60).
           05  WS-L-EMAIL          PIC X(80).
           05  WS-L-STATUS         PIC X.
       01  WS-ENROLL.
           05  WS-E-COURSE         PIC X(8).
           05  WS-E-TITLE          PIC X(80).
           05  WS-E-STATUS         PIC X.
           05  WS-E-SOURCE         PIC X.
           05  WS-E-ENROLLED       PIC X(19).
           05  WS-E-DROPPED        PIC X(19).
           05  WS-E-PROMOTED       PIC X(19).
       01  WS-WAIT.
           05  WS-W-COURSE         PIC X(8).
           05  WS-W-TITLE          PIC X(80).
           05  WS-W-SEQ            PIC S9(18) COMP.
           05  WS-W-POSITION       PIC S9(9) COMP.
           05  WS-W-SKIPS          PIC S9(9) COMP.
           05  WS-W-SKIP-TS        PIC X(19).
           05  WS-W-REASON         PIC X(200).
      *
           EXEC SQL
               INCLUDE SQLCA
           END-EXEC.
      *
      *    WS-ONE-COURSE = spaces lists every course.
           EXEC SQL
               DECLARE CRS-CUR CURSOR FOR
                   SELECT COURSE_ID, TITLE,
                          COALESCE(DESCRIPTION, ' '),
                          CAPACITY, ENROLLED_COUNT, STATUS,
                          COALESCE(INSTRUCTOR, ' ')
                     FROM CRSREG.COURSE
                    WHERE :WS-ONE-COURSE = ' '
                       OR COURSE_ID = :WS-ONE-COURSE
                    ORDER BY COURSE_ID
           END-EXEC.
      *
           EXEC SQL
               DECLARE PRQ-CUR CURSOR FOR
                   SELECT PREREQ_COURSE_ID
                     FROM CRSREG.COURSE_PREREQ
                    WHERE COURSE_ID = :WS-C-ID
                    ORDER BY PREREQ_COURSE_ID
           END-EXEC.
      *
      *    Timestamps as YYYY-MM-DDTHH:MM:SS; blank when NULL.
           EXEC SQL
               DECLARE ENR-CUR CURSOR FOR
                   SELECT E.COURSE_ID, C.TITLE, E.STATUS, E.SOURCE,
                     CHAR(DATE(E.ENROLLED_TS), ISO) CONCAT 'T'
                       CONCAT CHAR(TIME(E.ENROLLED_TS), JIS),
                     COALESCE(CHAR(DATE(E.DROPPED_TS), ISO) CONCAT 'T'
                       CONCAT CHAR(TIME(E.DROPPED_TS), JIS), ' '),
                     COALESCE(CHAR(DATE(E.PROMOTED_TS), ISO) CONCAT 'T'
                       CONCAT CHAR(TIME(E.PROMOTED_TS), JIS), ' ')
                     FROM CRSREG.ENROLLMENT E
                     JOIN CRSREG.COURSE C
                       ON C.COURSE_ID = E.COURSE_ID
                    WHERE E.LEARNER_ID = :WS-LEARNER-ID
                    ORDER BY E.COURSE_ID
           END-EXEC.
      *
           EXEC SQL
               DECLARE WL-CUR CURSOR FOR
                   SELECT W.COURSE_ID, C.TITLE, W.WAIT_SEQ,
                     (SELECT COUNT(*)
                        FROM CRSREG.WAITLIST X
                       WHERE X.COURSE_ID = W.COURSE_ID
                         AND X.STATUS = 'W'
                         AND X.WAIT_SEQ <= W.WAIT_SEQ),
                     W.SKIP_COUNT,
                     COALESCE(CHAR(DATE(W.LAST_SKIP_TS), ISO) CONCAT 'T'
                       CONCAT CHAR(TIME(W.LAST_SKIP_TS), JIS), ' '),
                     COALESCE(W.LAST_SKIP_REASON, ' ')
                     FROM CRSREG.WAITLIST W
                     JOIN CRSREG.COURSE C
                       ON C.COURSE_ID = W.COURSE_ID
                    WHERE W.LEARNER_ID = :WS-LEARNER-ID
                      AND W.STATUS = 'W'
                    ORDER BY W.WAIT_SEQ
           END-EXEC.
      *
       LINKAGE SECTION.
       01  DFHCOMMAREA             PIC X(29834).
       COPY CRSILINK.
       PROCEDURE DIVISION.
       MAIN-PARA.
      *    A short or missing COMMAREA must never be read or written.
           IF EIBCALEN < LENGTH OF DFHCOMMAREA
               EXEC CICS ABEND ABCODE('CRSL')
               END-EXEC
           END-IF
           SET ADDRESS OF CRSILINK TO ADDRESS OF DFHCOMMAREA
           MOVE '00' TO INQ-RC
           MOVE 0 TO INQ-SQLCODE INQ-COUNT INQ-WAIT-COUNT
           MOVE 'N' TO INQ-MORE
           INITIALIZE INQ-DATA
           MOVE INQ-LEARNER-ID TO WS-LEARNER-ID
           EVALUATE INQ-FUNCTION
               WHEN 'L'
                   MOVE SPACES TO WS-ONE-COURSE
                   PERFORM READ-COURSES
               WHEN 'C'
                   MOVE INQ-COURSE-ID TO WS-ONE-COURSE
                   IF WS-ONE-COURSE = SPACES
                       MOVE 'NF' TO INQ-RC
                   ELSE
                       PERFORM READ-COURSES
                       IF INQ-RC = '00' AND INQ-COUNT = 0
                           MOVE 'NF' TO INQ-RC
                       END-IF
                   END-IF
               WHEN 'S'
                   PERFORM READ-LEARNER
               WHEN 'E'
                   PERFORM READ-LEARNER
                   IF INQ-RC = '00'
                       PERFORM READ-ENROLLMENTS
                   END-IF
                   IF INQ-RC = '00'
                       PERFORM READ-WAITLIST
                   END-IF
               WHEN OTHER
                   MOVE 'IV' TO INQ-RC
           END-EVALUATE
           EXEC CICS RETURN
           END-EXEC.
      *
       READ-COURSES.
           EXEC SQL
               OPEN CRS-CUR
           END-EXEC
           PERFORM CHECK-SQL
           MOVE 'N' TO WS-EOF
           PERFORM UNTIL WS-EOF = 'Y' OR INQ-RC NOT = '00'
               EXEC SQL
                   FETCH CRS-CUR
                    INTO :WS-C-ID, :WS-C-TITLE, :WS-C-DESC,
                         :WS-C-CAPACITY, :WS-C-ENROLLED,
                         :WS-C-STATUS, :WS-C-INSTRUCTOR
               END-EXEC
               EVALUATE TRUE
                   WHEN SQLCODE = 100
                       MOVE 'Y' TO WS-EOF
                   WHEN SQLCODE NOT = 0
                       PERFORM CHECK-SQL
                   WHEN INQ-COUNT >= 40
                       MOVE 'Y' TO INQ-MORE WS-EOF
                   WHEN OTHER
                       PERFORM ADD-COURSE
               END-EVALUATE
           END-PERFORM
           EXEC SQL
               CLOSE CRS-CUR
           END-EXEC.
      *
       ADD-COURSE.
           ADD 1 TO INQ-COUNT
           MOVE WS-C-ID         TO CRS-ID(INQ-COUNT)
           MOVE WS-C-TITLE      TO CRS-TITLE(INQ-COUNT)
           MOVE WS-C-DESC       TO CRS-DESC(INQ-COUNT)
           MOVE WS-C-CAPACITY   TO CRS-CAPACITY(INQ-COUNT)
           MOVE WS-C-ENROLLED   TO CRS-ENROLLED(INQ-COUNT)
           COMPUTE CRS-AVAILABLE(INQ-COUNT) =
                   WS-C-CAPACITY - WS-C-ENROLLED
           MOVE WS-C-STATUS     TO CRS-STATUS(INQ-COUNT)
           MOVE WS-C-INSTRUCTOR TO CRS-INSTRUCTOR(INQ-COUNT)
           PERFORM READ-PREREQS.
      *
       READ-PREREQS.
           MOVE 0 TO WS-IDX
           EXEC SQL
               OPEN PRQ-CUR
           END-EXEC
           PERFORM CHECK-SQL
           MOVE 'N' TO WS-PRQ-EOF
           PERFORM UNTIL WS-PRQ-EOF = 'Y' OR INQ-RC NOT = '00'
               EXEC SQL
                   FETCH PRQ-CUR INTO :WS-PRQ
               END-EXEC
               EVALUATE TRUE
                   WHEN SQLCODE = 100
                       MOVE 'Y' TO WS-PRQ-EOF
                   WHEN SQLCODE NOT = 0
                       PERFORM CHECK-SQL
                   WHEN WS-IDX >= 10
                       MOVE 'Y' TO INQ-MORE WS-PRQ-EOF
                   WHEN OTHER
                       ADD 1 TO WS-IDX
                       MOVE WS-PRQ TO CRS-PRQ(INQ-COUNT, WS-IDX)
               END-EVALUATE
           END-PERFORM
           MOVE WS-IDX TO CRS-PRQ-COUNT(INQ-COUNT)
           EXEC SQL
               CLOSE PRQ-CUR
           END-EXEC.
      *
       READ-LEARNER.
           EXEC SQL
               SELECT FULL_NAME, EMAIL, STATUS
                 INTO :WS-L-NAME, :WS-L-EMAIL, :WS-L-STATUS
                 FROM CRSREG.LEARNER
                WHERE LEARNER_ID = :WS-LEARNER-ID
           END-EXEC
           EVALUATE SQLCODE
               WHEN 0
                   MOVE WS-LEARNER-ID TO LRN-ID
                   MOVE WS-L-NAME     TO LRN-NAME
                   MOVE WS-L-EMAIL    TO LRN-EMAIL
                   MOVE WS-L-STATUS   TO LRN-STATUS
               WHEN 100
                   MOVE 'NF' TO INQ-RC
               WHEN OTHER
                   PERFORM CHECK-SQL
           END-EVALUATE.
      *
       READ-ENROLLMENTS.
           EXEC SQL
               OPEN ENR-CUR
           END-EXEC
           PERFORM CHECK-SQL
           MOVE 'N' TO WS-EOF
           PERFORM UNTIL WS-EOF = 'Y' OR INQ-RC NOT = '00'
               EXEC SQL
                   FETCH ENR-CUR
                    INTO :WS-E-COURSE, :WS-E-TITLE, :WS-E-STATUS,
                         :WS-E-SOURCE, :WS-E-ENROLLED,
                         :WS-E-DROPPED, :WS-E-PROMOTED
               END-EXEC
               EVALUATE TRUE
                   WHEN SQLCODE = 100
                       MOVE 'Y' TO WS-EOF
                   WHEN SQLCODE NOT = 0
                       PERFORM CHECK-SQL
                   WHEN INQ-COUNT >= 50
                       MOVE 'Y' TO INQ-MORE WS-EOF
                   WHEN OTHER
                       ADD 1 TO INQ-COUNT
                       MOVE WS-E-COURSE   TO ENR-COURSE-ID(INQ-COUNT)
                       MOVE WS-E-TITLE    TO ENR-TITLE(INQ-COUNT)
                       MOVE WS-E-STATUS   TO ENR-STATUS(INQ-COUNT)
                       MOVE WS-E-SOURCE   TO ENR-SOURCE(INQ-COUNT)
                       MOVE WS-E-ENROLLED TO ENR-ENROLLED-TS(INQ-COUNT)
                       MOVE WS-E-DROPPED  TO ENR-DROPPED-TS(INQ-COUNT)
                       MOVE WS-E-PROMOTED TO ENR-PROMOTED-TS(INQ-COUNT)
               END-EVALUATE
           END-PERFORM
           EXEC SQL
               CLOSE ENR-CUR
           END-EXEC.
      *
       READ-WAITLIST.
           EXEC SQL
               OPEN WL-CUR
           END-EXEC
           PERFORM CHECK-SQL
           MOVE 'N' TO WS-EOF
           PERFORM UNTIL WS-EOF = 'Y' OR INQ-RC NOT = '00'
               EXEC SQL
                   FETCH WL-CUR
                    INTO :WS-W-COURSE, :WS-W-TITLE, :WS-W-SEQ,
                         :WS-W-POSITION, :WS-W-SKIPS,
                         :WS-W-SKIP-TS, :WS-W-REASON
               END-EXEC
               EVALUATE TRUE
                   WHEN SQLCODE = 100
                       MOVE 'Y' TO WS-EOF
                   WHEN SQLCODE NOT = 0
                       PERFORM CHECK-SQL
                   WHEN INQ-WAIT-COUNT >= 50
                       MOVE 'Y' TO INQ-MORE WS-EOF
                   WHEN OTHER
                       ADD 1 TO INQ-WAIT-COUNT
                       MOVE WS-W-COURSE  TO WL-COURSE-ID(INQ-WAIT-COUNT)
                       MOVE WS-W-TITLE   TO WL-TITLE(INQ-WAIT-COUNT)
                       MOVE WS-W-SEQ     TO WL-SEQ(INQ-WAIT-COUNT)
                       MOVE WS-W-POSITION
                         TO WL-POSITION(INQ-WAIT-COUNT)
                       MOVE WS-W-SKIPS
                         TO WL-SKIP-COUNT(INQ-WAIT-COUNT)
                       MOVE WS-W-SKIP-TS TO WL-SKIP-TS(INQ-WAIT-COUNT)
                       MOVE WS-W-REASON
                         TO WL-SKIP-REASON(INQ-WAIT-COUNT)
               END-EVALUATE
           END-PERFORM
           EXEC SQL
               CLOSE WL-CUR
           END-EXEC.
      *
      * Any SQLCODE other than 0 is an error here.
       CHECK-SQL.
           IF SQLCODE NOT = 0
               MOVE SQLCODE TO INQ-SQLCODE
               MOVE 'ER' TO INQ-RC
           END-IF.
