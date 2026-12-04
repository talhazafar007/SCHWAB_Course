package com.ibm.crs.client.model;

/** Learner DTO (OpenAPI {@code Learner} schema). STATUS 'A' = active. */
public record Learner(
        String learnerId,
        String fullName,
        String email,
        String status) {

    public boolean isActive() {
        return "A".equals(status);
    }
}
