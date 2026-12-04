package com.ibm.crs.client;

import com.ibm.crs.client.internal.Json;
import com.ibm.crs.client.model.Course;
import com.ibm.crs.client.model.Enrollment;
import com.ibm.crs.client.model.Learner;
import com.ibm.crs.client.model.LearnerEnrollments;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

/**
 * Dependency-free Java 17 client for the CRS z/OS Connect REST API
 * (see {@code zosconnect/openapi.yaml}). Uses only the JDK
 * {@link java.net.http.HttpClient}.
 *
 * <p>Endpoints:
 * <pre>
 *   GET    /crs/v1/courses
 *   GET    /crs/v1/courses/{courseId}
 *   GET    /crs/v1/learners/{learnerId}
 *   GET    /crs/v1/learners/{learnerId}/enrollments
 *   POST   /crs/v1/learners/{learnerId}/enrollments/{courseId}   (enroll)
 *   DELETE /crs/v1/learners/{learnerId}/enrollments/{courseId}   (drop)
 * </pre>
 *
 * <p>Business outcomes always arrive as HTTP 200 with the outcome
 * code in the body; this client returns them as
 * {@link CrsEnrollmentResult} and never throws for them. Only
 * transport/HTTP failures throw {@link CrsException}.
 *
 * <p>Retry: enroll/drop are retried (up to {@code maxRetries}
 * attempts, linear backoff) only when the body outcome is {@code BRT}
 * (CRSENAL rolled back after SQLCODE -911/-913). After a lost reply or
 * HTTP 502/503/504 the change may already be saved, so enroll/drop
 * throw instead of retrying. GETs retry on those failures. After the
 * last attempt the BRT result is returned, not thrown.
 *
 * <p>IDs are validated before any HTTP call: learner IDs are 10
 * characters and course IDs 8 characters, uppercase letters/digits
 * (e.g. {@code L000000001}, {@code C0000001}).
 */
public class CrsClient {

    private static final Pattern LEARNER_ID_PATTERN = Pattern.compile("[A-Z0-9]{10}");
    private static final Pattern COURSE_ID_PATTERN = Pattern.compile("[A-Z0-9]{8}");
    private static final int DEFAULT_MAX_RETRIES = 3;
    private static final long DEFAULT_RETRY_DELAY_MS = 100L;

    private final String baseUrl;
    private final HttpClient http;
    private final int maxRetries;
    private final long retryDelayMs;
    private final Duration requestTimeout;

    /** Creates a client with 3 retries and a 30s request timeout. */
    public CrsClient(String baseUrl) {
        this(baseUrl, DEFAULT_MAX_RETRIES, DEFAULT_RETRY_DELAY_MS, Duration.ofSeconds(30));
    }

    /** Creates a client with explicit retry/timeout settings (tests). */
    public CrsClient(String baseUrl, int maxRetries, long retryDelayMs, Duration requestTimeout) {
        if (baseUrl == null || baseUrl.isBlank()) {
            throw new IllegalArgumentException("baseUrl must not be blank");
        }
        this.baseUrl = baseUrl.endsWith("/")
                ? baseUrl.substring(0, baseUrl.length() - 1) : baseUrl;
        this.http = HttpClient.newBuilder()
                .connectTimeout(Duration.ofSeconds(10))
                .build();
        if (maxRetries < 1) {
            throw new IllegalArgumentException("maxRetries must be >= 1");
        }
        this.maxRetries = maxRetries;
        this.retryDelayMs = retryDelayMs;
        this.requestTimeout = requestTimeout;
    }

    // ------------------------------------------------------------------
    // ID validation (no HTTP call is made for invalid IDs)
    // ------------------------------------------------------------------

    public static String validateLearnerId(String learnerId) {
        if (learnerId == null || learnerId.isBlank()) {
            throw new IllegalArgumentException("learnerId must not be blank");
        }
        String id = learnerId.trim().toUpperCase();
        if (!LEARNER_ID_PATTERN.matcher(id).matches()) {
            throw new IllegalArgumentException(
                    "learnerId must be 10 characters A-Z/0-9, got: " + learnerId);
        }
        return id;
    }

    public static String validateCourseId(String courseId) {
        if (courseId == null || courseId.isBlank()) {
            throw new IllegalArgumentException("courseId must not be blank");
        }
        String id = courseId.trim().toUpperCase();
        if (!COURSE_ID_PATTERN.matcher(id).matches()) {
            throw new IllegalArgumentException(
                    "courseId must be 8 characters A-Z/0-9, got: " + courseId);
        }
        return id;
    }

    // ------------------------------------------------------------------
    // API operations
    // ------------------------------------------------------------------

    public List<Course> listCourses() {
        HttpResponse<String> resp = sendWithRetry("GET", "/crs/v1/courses", false);
        Map<String, Object> body = parseBody(resp);
        List<Course> out = new ArrayList<>();
        for (Object o : Json.asArray(body.get("courses"))) {
            out.add(toCourse(Json.asObject(o)));
        }
        return List.copyOf(out);
    }

    public Course getCourse(String courseId) {
        String id = validateCourseId(courseId);
        HttpResponse<String> resp = sendWithRetry("GET", "/crs/v1/courses/" + id, false);
        return toCourse(Json.asObject(parseBody(resp).get("course")));
    }

    public Learner getLearner(String learnerId) {
        String id = validateLearnerId(learnerId);
        HttpResponse<String> resp = sendWithRetry("GET", "/crs/v1/learners/" + id, false);
        return toLearner(Json.asObject(parseBody(resp).get("learner")));
    }

    public LearnerEnrollments getLearnerEnrollments(String learnerId) {
        String id = validateLearnerId(learnerId);
        HttpResponse<String> resp =
                sendWithRetry("GET", "/crs/v1/learners/" + id + "/enrollments", false);
        Map<String, Object> body = parseBody(resp);
        Learner learner = toLearner(Json.asObject(body.get("learner")));
        List<Enrollment> enrollments = new ArrayList<>();
        for (Object o : Json.asArray(body.get("enrollments"))) {
            Map<String, Object> e = Json.asObject(o);
            enrollments.add(new Enrollment(
                    Json.stringField(e, "courseId"),
                    Json.stringField(e, "title"),
                    Json.stringField(e, "status"),
                    Json.stringField(e, "source"),
                    Json.stringField(e, "enrolledTs"),
                    Json.stringField(e, "droppedTs"),
                    Json.stringField(e, "promotedTs")));
        }
        List<LearnerEnrollments.WaitlistEntry> waitlist = new ArrayList<>();
        for (Object o : Json.asArray(body.get("waitlist"))) {
            Map<String, Object> w = Json.asObject(o);
            waitlist.add(new LearnerEnrollments.WaitlistEntry(
                    Json.stringField(w, "courseId"),
                    Json.stringField(w, "title"),
                    Json.longField(w, "waitSeq"),
                    Json.intField(w, "waitPosition"),
                    Json.intField(w, "skipCount"),
                    Json.stringField(w, "lastSkipTs"),
                    Json.stringField(w, "lastSkipReason")));
        }
        return new LearnerEnrollments(learner, enrollments, waitlist);
    }

    /** Enrolls a learner (Action E). All business outcomes are returned. */
    public CrsEnrollmentResult enroll(String learnerId, String courseId) {
        String lrn = validateLearnerId(learnerId);
        String crs = validateCourseId(courseId);
        HttpResponse<String> resp =
                sendWithRetry("POST", "/crs/v1/learners/" + lrn + "/enrollments/" + crs, true);
        return toResult(resp);
    }

    /** Drops a learner (Action D). All business outcomes are returned. */
    public CrsEnrollmentResult drop(String learnerId, String courseId) {
        String lrn = validateLearnerId(learnerId);
        String crs = validateCourseId(courseId);
        HttpResponse<String> resp =
                sendWithRetry("DELETE", "/crs/v1/learners/" + lrn + "/enrollments/" + crs, true);
        return toResult(resp);
    }

    // ------------------------------------------------------------------
    // HTTP + retry
    // ------------------------------------------------------------------

    private HttpResponse<String> sendWithRetry(String method, String path, boolean retryOnBrt) {
        URI uri = URI.create(baseUrl + path);
        boolean safeToResend = "GET".equals(method);
        CrsException lastError = null;
        for (int attempt = 1; attempt <= maxRetries; attempt++) {
            HttpRequest.Builder b = HttpRequest.newBuilder(uri)
                    .timeout(requestTimeout)
                    .header("Accept", "application/json");
            switch (method) {
                case "GET" -> b.GET();
                case "POST" -> b.POST(HttpRequest.BodyPublishers.noBody());
                case "DELETE" -> b.DELETE();
                default -> throw new IllegalArgumentException("Unsupported method: " + method);
            }
            HttpResponse<String> resp;
            try {
                resp = http.send(b.build(), HttpResponse.BodyHandlers.ofString());
            } catch (IOException | InterruptedException e) {
                if (e instanceof InterruptedException) {
                    Thread.currentThread().interrupt();
                }
                lastError = new CrsException("Transport error on " + method + " " + path + ": " + e, 0, e);
                if (safeToResend && attempt < maxRetries) {
                    sleep(attempt);
                    continue;
                }
                throw lastError;
            }
            int status = resp.statusCode();
            if (status == 502 || status == 503 || status == 504) {
                lastError = new CrsException(
                        "Transient HTTP " + status + " on " + method + " " + path, status);
                if (safeToResend && attempt < maxRetries) {
                    sleep(attempt);
                    continue;
                }
                throw lastError;
            }
            if (status < 200 || status >= 300) {
                throw new CrsException(
                        "HTTP " + status + " on " + method + " " + path + ": " + resp.body(),
                        status);
            }
            // Business outcome in the body: retry only on BRT.
            if (retryOnBrt && attempt < maxRetries && isBrtBody(resp.body())) {
                sleep(attempt);
                continue;
            }
            return resp;
        }
        throw lastError != null ? lastError
                : new CrsException("Request failed: " + method + " " + path, 0);
    }

    private static boolean isBrtBody(String body) {
        if (body == null || body.isBlank()) {
            return false;
        }
        try {
            Object parsed = Json.parse(body);
            if (parsed instanceof Map<?, ?> map) {
                Object outcome = map.get("outcome");
                return "BRT".equals(outcome == null ? null : outcome.toString());
            }
        } catch (IllegalArgumentException ignored) {
            // Fall through to substring check for robustness.
        }
        return body.contains("\"BRT\"");
    }

    private void sleep(int attempt) {
        try {
            Thread.sleep(retryDelayMs * attempt);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new CrsException("Interrupted during retry backoff", 0, e);
        }
    }

    // ------------------------------------------------------------------
    // Mapping (OpenAPI schemas -> Java models)
    // ------------------------------------------------------------------

    private Map<String, Object> parseBody(HttpResponse<String> resp) {
        try {
            return Json.asObject(Json.parse(resp.body()));
        } catch (IllegalArgumentException e) {
            throw new CrsException("Malformed JSON response: " + e.getMessage(), resp.statusCode(), e);
        }
    }

    private CrsEnrollmentResult toResult(HttpResponse<String> resp) {
        Map<String, Object> body = parseBody(resp);
        if (body.get("outcome") == null) {
            throw new CrsException("Reply has no outcome", resp.statusCode());
        }
        List<String> promoted = Json.stringArrayField(body, "promotedLearners");
        // Also accept the nested promoted object form if the server sends it.
        if (promoted.isEmpty() && body.get("promoted") instanceof List<?> list) {
            for (Object o : list) {
                if (o instanceof Map<?, ?> m) {
                    Object id = m.get("learnerId");
                    if (id != null) {
                        promoted.add(id.toString());
                    }
                } else if (o != null) {
                    promoted.add(o.toString());
                }
            }
        }
        return new CrsEnrollmentResult(
                Json.stringField(body, "outcome"),
                Json.intField(body, "waitPosition"),
                Json.intField(body, "promotedCount"),
                Json.intField(body, "skippedCount"),
                promoted,
                Json.intField(body, "sqlCode"),
                Json.stringField(body, "message"),
                Json.stringField(body, "txnResult"),
                resp.statusCode());
    }

    private Course toCourse(Map<String, Object> c) {
        return new Course(
                Json.stringField(c, "courseId"),
                Json.stringField(c, "title"),
                Json.stringField(c, "description"),
                Json.intField(c, "capacity"),
                Json.intField(c, "enrolledCount"),
                Json.intField(c, "availableSeats"),
                Json.stringField(c, "status"),
                Json.stringField(c, "instructor"),
                Json.stringArrayField(c, "prerequisites"));
    }

    private Learner toLearner(Map<String, Object> l) {
        return new Learner(
                Json.stringField(l, "learnerId"),
                Json.stringField(l, "fullName"),
                Json.stringField(l, "email"),
                Json.stringField(l, "status"));
    }
}
