       IDENTIFICATION DIVISION.
       PROGRAM-ID. CRSCICS.
       AUTHOR. CRSREG PROJECT.
       DATE-WRITTEN. 2025.
      *
      * CRSCICS - CICS COMMAREA wrapper around CRSENAL.
      *
      * Invoked as a CICS transaction (see CRSGRP.csd, TRANSID CRSR).
      * The caller (z/OS Connect via IPIC, or a CICS terminal / bridge)
      * passes a 260-byte CRSLINK COMMAREA.  This wrapper:
      *   1. copies DFHCOMMAREA into working storage,
      *   2. forces LINK-COMMIT-MODE = 'C' (CICS owns the transaction),
      *   3. CALLs CRSENAL (which never COMMITs in CICS mode),
      *   4. on BRT (blocked / retry) does SYNCPOINT ROLLBACK and
      *      retries up to 3 attempts - retry handling on RT,
      *   5. calls CRSRTN to validate/format the return area,
      *   6. issues SYNCPOINT (TXN-RESULT 'C') or
      *      SYNCPOINT ROLLBACK ('R'),
      *   7. copies the result back to DFHCOMMAREA and RETURNs.
      *
       ENVIRONMENT DIVISION.
       DATA DIVISION.
       WORKING-STORAGE SECTION.
       COPY CRSLINK.
       01  WS-CTRL.
           05  WS-ATTEMPT        PIC 9(4) COMP VALUE 0.
           05  WS-DONE           PIC X VALUE 'N'.
           05  WS-RESP-STATUS    PIC S9(9) COMP VALUE 0.
       01  WS-RESP-AREA          PIC X(200).
       LINKAGE SECTION.
       01  DFHCOMMAREA         PIC X(260).
       PROCEDURE DIVISION.
       MAIN-PARA.
      *    A short or missing COMMAREA must never be read or written.
           IF EIBCALEN < LENGTH OF DFHCOMMAREA
               EXEC CICS ABEND ABCODE('CRSL')
               END-EXEC
           END-IF
           EXEC CICS HANDLE ABEND LABEL(HANDLE-ABEND)
           END-EXEC
           MOVE DFHCOMMAREA TO CRSLINK
           MOVE 'C' TO LINK-COMMIT-MODE
           MOVE 0 TO WS-ATTEMPT
           MOVE 'N' TO WS-DONE
           PERFORM UNTIL WS-DONE = 'Y'
               ADD 1 TO WS-ATTEMPT
               CALL 'CRSENAL' USING CRSLINK
               IF LINK-OUTCOME = 'BRT' AND WS-ATTEMPT < 3
      *            Blocked: roll back this attempt and retry.
                   EXEC CICS SYNCPOINT ROLLBACK
                   END-EXEC
                   CONTINUE
               ELSE
                   MOVE 'Y' TO WS-DONE
               END-IF
           END-PERFORM
      *    Format/validate the response via CRSRTN.  CRSRTN never
      *    changes the business outcome; a non-zero status turns an
      *    otherwise committable result into a rollback.
           CALL 'CRSRTN' USING CRSLINK WS-RESP-AREA WS-RESP-STATUS
           IF WS-RESP-STATUS NOT = 0
               MOVE 'R' TO LINK-TXN-RESULT
               MOVE 'ER' TO LINK-OUTCOME
               MOVE WS-RESP-AREA TO LINK-MESSAGE
           END-IF
           IF LINK-TXN-RESULT = 'C'
               EXEC CICS SYNCPOINT
               END-EXEC
           ELSE
               EXEC CICS SYNCPOINT ROLLBACK
               END-EXEC
           END-IF
           MOVE CRSLINK TO DFHCOMMAREA
           EXEC CICS RETURN
           END-EXEC.
      *
       HANDLE-ABEND.
           MOVE 'ER' TO LINK-OUTCOME
           MOVE 'CICS ABEND IN CRSCICS' TO LINK-MESSAGE
           MOVE 'R' TO LINK-TXN-RESULT
           EXEC CICS SYNCPOINT ROLLBACK
           END-EXEC
           MOVE CRSLINK TO DFHCOMMAREA
           EXEC CICS RETURN
           END-EXEC.
