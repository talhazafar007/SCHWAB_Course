       IDENTIFICATION DIVISION.
       PROGRAM-ID. CRSRTN.
       AUTHOR. CRSREG PROJECT.
       DATE-WRITTEN. 2025.
      *
      * CRSRTN - Return-area formatter/validator for CRSREG.
      *
      * Callable helper used by CRSCICS after CRSENAL.  It validates
      * that LINK-OUTCOME is one of the mandated codes and builds a
      * flat 200-byte response string for z/OS Connect to map into
      * the REST response body (see zosconnect/openapi.yaml,
      * EnrollResponse schema).  It never touches Db2 and never
      * changes the outcome; on invalid input it returns a non-zero
      * RESP-STATUS so CRSCICS rolls the transaction back.
      *
      *   CALL 'CRSRTN' USING CRSLINK WS-RESP-AREA WS-RESP-STATUS
      *   RESP-STATUS 0 = ok, 8 = invalid link area.
      *
       ENVIRONMENT DIVISION.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       01  WS-VALID          PIC X VALUE 'N'.
       01  WS-IDX            PIC 9(4) COMP.
       01  WS-PTR            PIC 9(4) COMP.
       01  WS-WAITPOS        PIC 9(9).
       01  WS-PROMOTED       PIC 9(9).
       01  WS-SKIPPED        PIC 9(9).
       01  WS-IDX-TEXT       PIC 99.
       LINKAGE SECTION.
       COPY CRSLINK.
       01  RTN-RESPONSE      PIC X(200).
       01  RTN-STATUS        PIC S9(9) COMP.
       PROCEDURE DIVISION USING CRSLINK RTN-RESPONSE RTN-STATUS.
       MAIN-PARA.
           MOVE 0 TO RTN-STATUS
           MOVE SPACES TO RTN-RESPONSE
           EVALUATE LINK-OUTCOME
               WHEN 'EN' MOVE 'Y' TO WS-VALID
               WHEN 'WL' MOVE 'Y' TO WS-VALID
               WHEN 'AE' MOVE 'Y' TO WS-VALID
               WHEN 'AW' MOVE 'Y' TO WS-VALID
               WHEN 'NP' MOVE 'Y' TO WS-VALID
               WHEN 'NF' MOVE 'Y' TO WS-VALID
               WHEN 'CL' MOVE 'Y' TO WS-VALID
               WHEN 'DR' MOVE 'Y' TO WS-VALID
               WHEN 'DW' MOVE 'Y' TO WS-VALID
               WHEN 'AC' MOVE 'Y' TO WS-VALID
               WHEN 'ND' MOVE 'Y' TO WS-VALID
               WHEN 'BRT' MOVE 'Y' TO WS-VALID
               WHEN 'ER' MOVE 'Y' TO WS-VALID
               WHEN OTHER
                   MOVE 'N' TO WS-VALID
           END-EVALUATE
           IF WS-VALID = 'N'
               MOVE 8 TO RTN-STATUS
               MOVE 'INVALID OUTCOME CODE IN LINK AREA'
                   TO RTN-RESPONSE
               EXIT PROGRAM
           END-IF
           MOVE LINK-WAIT-POS TO WS-WAITPOS
           MOVE LINK-PROMOTED-COUNT TO WS-PROMOTED
           MOVE LINK-SKIPPED-COUNT TO WS-SKIPPED
           MOVE 1 TO WS-PTR
      *    Flat response: OUTCOME=.. LEARNER=.. COURSE=.. WAITPOS=..
      *    PROMOTED=.. SKIPPED=.. SQLCODE=.. TXN=.. MSG=..
           STRING 'OUTCOME=' DELIMITED BY SIZE
                  LINK-OUTCOME DELIMITED BY SIZE
                  ' LEARNER=' DELIMITED BY SIZE
                  LINK-LEARNER-ID DELIMITED BY SIZE
                  ' COURSE=' DELIMITED BY SIZE
                  LINK-COURSE-ID DELIMITED BY SIZE
                  ' WAITPOS=' DELIMITED BY SIZE
                  WS-WAITPOS DELIMITED BY SIZE
                  ' PROMOTED=' DELIMITED BY SIZE
                  WS-PROMOTED DELIMITED BY SIZE
                  ' SKIPPED=' DELIMITED BY SIZE
                  WS-SKIPPED DELIMITED BY SIZE
                  ' TXN=' DELIMITED BY SIZE
                  LINK-TXN-RESULT DELIMITED BY SIZE
                  ' MSG=' DELIMITED BY SIZE
                  LINK-MESSAGE DELIMITED BY SIZE
                  INTO RTN-RESPONSE WITH POINTER WS-PTR
           END-STRING
      *    Append promoted learners: PROMOTED1=.. PROMOTED2=..
           PERFORM VARYING WS-IDX FROM 1 BY 1 UNTIL WS-IDX > 10
               IF WS-IDX <= LINK-PROMOTED-COUNT
                   MOVE WS-IDX TO WS-IDX-TEXT
                   STRING ' PROMOTED' DELIMITED BY SIZE
                          WS-IDX-TEXT DELIMITED BY SIZE
                          '=' DELIMITED BY SIZE
                          PRO-LEARNER-ID(WS-IDX) DELIMITED BY SIZE
                          INTO RTN-RESPONSE WITH POINTER WS-PTR
                   END-STRING
               END-IF
           END-PERFORM
           EXIT PROGRAM.
