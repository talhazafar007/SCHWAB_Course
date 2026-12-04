*====================================================================*
* CRSGRP.csd - input for the CSD utility DFHCSDUP (SYSIN)            *
* Course Registration System                                         *
*                                                                    *
* A '*' in column 1 is a comment. Every other line is a command.     *
* After DFHCSDUP, install in the region:  CEDA INSTALL GROUP(CRSGRP) *
*                                                                    *
* Site values to change: DB2ID, APPLID, NETWORKID, PORTNUMBER.       *
* Only one DB2CONN can be installed per region. If the region        *
* already has one, delete the DB2CONN definition below.              *
* CRSDRY is a batch driver and is intentionally not defined.         *
*====================================================================*

* Programs
DEFINE PROGRAM(CRSCICS) GROUP(CRSGRP)
       LANGUAGE(COBOL) DATALOCATION(ANY) EXECKEY(USER)
DEFINE PROGRAM(CRSENAL) GROUP(CRSGRP)
       LANGUAGE(COBOL) DATALOCATION(ANY) EXECKEY(USER)
DEFINE PROGRAM(CRSRTN) GROUP(CRSGRP)
       LANGUAGE(COBOL) DATALOCATION(ANY) EXECKEY(USER)
DEFINE PROGRAM(CRSINQ) GROUP(CRSGRP)
       LANGUAGE(COBOL) DATALOCATION(ANY) EXECKEY(USER)

* Transactions: CRSR = enroll/drop, CRSQ = read requests
DEFINE TRANSACTION(CRSR) GROUP(CRSGRP)
       PROGRAM(CRSCICS) TASKDATALOC(ANY)
DEFINE TRANSACTION(CRSQ) GROUP(CRSGRP)
       PROGRAM(CRSINQ) TASKDATALOC(ANY)

* Db2 attachment: both transactions use plan CRSENAL
DEFINE DB2CONN(CRSDB2C) GROUP(CRSGRP)
       DB2ID(DBG1)
DEFINE DB2ENTRY(CRSDB2E) GROUP(CRSGRP)
       PLAN(CRSENAL) AUTHTYPE(USERID) THREADLIMIT(10)
DEFINE DB2TRAN(CRSTRNR) GROUP(CRSGRP)
       ENTRY(CRSDB2E) TRANSID(CRSR)
DEFINE DB2TRAN(CRSTRNQ) GROUP(CRSGRP)
       ENTRY(CRSDB2E) TRANSID(CRSQ)

* IPIC: listener and connection used by z/OS Connect
DEFINE TCPIPSERVICE(CRSIPIC) GROUP(CRSGRP)
       PROTOCOL(IPIC) PORTNUMBER(5094) TRANSACTION(CISS)
       URM(DFHISAIP) STATUS(OPEN)
DEFINE IPCONN(CRSI) GROUP(CRSGRP)
       APPLID(ZOSCONN) NETWORKID(CRSNET) TCPIPSERVICE(CRSIPIC)
       RECEIVECOUNT(100) SENDCOUNT(0) INSERVICE(YES)
