      *----------------------------------------------------------------*
      * CRSILINK.cpy - COMMAREA of the read program CRSINQ             *
      * Total length: 29834 bytes (34 header + 29800 data).            *
      * FUNCTION  'L' list courses      'C' one course (COURSE-ID)     *
      *           'S' one learner       'E' learner enrollments        *
      *                                     and live waitlist          *
      * RC        '00' ok  'NF' not found (HTTP 404)                   *
      *           'IV' bad function     'ER' SQL error (SQLCODE)       *
      * COUNT     courses returned ('L','C') or enrollments ('E')      *
      * MORE      'Y' when a list was cut at its maximum               *
      *----------------------------------------------------------------*
       01  CRSILINK.
           05  INQ-FUNCTION         PIC X.
           05  INQ-LEARNER-ID       PIC X(10).
           05  INQ-COURSE-ID        PIC X(8).
           05  INQ-RC               PIC X(2).
           05  INQ-SQLCODE          PIC S9(9) COMP.
           05  INQ-COUNT            PIC S9(9) COMP.
           05  INQ-WAIT-COUNT       PIC S9(9) COMP.
           05  INQ-MORE             PIC X.
           05  INQ-DATA             PIC X(29800).
           05  INQ-COURSES REDEFINES INQ-DATA.
               10  INQ-CRS OCCURS 40 TIMES.
                   15  CRS-ID           PIC X(8).
                   15  CRS-TITLE        PIC X(80).
                   15  CRS-DESC         PIC X(500).
                   15  CRS-CAPACITY     PIC S9(9) COMP.
                   15  CRS-ENROLLED     PIC S9(9) COMP.
                   15  CRS-AVAILABLE    PIC S9(9) COMP.
                   15  CRS-STATUS       PIC X.
                   15  CRS-INSTRUCTOR   PIC X(60).
                   15  CRS-PRQ-COUNT    PIC S9(9) COMP.
                   15  CRS-PRQ          PIC X(8) OCCURS 10 TIMES.
           05  INQ-STUDENT REDEFINES INQ-DATA.
               10  LRN-ID               PIC X(10).
               10  LRN-NAME             PIC X(60).
               10  LRN-EMAIL            PIC X(80).
               10  LRN-STATUS           PIC X.
               10  INQ-ENR OCCURS 50 TIMES.
                   15  ENR-COURSE-ID    PIC X(8).
                   15  ENR-TITLE        PIC X(80).
                   15  ENR-STATUS       PIC X.
                   15  ENR-SOURCE       PIC X.
                   15  ENR-ENROLLED-TS  PIC X(19).
                   15  ENR-DROPPED-TS   PIC X(19).
                   15  ENR-PROMOTED-TS  PIC X(19).
               10  INQ-WL OCCURS 50 TIMES.
                   15  WL-COURSE-ID     PIC X(8).
                   15  WL-TITLE         PIC X(80).
                   15  WL-SEQ           PIC S9(18) COMP.
                   15  WL-POSITION      PIC S9(9) COMP.
                   15  WL-SKIP-COUNT    PIC S9(9) COMP.
                   15  WL-SKIP-TS       PIC X(19).
                   15  WL-SKIP-REASON   PIC X(200).
               10  FILLER               PIC X(6149).
