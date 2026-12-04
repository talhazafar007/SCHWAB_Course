package com.ibm.crs.client;

import java.util.List;

/**
 * Result of an enroll or drop call. Field-for-field mapping of the
 * CRSLINK COMMAREA (see {@code cobol/copybooks/CRSLINK.cpy}):
 *
 * @param outcome          2-char outcome code (EN, WL, AE, AW, NP, NF,
 *                         CL, DR, DW, ND, AC, BRT, ER)
 * @param waitPosition     1-based FIFO position among live waitlist
 *                         rows, 0 when not waitlisted (for DW, the
 *                         position held at drop time)
 * @param promotedCount    learners promoted by the promotion scan
 * @param skippedCount     ineligible waitlisters skipped (positions
 *                         preserved, SKIP_COUNT incremented in Db2)
 * @param promotedLearners promoted learner IDs in promotion order
 *                         (PROMOTED-LEARNER / PRO-30, up to 10)
 * @param sqlCode          last Db2 SQLCODE (0 = ok)
 * @param message          human-readable detail from CRSENAL
 * @param txnResult        'C' committable / 'R' rolled back
 * @param httpStatus       HTTP status of the REST response (200 for
 *                         every business outcome)
 */
public record CrsEnrollmentResult(
        String outcome,
        int waitPosition,
        int promotedCount,
        int skippedCount,
        List<String> promotedLearners,
        int sqlCode,
        String message,
        String txnResult,
        int httpStatus) {

    public CrsEnrollmentResult {
        promotedLearners = promotedLearners == null ? List.of() : List.copyOf(promotedLearners);
        message = message == null ? "" : message;
        txnResult = txnResult == null ? "" : txnResult;
    }

    /** Parsed outcome enum, or {@code null} if the code is unknown. */
    public CrsOutcome outcomeEnum() {
        return CrsOutcome.fromCode(outcome);
    }

    /** True when CRSENAL rolled back and the caller may retry (BRT). */
    public boolean isRetryable() {
        CrsOutcome o = outcomeEnum();
        return o != null && o.isRetryable();
    }

    /** True for EN (enrolled/reactivated) and DR/DW (dropped). */
    public boolean isSuccess() {
        return "EN".equals(outcome) || "DR".equals(outcome) || "DW".equals(outcome);
    }

    @Override
    public String toString() {
        return "CrsEnrollmentResult[outcome=" + outcome
                + ", waitPosition=" + waitPosition
                + ", promoted=" + promotedLearners
                + ", skipped=" + skippedCount
                + ", sqlCode=" + sqlCode
                + ", txn=" + txnResult
                + ", http=" + httpStatus
                + ", message=" + message + "]";
    }
}
