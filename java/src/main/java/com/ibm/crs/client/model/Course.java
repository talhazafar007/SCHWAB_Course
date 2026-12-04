package com.ibm.crs.client.model;

import java.util.List;

/**
 * Course DTO (OpenAPI {@code Course} schema).
 * {@code availableSeats = capacity - enrolledCount}.
 */
public record Course(
        String courseId,
        String title,
        String description,
        int capacity,
        int enrolledCount,
        int availableSeats,
        String status,
        String instructor,
        List<String> prerequisites) {

    public Course {
        prerequisites = prerequisites == null ? List.of() : List.copyOf(prerequisites);
        description = description == null ? "" : description;
        instructor = instructor == null ? "" : instructor;
    }

    public boolean isOpen() {
        return "O".equals(status);
    }
}
