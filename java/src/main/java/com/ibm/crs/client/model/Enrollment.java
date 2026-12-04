package com.ibm.crs.client.model;

/**
 * One enrollment row from {@code GET /learners/{id}/enrollments}.
 * STATUS 'A' = active, 'D' = dropped (retained). SOURCE 'D' = direct,
 * 'W' = waitlist-promoted.
 */
public record Enrollment(
        String courseId,
        String title,
        String status,
        String source,
        String enrolledTs,
        String droppedTs,
        String promotedTs) {

    public boolean isActive() {
        return "A".equals(status);
    }
}
