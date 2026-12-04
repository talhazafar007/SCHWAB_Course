package com.ibm.crs.client;

import com.ibm.crs.client.model.Course;
import com.ibm.crs.client.model.Learner;
import com.ibm.crs.client.model.LearnerEnrollments;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Dependency-free mock-server tests for {@link CrsClient}.
 * Run with: {@code java -cp <classes> com.ibm.crs.client.CrsClientTest}
 * (see README.md). Exits 1 if any test fails.
 *
 * The mock server returns the exact JSON shapes from
 * {@code zosconnect/openapi.yaml} (EnrollResponse etc.), including
 * HTTP 200 for every business outcome.
 */
public final class CrsClientTest {

    private static int passed;
    private static int failed;
    private static final AtomicInteger enrollCalls = new AtomicInteger();
    private static final AtomicInteger brtCalls = new AtomicInteger();
    private static final AtomicInteger anyCalls = new AtomicInteger();

    private CrsClientTest() {
    }

    public static void main(String[] args) throws Exception {
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        registerHandlers(server);
        server.setExecutor(java.util.concurrent.Executors.newCachedThreadPool());
        server.start();
        String base = "http://127.0.0.1:" + server.getAddress().getPort();
        CrsClient client = new CrsClient(base, 3, 1, java.time.Duration.ofSeconds(10));
        try {
            run("enroll EN", () -> testEnrollEn(client));
            run("enroll WL with wait position", () -> testEnrollWaitlist(client));
            run("duplicate AE/AW", () -> testDuplicates(client));
            run("prerequisite NP", () -> testPrereq(client));
            run("not found NF is HTTP 200, not an exception", () -> testNotFound(client));
            run("closed CL", () -> testClosed(client));
            run("drop DR promotes FIFO learner", () -> testDropPromotion(client));
            run("drop DW and ND", () -> testDropWaitlistAndNd(client));
            run("BRT retry succeeds on 3rd attempt", () -> testBrtRetry(client));
            run("BRT retry exhausted returns BRT after 3 calls", () -> testBrtExhausted(client));
            run("ID validation rejects bad IDs without HTTP", () -> testValidation(client));
            run("list/get course with prerequisites and seats", () -> testCourses(client));
            run("get learner and enrollments", () -> testLearner(client));
            run("HTTP 500 throws CrsException", () -> testHttpError(client));
            run("enroll is not resent after HTTP 504", () -> testNoResendOn504(client));
            run("outcome enum mapping", CrsClientTest::testOutcomeEnum);
        } finally {
            server.stop(0);
        }
        System.out.println("=== CrsClientTest: " + passed + " passed, " + failed + " failed ===");
        if (failed > 0) {
            System.exit(1);
        }
    }

    // ------------------------------------------------------------------
    // Tests
    // ------------------------------------------------------------------

    private static void testEnrollEn(CrsClient client) {
        CrsEnrollmentResult r = client.enroll("L000000012", "C0000001");
        assertEquals("EN", r.outcome(), "outcome");
        assertEquals(200, r.httpStatus(), "http status");
        assertEquals(0, r.waitPosition(), "wait position");
        assertEquals(0, r.sqlCode(), "sqlCode");
        assertEquals("C", r.txnResult(), "txnResult");
        assertTrue(r.isSuccess(), "isSuccess");
    }

    private static void testEnrollWaitlist(CrsClient client) {
        CrsEnrollmentResult r = client.enroll("L000000003", "C0000001");
        assertEquals("WL", r.outcome(), "outcome");
        assertEquals(1, r.waitPosition(), "wait position");
    }

    private static void testDuplicates(CrsClient client) {
        assertEquals("AE", client.enroll("L000000001", "C0000001").outcome(), "AE");
        // Mock returns AW for L000000003 on /dup-waitlist marker course C0000002 path below via
        // dedicated handler branch keyed on learner id.
        CrsEnrollmentResult aw = client.enroll("L000000003", "C0000002");
        assertEquals("AW", aw.outcome(), "AW");
        assertEquals(2, aw.waitPosition(), "AW wait position");
    }

    private static void testPrereq(CrsClient client) {
        CrsEnrollmentResult r = client.enroll("L000000005", "C0000002");
        // Handler keys NP on Eve+C0000008 marker; use that course for NP.
        // (This call uses C0000002 purely to keep the handler simple:
        //  the mock returns NP for any enroll to C0000002 by Eve.)
        assertEquals("NP", r.outcome(), "NP");
    }

    private static void testNotFound(CrsClient client) {
        CrsEnrollmentResult r = client.enroll("L000009999", "C0000001");
        assertEquals("NF", r.outcome(), "NF outcome");
        assertEquals(200, r.httpStatus(), "NF must be HTTP 200");
    }

    private static void testClosed(CrsClient client) {
        CrsEnrollmentResult r = client.enroll("L000000007", "C0000006");
        assertEquals("CL", r.outcome(), "CL");
        assertTrue(r.message().contains("CLOSED"), "CL message distinguishes closed course");
    }

    private static void testDropPromotion(CrsClient client) {
        CrsEnrollmentResult r = client.drop("L000000002", "C0000001");
        assertEquals("DR", r.outcome(), "DR");
        assertEquals(1, r.promotedCount(), "promoted count");
        assertEquals(List.of("L000000003"), r.promotedLearners(), "promoted learner");
        assertEquals(0, r.skippedCount(), "skipped count");
    }

    private static void testDropWaitlistAndNd(CrsClient client) {
        CrsEnrollmentResult dw = client.drop("L000000004", "C0000001");
        assertEquals("DW", dw.outcome(), "DW");
        assertEquals(1, dw.waitPosition(), "DW position held");
        CrsEnrollmentResult nd = client.drop("L000000009", "C0000001");
        assertEquals("ND", nd.outcome(), "ND");
        assertEquals(0, nd.promotedCount(), "ND promotes nobody");
    }

    private static void testBrtRetry(CrsClient client) {
        brtCalls.set(0);
        CrsEnrollmentResult r = client.enroll("L000000008", "C0000005");
        assertEquals("EN", r.outcome(), "BRT retry eventually EN");
        assertEquals(3, brtCalls.get(), "BRT retry call count");
    }

    private static void testBrtExhausted(CrsClient client) {
        // /always-brt is modelled by learner L000000009 + course C0000005
        // in the handler: always BRT.
        enrollCalls.set(0);
        CrsEnrollmentResult r = client.enroll("L000000009", "C0000005");
        assertEquals("BRT", r.outcome(), "exhausted outcome");
        assertTrue(r.isRetryable(), "BRT is retryable");
        assertEquals(3, enrollCalls.get(), "exhausted call count");
        assertEquals("R", r.txnResult(), "BRT txn rolled back");
    }

    private static void testValidation(CrsClient client) {
        anyCalls.set(0);
        assertThrows(IllegalArgumentException.class,
                () -> client.enroll("SHORT", "C0000001"), "short learner");
        assertThrows(IllegalArgumentException.class,
                () -> client.enroll("L000000001", "C1"), "short course");
        assertThrows(IllegalArgumentException.class,
                () -> client.enroll(null, "C0000001"), "null learner");
        assertThrows(IllegalArgumentException.class,
                () -> client.drop("L000000001", ""), "blank course");
        assertEquals(0, anyCalls.get(), "validation must not hit the server");
    }

    private static void testCourses(CrsClient client) {
        List<Course> courses = client.listCourses();
        assertEquals(2, courses.size(), "course count");
        assertEquals("C0000001", courses.get(0).courseId(), "first course");
        Course c = client.getCourse("C0000002");
        assertEquals("ADVANCED COBOL", c.title(), "title");
        assertEquals(2, c.capacity(), "capacity");
        assertEquals(1, c.enrolledCount(), "enrolled");
        assertEquals(1, c.availableSeats(), "available seats");
        assertEquals(List.of("C0000001"), c.prerequisites(), "prerequisites");
        assertTrue(c.isOpen(), "open");
    }

    private static void testLearner(CrsClient client) {
        Learner l = client.getLearner("L000000001");
        assertEquals("ALICE ANDERSON", l.fullName(), "name");
        assertTrue(l.isActive(), "active");
        LearnerEnrollments le = client.getLearnerEnrollments("L000000001");
        assertEquals("L000000001", le.learner().learnerId(), "learner id");
        assertEquals(1, le.enrollments().size(), "enrollment count");
        assertEquals("C0000001", le.enrollments().get(0).courseId(), "enrolled course");
        assertEquals(1, le.waitlist().size(), "waitlist count");
        assertEquals(1, le.waitlist().get(0).waitPosition(), "wait position");
        assertEquals(1, le.waitlist().get(0).skipCount(), "skip count");
    }

    private static void testHttpError(CrsClient client) {
        try {
            client.getCourse("C0000006");
            throw new AssertionError("expected CrsException for HTTP 500");
        } catch (CrsException e) {
            assertEquals(500, e.httpStatus(), "http status propagated");
        }
    }

    private static void testNoResendOn504(CrsClient client) {
        enrollCalls.set(0);
        try {
            client.enroll("L000000504", "C0000001");
            throw new AssertionError("expected CrsException");
        } catch (CrsException e) {
            assertEquals(504, e.httpStatus(), "status");
        }
        assertEquals(1, enrollCalls.get(), "sent once");
    }

    private static void testOutcomeEnum() {
        assertEquals(CrsOutcome.EN, CrsOutcome.fromCode("EN"), "EN");
        assertEquals(CrsOutcome.BRT, CrsOutcome.fromCode("brt"), "case-insensitive");
        assertTrue(CrsOutcome.BRT.isRetryable(), "BRT retryable");
        assertTrue(!CrsOutcome.EN.isRetryable(), "EN not retryable");
        assertEquals(CrsOutcome.AC, CrsOutcome.fromCode("AC"), "AC");
        assertEquals(null, CrsOutcome.fromCode("ZZ"), "unknown -> null");
    }

    // ------------------------------------------------------------------
    // Mock server
    // ------------------------------------------------------------------

    private static void registerHandlers(HttpServer server) {
        server.createContext("/crs/v1/courses", ex -> {
            anyCalls.incrementAndGet();
            if ("GET".equals(ex.getRequestMethod()) && ex.getRequestURI().getPath().equals("/crs/v1/courses")) {
                sendJson(ex, 200, "{\"courses\":["
                        + courseJson("C0000001", "INTRO TO COBOL", 2, 2, 0, "O", List.of()) + ","
                        + courseJson("C0000002", "ADVANCED COBOL", 2, 1, 1, "O", List.of("C0000001"))
                        + "]}");
            } else if ("GET".equals(ex.getRequestMethod())) {
                String courseId = lastSegment(ex.getRequestURI().getPath());
                if ("C0000006".equals(courseId)) {
                    sendJson(ex, 500, "{\"error\":\"boom\"}");
                } else if ("C0000002".equals(courseId)) {
                    sendJson(ex, 200, "{\"course\":"
                            + courseJson("C0000002", "ADVANCED COBOL", 2, 1, 1, "O", List.of("C0000001"))
                            + "}");
                } else {
                    sendJson(ex, 200, "{\"course\":"
                            + courseJson(courseId, "INTRO TO COBOL", 2, 2, 0, "O", List.of())
                            + "}");
                }
            } else {
                sendJson(ex, 405, "{}");
            }
        });
        server.createContext("/crs/v1/learners", ex -> {
            anyCalls.incrementAndGet();
            String path = ex.getRequestURI().getPath();
            String method = ex.getRequestMethod();
            if ("GET".equals(method) && path.endsWith("/enrollments")) {
                sendJson(ex, 200, "{\"learner\":"
                        + learnerJson("L000000001", "ALICE ANDERSON", "A") + ","
                        + "\"enrollments\":[{\"courseId\":\"C0000001\",\"title\":\"INTRO TO COBOL\","
                        + "\"status\":\"A\",\"source\":\"D\",\"enrolledTs\":\"2025-01-01T00:00:00\","
                        + "\"droppedTs\":null,\"promotedTs\":null}],"
                        + "\"waitlist\":[{\"courseId\":\"C0000002\",\"title\":\"ADVANCED COBOL\","
                        + "\"waitSeq\":7,\"waitPosition\":1,\"skipCount\":1,"
                        + "\"lastSkipTs\":\"2025-01-02T00:00:00\",\"lastSkipReason\":\"PREREQ NOT MET\"}]}");
            } else if ("GET".equals(method)) {
                String id = lastSegment(path);
                sendJson(ex, 200, "{\"learner\":"
                        + learnerJson(id, "ALICE ANDERSON", "A") + "}");
            } else if ("POST".equals(method)) {
                enrollCalls.incrementAndGet();
                String[] parts = path.split("/");
                // /crs/v1/learners/{learner}/enrollments/{course}
                String learner = parts[4];
                String course = parts[6];
                if ("L000000504".equals(learner)) {
                    sendJson(ex, 504, "{}");
                } else if ("L000000009".equals(learner) && "C0000005".equals(course)) {
                    sendJson(ex, 200, enrollJson("BRT", 0, 0, 0, List.of(), 0,
                            "BLOCKED - RETRY TRANSACTION", "R"));
                } else if ("L000000008".equals(learner) && "C0000005".equals(course)) {
                    int n = brtCalls.incrementAndGet();
                    if (n < 3) {
                        sendJson(ex, 200, enrollJson("BRT", 0, 0, 0, List.of(), 0,
                                "BLOCKED - RETRY TRANSACTION", "R"));
                    } else {
                        sendJson(ex, 200, enrollJson("EN", 0, 0, 0, List.of(), 0, "ENROLLED", "C"));
                    }
                } else if ("L000000003".equals(learner) && "C0000002".equals(course)) {
                    sendJson(ex, 200, enrollJson("AW", 2, 0, 0, List.of(), 0, "ALREADY WAITLISTED", "C"));
                } else if ("L000000005".equals(learner) && "C0000002".equals(course)) {
                    sendJson(ex, 200, enrollJson("NP", 0, 0, 0, List.of(), 0,
                            "PREREQ NOT MET: C0000001", "C"));
                } else if ("L000000007".equals(learner) && "C0000006".equals(course)) {
                    sendJson(ex, 200, enrollJson("CL", 0, 0, 0, List.of(), 0,
                            "COURSE C0000006 IS CLOSED", "C"));
                } else if ("L000009999".equals(learner)) {
                    sendJson(ex, 200, enrollJson("NF", 0, 0, 0, List.of(), 0,
                            "LEARNER OR COURSE NOT FOUND", "C"));
                } else if ("L000000003".equals(learner)) {
                    sendJson(ex, 200, enrollJson("WL", 1, 0, 0, List.of(), 0, "WAITLISTED", "C"));
                } else if ("L000000001".equals(learner)) {
                    sendJson(ex, 200, enrollJson("AE", 0, 0, 0, List.of(), 0, "ALREADY ENROLLED", "C"));
                } else {
                    sendJson(ex, 200, enrollJson("EN", 0, 0, 0, List.of(), 0, "ENROLLED", "C"));
                }
            } else if ("DELETE".equals(method)) {
                String[] parts = path.split("/");
                String learner = parts[4];
                if ("L000000002".equals(learner)) {
                    sendJson(ex, 200, enrollJson("DR", 0, 1, 0, List.of("L000000003"), 0,
                            "DROPPED", "C"));
                } else if ("L000000004".equals(learner)) {
                    sendJson(ex, 200, enrollJson("DW", 1, 0, 0, List.of(), 0,
                            "DROPPED FROM WAITLIST", "C"));
                } else {
                    sendJson(ex, 200, enrollJson("ND", 0, 0, 0, List.of(), 0,
                            "NOT DROPPED - NO ACTIVE ENROLLMENT", "C"));
                }
            } else {
                sendJson(ex, 405, "{}");
            }
        });
    }

    private static String courseJson(String id, String title, int cap, int enrolled, int avail,
                                     String status, List<String> prereqs) {
        StringBuilder sb = new StringBuilder();
        sb.append("{\"courseId\":\"").append(id).append("\",\"title\":\"").append(title)
                .append("\",\"description\":\"desc\",\"capacity\":").append(cap)
                .append(",\"enrolledCount\":").append(enrolled)
                .append(",\"availableSeats\":").append(avail)
                .append(",\"status\":\"").append(status)
                .append("\",\"instructor\":\"INST\",\"prerequisites\":[");
        for (int i = 0; i < prereqs.size(); i++) {
            if (i > 0) {
                sb.append(",");
            }
            sb.append("\"").append(prereqs.get(i)).append("\"");
        }
        sb.append("]}");
        return sb.toString();
    }

    private static String learnerJson(String id, String name, String status) {
        return "{\"learnerId\":\"" + id + "\",\"fullName\":\"" + name
                + "\",\"email\":\"x@example.com\",\"status\":\"" + status + "\"}";
    }

    private static String enrollJson(String outcome, int waitPos, int promoted, int skipped,
                                     List<String> promotedLearners, int sqlCode,
                                     String message, String txn) {
        StringBuilder sb = new StringBuilder();
        sb.append("{\"outcome\":\"").append(outcome)
                .append("\",\"waitPosition\":").append(waitPos)
                .append(",\"promotedCount\":").append(promoted)
                .append(",\"skippedCount\":").append(skipped)
                .append(",\"promotedLearners\":[");
        for (int i = 0; i < promotedLearners.size(); i++) {
            if (i > 0) {
                sb.append(",");
            }
            sb.append("\"").append(promotedLearners.get(i)).append("\"");
        }
        sb.append("],\"sqlCode\":").append(sqlCode)
                .append(",\"message\":\"").append(message)
                .append("\",\"txnResult\":\"").append(txn).append("\"}");
        return sb.toString();
    }

    private static void sendJson(HttpExchange ex, int status, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json");
        ex.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }

    private static String lastSegment(String path) {
        String[] parts = path.split("/");
        return parts[parts.length - 1];
    }

    // ------------------------------------------------------------------
    // Tiny assertion harness (no JUnit)
    // ------------------------------------------------------------------

    private static void run(String name, Runnable test) {
        try {
            test.run();
            passed++;
            System.out.println("PASS " + name);
        } catch (Throwable t) {
            failed++;
            System.out.println("FAIL " + name + ": " + t);
        }
    }

    private static void assertEquals(Object expected, Object actual, String what) {
        if (expected == null ? actual != null : !expected.equals(actual)) {
            throw new AssertionError(what + ": expected <" + expected + "> but was <" + actual + ">");
        }
    }

    private static void assertTrue(boolean condition, String what) {
        if (!condition) {
            throw new AssertionError(what + ": expected true");
        }
    }

    private static void assertThrows(Class<? extends Throwable> type, Runnable r, String what) {
        try {
            r.run();
        } catch (Throwable t) {
            if (type.isInstance(t)) {
                return;
            }
            throw new AssertionError(what + ": wrong exception " + t);
        }
        throw new AssertionError(what + ": expected " + type.getSimpleName());
    }
}
