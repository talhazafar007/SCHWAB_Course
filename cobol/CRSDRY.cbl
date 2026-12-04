       IDENTIFICATION DIVISION.
       PROGRAM-ID. CRSDRY.
       AUTHOR. CRSREG PROJECT.
       DATE-WRITTEN. 2025.
      *
      * CRSDRY - Batch test driver for CRSENAL.
      *
      * Reads a fixed-column request file (TEST1.in / TEST2.in /
      * CONC.in), calls CRSENAL once per record (LINK-COMMIT-MODE =
      * 'B', batch owns the commit), and prints PASS/FAIL per test
      * plus a final summary.  Ends with RETURN-CODE 8 if any test
      * fails, 0 otherwise.
      *
      * Fixed-column layout (39 bytes, space padded):
      *   Columns  1- 8  Request ID          (PIC X(8))
      *   Column   9     Action E/D          (PIC X)
      *   Columns 10-19  Learner ID          (PIC X(10))
      *   Columns 20-27  Course ID           (PIC X(8))
      *   Columns 28-29  Expected outcome    (PIC X(2))
      *   Columns 30-39  Expected promoted   (PIC X(10), blank = none)
      *                                          learner
      *
      * DD names (allocate in the JCL for the test job):
      *   TESTIN  - request file (SYSUT1)
      *   SYSOUT  - PASS/FAIL report
      *
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT IN-FILE ASSIGN TO TESTIN
               ORGANIZATION IS SEQUENTIAL.
           SELECT OUT-FILE ASSIGN TO SYSOUT
               ORGANIZATION IS SEQUENTIAL.
       DATA DIVISION.
       FILE SECTION.
       FD  IN-FILE
           RECORDING MODE IS F
           BLOCK CONTAINS 0 RECORDS.
       01  IN-RECORD         PIC X(80).
       FD  OUT-FILE
           RECORDING MODE IS F
           BLOCK CONTAINS 0 RECORDS.
       01  OUT-RECORD        PIC X(132).
       WORKING-STORAGE SECTION.
       01  WS-FLAGS.
           05  WS-EOF            PIC X VALUE 'N'.
           05  WS-TEST-RESULT    PIC X VALUE 'N'.
           05  WS-BLANK-REC      PIC X VALUE 'N'.
       01  WS-COUNTS.
           05  WS-TOTAL          PIC 9(9) COMP VALUE 0.
           05  WS-PASSED         PIC 9(9) COMP VALUE 0.
           05  WS-FAILED         PIC 9(9) COMP VALUE 0.
       01  WS-REQUEST.
           05  REQ-ID            PIC X(8).
           05  REQ-ACTION        PIC X.
           05  REQ-LEARNER       PIC X(10).
           05  REQ-COURSE        PIC X(8).
           05  REQ-EXPECTED      PIC X(2).
           05  REQ-EXP-PROMOTED  PIC X(10).
           05  FILLER            PIC X(41).
       COPY CRSLINK.
       01  WS-REPORT-LINE.
           05  RPT-REQ           PIC X(8).
           05  FILLER            PIC X(1) VALUE SPACE.
           05  RPT-RESULT        PIC X(4).
           05  FILLER            PIC X(1) VALUE SPACE.
           05  RPT-EXPECTED      PIC X(2).
           05  FILLER            PIC X(1) VALUE SPACE.
           05  RPT-ACTUAL        PIC X(3).
           05  FILLER            PIC X(1) VALUE SPACE.
           05  RPT-PROMOTED      PIC X(10).
           05  FILLER            PIC X(1) VALUE SPACE.
           05  RPT-MESSAGE       PIC X(100).
       01  WS-SUMMARY.
           05  SUM-TOTAL         PIC 9(9).
           05  FILLER            PIC X(20) VALUE ' TESTS RUN, '.
           05  SUM-PASSED        PIC 9(9).
           05  FILLER            PIC X(10) VALUE ' PASSED, '.
           05  SUM-FAILED        PIC 9(9).
           05  FILLER            PIC X(10) VALUE ' FAILED.'.
       PROCEDURE DIVISION.
       MAIN-PARA.
           OPEN INPUT IN-FILE
           OPEN OUTPUT OUT-FILE
           MOVE 'N' TO WS-EOF
           PERFORM UNTIL WS-EOF = 'Y'
               READ IN-FILE
                   AT END MOVE 'Y' TO WS-EOF
                   NOT AT END
                       PERFORM PROCESS-RECORD
               END-READ
           END-PERFORM
           PERFORM PRINT-SUMMARY
           CLOSE IN-FILE
           CLOSE OUT-FILE
           IF WS-FAILED > 0 OR WS-TOTAL = 0
               MOVE 8 TO RETURN-CODE
           ELSE
               MOVE 0 TO RETURN-CODE
           END-IF
           GOBACK.
      *
       PROCESS-RECORD.
           MOVE IN-RECORD TO WS-REQUEST
           IF REQ-ID = SPACES AND REQ-ACTION = SPACE
               EXIT PARAGRAPH
           END-IF
           ADD 1 TO WS-TOTAL
      *    Reset the link area (input fields only), batch commit mode.
           MOVE SPACES TO CRSLINK
           MOVE REQ-ACTION TO LINK-ACTION
           MOVE REQ-LEARNER TO LINK-LEARNER-ID
           MOVE REQ-COURSE TO LINK-COURSE-ID
           MOVE 'B' TO LINK-COMMIT-MODE
           MOVE 0 TO LINK-WAIT-POS LINK-PROMOTED-COUNT
                      LINK-SKIPPED-COUNT LINK-SQLCODE
           CALL 'CRSENAL' USING CRSLINK
           PERFORM EVALUATE-RESULT
           PERFORM PRINT-RESULT.
      *
       EVALUATE-RESULT.
           MOVE 'Y' TO WS-TEST-RESULT
           IF LINK-OUTCOME NOT = REQ-EXPECTED
               MOVE 'N' TO WS-TEST-RESULT
           END-IF
      *    Expected promoted learner: blank means "no promotion".
           IF REQ-EXP-PROMOTED = SPACES
               IF LINK-PROMOTED-COUNT NOT = 0
                   MOVE 'N' TO WS-TEST-RESULT
               END-IF
           ELSE
               IF LINK-PROMOTED-COUNT = 0
                   MOVE 'N' TO WS-TEST-RESULT
               ELSE
                   IF PRO-LEARNER-ID(1) NOT = REQ-EXP-PROMOTED
                       MOVE 'N' TO WS-TEST-RESULT
                   END-IF
               END-IF
           END-IF
           IF WS-TEST-RESULT = 'Y'
               ADD 1 TO WS-PASSED
           ELSE
               ADD 1 TO WS-FAILED
           END-IF.
      *
       PRINT-RESULT.
           MOVE SPACES TO WS-REPORT-LINE OUT-RECORD
           MOVE REQ-ID TO RPT-REQ
           IF WS-TEST-RESULT = 'Y'
               MOVE 'PASS' TO RPT-RESULT
           ELSE
               MOVE 'FAIL' TO RPT-RESULT
           END-IF
           MOVE REQ-EXPECTED TO RPT-EXPECTED
           MOVE LINK-OUTCOME TO RPT-ACTUAL
           IF LINK-PROMOTED-COUNT > 0
               MOVE PRO-LEARNER-ID(1) TO RPT-PROMOTED
           END-IF
           MOVE LINK-MESSAGE TO RPT-MESSAGE
           MOVE WS-REPORT-LINE TO OUT-RECORD
           WRITE OUT-RECORD.
      *
       PRINT-SUMMARY.
           MOVE SPACES TO OUT-RECORD
           MOVE '=== CRSDRY SUMMARY ===' TO OUT-RECORD
           WRITE OUT-RECORD
           MOVE WS-TOTAL TO SUM-TOTAL
           MOVE WS-PASSED TO SUM-PASSED
           MOVE WS-FAILED TO SUM-FAILED
           MOVE SPACES TO OUT-RECORD
           STRING 'TOTAL:' DELIMITED BY SIZE
                  WS-SUMMARY DELIMITED BY SIZE
                  INTO OUT-RECORD
           END-STRING
           WRITE OUT-RECORD.
