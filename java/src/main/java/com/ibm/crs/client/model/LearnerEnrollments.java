package com.ibm.crs.client.model;

import java.util.List;

/**
 * Response of {@code GET /learners/{learnerId}/enrollments}:
 * retained enrollment history plus live waitlist entries in FIFO
 * order ({@code waitPosition} is 1-based among live rows).
 */
public record LearnerEnrollments(
        Learner learner,
        List<Enrollment> enrollments,
        List<WaitlistEntry> waitlist) {

    public LearnerEnrollments {
        enrollments = enrollments == null ? List.of() : List.copyOf(enrollments);
        waitlist = waitlist == null ? List.of() : List.copyOf(waitlist);
    }

    /** One live (STATUS='W') waitlist entry. */
    public record WaitlistEntry(
            String courseId,
            String title,
            long waitSeq,
            int waitPosition,
            int skipCount,
            String lastSkipTs,
            String lastSkipReason) {
    }
}
