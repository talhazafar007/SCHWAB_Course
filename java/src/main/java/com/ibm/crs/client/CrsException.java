package com.ibm.crs.client;

/**
 * Thrown for transport/HTTP failures (non-200 HTTP status, connection
 * errors, malformed responses). Business outcomes (EN, WL, AE, ...)
 * are never thrown - they are returned as {@link CrsEnrollmentResult}
 * because the REST API returns HTTP 200 for all of them.
 */
public class CrsException extends RuntimeException {

    private final int httpStatus;

    public CrsException(String message, int httpStatus) {
        super(message);
        this.httpStatus = httpStatus;
    }

    public CrsException(String message, int httpStatus, Throwable cause) {
        super(message, cause);
        this.httpStatus = httpStatus;
    }

    /** HTTP status, or 0 for a transport failure with no response. */
    public int httpStatus() {
        return httpStatus;
    }
}
