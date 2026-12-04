package com.ibm.crs.client;

import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Business outcome codes returned by CRSENAL through the REST API.
 * Every business outcome is returned with HTTP 200; the code in the
 * response body (not the HTTP status) is the result. See
 * {@code cobol/copybooks/CRSLINK.cpy} and {@code DESIGN.md}.
 */
public enum CrsOutcome {
    EN("Enrolled (including reactivation of a dropped enrollment)"),
    WL("Waitlisted (new live waitlist row)"),
    AE("Already enrolled (no new row)"),
    AW("Already waitlisted (no new row)"),
    NP("Prerequisite not met"),
    NF("Learner or course not found"),
    CL("Course closed or learner inactive"),
    DR("Dropped (active enrollment dropped)"),
    DW("Dropped from waitlist (live waitlist row cancelled)"),
    ND("Not dropped (already dropped / no enrollment)"),
    AC("Course already completed"),
    BRT("Blocked - retry transaction (SQLCODE -911/-913 after 3 attempts)"),
    ER("Unexpected error");

    private final String description;
    private static final Map<String, CrsOutcome> BY_CODE = new ConcurrentHashMap<>();

    static {
        for (CrsOutcome o : values()) {
            BY_CODE.put(o.name(), o);
        }
    }

    CrsOutcome(String description) {
        this.description = description;
    }

    public String description() {
        return description;
    }

    /** Returns the outcome for a code, or {@code null} if unknown. */
    public static CrsOutcome fromCode(String code) {
        if (code == null) {
            return null;
        }
        return BY_CODE.get(code.trim().toUpperCase());
    }

    /** True for BRT, the only outcome the client retries automatically. */
    public boolean isRetryable() {
        return this == BRT;
    }
}
