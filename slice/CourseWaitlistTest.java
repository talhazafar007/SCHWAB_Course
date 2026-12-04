import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

/**
 * Focused automated tests for CourseWaitlistService.
 * Maps 1:1 to the assessment Acceptance Criteria (see slice/DESIGN.md):
 *  T1  Criterion 1 — enroll succeeds with capacity + prerequisite met
 *  T2  Criterion 1 — prerequisite failure -> NP, no record created
 *  T3  Criterion 2 — full course -> WL once (positions 1, 2)
 *  T4  Criterion 2 — duplicates -> AE / AW, no duplicate records
 *  T5  Criterion 3 — drop promotes earliest eligible (FIFO head)
 *  T6  Criterion 4 — ineligible front skipped, retained, skip counted
 *  T7  Criterion 4 — queue exhausted -> seat stays free, skips accumulate
 *  T8  Criterion 5 — invalid drop -> ND, repeated drop -> ND, counts intact
 *  T9  Criterion 5 — drop from waitlist -> DW; re-enroll after drop -> EN
 *  T10 Criterion 5 — inactive learner -> CL, never promoted
 *  T11 Criterion 6 — concurrency: 20 threads, capacity never exceeded
 *  T12 Criterion 6 — concurrency: same learner enrolled by 10 threads once
 *
 *  T13 Criterion 3 — newcomer never jumps an eligible waiter
 *  T14 Completed course -> AC; a completed waiter is skipped
 *  T15 Inactive learner gets CL even if enrolled or waitlisted
 *
 * Run:  javac CourseWaitlistService.java CourseWaitlistTest.java
 *       java CourseWaitlistTest
 * Exit code 1 if any test fails. No dependencies.
 */
public class CourseWaitlistTest {

    private static int passed, failed;

    public static void main(String[] args) throws Exception {
        run("T1 enroll with capacity + prereq (Criterion 1)", CourseWaitlistTest::t1);
        run("T2 prerequisite failure NP (Criterion 1)", CourseWaitlistTest::t2);
        run("T3 full -> waitlist once, FIFO positions (Criterion 2)", CourseWaitlistTest::t3);
        run("T4 duplicates AE/AW, no duplicates (Criterion 2)", CourseWaitlistTest::t4);
        run("T5 drop promotes FIFO head (Criterion 3)", CourseWaitlistTest::t5);
        run("T6 ineligible front skipped + retained (Criterion 4)", CourseWaitlistTest::t6);
        run("T7 exhausted queue, seat free, skips accumulate (Criterion 4)", CourseWaitlistTest::t7);
        run("T8 invalid + repeated drops ND (Criterion 5)", CourseWaitlistTest::t8);
        run("T9 waitlist drop DW + re-enroll EN (Criterion 5)", CourseWaitlistTest::t9);
        run("T10 inactive CL, never promoted (Criteria 4-5)", CourseWaitlistTest::t10);
        run("T11 concurrency capacity invariant (Criterion 6)", CourseWaitlistTest::t11);
        run("T12 concurrency duplicate enroll once (Criterion 6)", CourseWaitlistTest::t12);
        run("T13 newcomer cannot jump the queue (Criterion 3)", CourseWaitlistTest::t13);
        run("T14 completed course AC, completed waiter skipped (Criterion 4)", CourseWaitlistTest::t14);
        run("T15 inactive gate before duplicates (Criterion 4)", CourseWaitlistTest::t15);
        System.out.println("=== CourseWaitlistTest: " + passed + " passed, " + failed + " failed ===");
        if (failed > 0) System.exit(1);
    }

    // Each test uses a fresh service (one offering, capacity 2).
    private static CourseWaitlistService svc(String... completedIds) {
        CourseWaitlistService s = new CourseWaitlistService();
        for (String id : completedIds) s.markCompleted(id);
        return s;
    }

    private static void t1() {
        var s = svc("A", "B");
        assertEquals(CourseWaitlistService.Outcome.EN, s.enroll("A").outcome(), "EN");
        assertEquals(CourseWaitlistService.Outcome.EN, s.enroll("B").outcome(), "EN second seat");
        assertEquals(2, s.enrolledCount(), "count 2");
        s.assertInvariants();
    }

    private static void t2() {
        var s = svc("A");
        assertEquals(CourseWaitlistService.Outcome.NP, s.enroll("C").outcome(), "NP");
        assertEquals(0, s.enrolledCount(), "no enrollment");
        assertEquals(List.of(), s.waitlistedLearners(), "not waitlisted");
        s.assertInvariants();
    }

    private static void t3() {
        var s = svc("A", "B", "C", "D");
        s.enroll("A"); s.enroll("B");
        var c = s.enroll("C");
        assertEquals(CourseWaitlistService.Outcome.WL, c.outcome(), "WL");
        assertEquals(1, c.waitPosition(), "position 1");
        var d = s.enroll("D");
        assertEquals(2, d.waitPosition(), "position 2");
        assertEquals(List.of("C", "D"), s.waitlistedLearners(), "FIFO order");
        s.assertInvariants();
    }

    private static void t4() {
        var s = svc("A", "B", "C");
        s.enroll("A"); s.enroll("B"); s.enroll("C");
        assertEquals(CourseWaitlistService.Outcome.AE, s.enroll("A").outcome(), "AE");
        assertEquals(CourseWaitlistService.Outcome.AW, s.enroll("C").outcome(), "AW");
        assertEquals(2, s.enrolledCount(), "count unchanged");
        assertEquals(List.of("C"), s.waitlistedLearners(), "single waitlist record");
        s.assertInvariants();
    }

    private static void t5() {
        var s = svc("A", "B", "C", "D");
        s.enroll("A"); s.enroll("B"); s.enroll("C"); s.enroll("D");
        var r = s.drop("A");
        assertEquals(CourseWaitlistService.Outcome.DR, r.outcome(), "DR");
        assertEquals(List.of("C"), r.promotedLearners(), "FIFO head C promoted");
        assertEquals(0, r.skippedCount(), "nobody skipped");
        assertEquals(List.of("B", "C"), s.enrolledLearners(), "B + promoted C");
        assertEquals(List.of("D"), s.waitlistedLearners(), "D still waiting first");
        s.assertInvariants();
    }

    private static void t6() {
        var s = svc("A", "B", "C", "D");
        s.enroll("A"); s.enroll("B"); s.enroll("C"); s.enroll("D");
        s.unmarkCompleted("C"); // C becomes ineligible AFTER waitlisting
        var r = s.drop("A");
        assertEquals(List.of("D"), r.promotedLearners(), "eligible D promoted over ineligible C");
        assertEquals(1, r.skippedCount(), "one skipped");
        assertEquals(List.of("C"), s.waitlistedLearners(), "C retained at front");
        assertEquals(1, s.skipCount("C"), "skip count 1");
        assertTrue(s.lastSkipReason("C").contains("PREREQ"), "skip reason recorded");
        s.assertInvariants();
    }

    private static void t7() {
        var s = svc("A", "B", "C");
        s.enroll("A"); s.enroll("B"); s.enroll("C");
        s.unmarkCompleted("C");
        var r1 = s.drop("A"); // C skipped, nobody promoted, seat free
        assertEquals(List.of(), r1.promotedLearners(), "no promotion");
        assertEquals(1, s.enrolledCount(), "one seat free (B only)");
        var r2 = s.drop("B"); // C skipped again
        assertEquals(2, s.skipCount("C"), "skip count accumulates");
        assertEquals(0, s.enrolledCount(), "both seats free");
        s.markCompleted("C");
        // C is still live-waitlisted, so a direct enroll is a duplicate (AW),
        // even though C is eligible again. Dropping the waitlist entry (DW)
        // then enrolling takes the free seat (EN) - the seat was never lost.
        assertEquals(CourseWaitlistService.Outcome.AW, s.enroll("C").outcome(), "AW while waitlisted");
        assertEquals(CourseWaitlistService.Outcome.DW, s.drop("C").outcome(), "DW leaves waitlist");
        assertEquals(CourseWaitlistService.Outcome.EN, s.enroll("C").outcome(), "EN into free seat");
        s.assertInvariants();
    }

    private static void t8() {
        var s = svc("A", "B");
        s.enroll("A"); s.enroll("B");
        assertEquals(CourseWaitlistService.Outcome.ND, s.drop("Z").outcome(), "invalid ND");
        assertEquals(2, s.enrolledCount(), "count intact after ND");
        assertEquals(CourseWaitlistService.Outcome.DR, s.drop("A").outcome(), "first drop DR");
        assertEquals(CourseWaitlistService.Outcome.ND, s.drop("A").outcome(), "repeated drop ND");
        assertEquals(1, s.enrolledCount(), "count intact after repeated ND");
        s.assertInvariants();
    }

    private static void t9() {
        var s = svc("A", "B", "C");
        s.enroll("A"); s.enroll("B"); s.enroll("C");
        var dw = s.drop("C");
        assertEquals(CourseWaitlistService.Outcome.DW, dw.outcome(), "DW");
        assertEquals(1, dw.waitPosition(), "DW position held");
        assertEquals(2, s.enrolledCount(), "seat count unchanged by DW");
        // Re-enroll after a real drop reactivates (EN), not a duplicate.
        s.drop("A");
        assertEquals(CourseWaitlistService.Outcome.EN, s.enroll("A").outcome(), "re-enroll EN");
        s.assertInvariants();
    }

    private static void t10() {
        var s = svc("A", "B", "C", "D");
        s.enroll("A"); s.enroll("B"); s.enroll("C"); s.enroll("D");
        s.deactivate("C");
        s.markCompleted("E"); s.deactivate("E");
        assertEquals(CourseWaitlistService.Outcome.CL, s.enroll("E").outcome(),
                "inactive enroll -> CL");
        var r = s.drop("A");
        assertEquals(List.of("D"), r.promotedLearners(), "inactive C skipped, D promoted");
        assertEquals("LEARNER INACTIVE", s.lastSkipReason("C"), "inactive reason");
        s.assertInvariants();
    }

    private static void t11() throws Exception {
        var s = new CourseWaitlistService();
        int n = 20;
        for (int i = 0; i < n; i++) s.markCompleted("L" + i);
        ExecutorService pool = Executors.newFixedThreadPool(10);
        CountDownLatch start = new CountDownLatch(1);
        List<Future<CourseWaitlistService.Outcome>> futures = new ArrayList<>();
        for (int i = 0; i < n; i++) {
            final String id = "L" + i;
            futures.add(pool.submit(() -> {
                start.await();
                return s.enroll(id).outcome();
            }));
        }
        start.countDown();
        long en = 0, wl = 0;
        for (var f : futures) {
            var o = f.get();
            if (o == CourseWaitlistService.Outcome.EN) en++;
            else if (o == CourseWaitlistService.Outcome.WL) wl++;
        }
        pool.shutdown();
        assertEquals(2L, en, "exactly capacity EN");
        assertEquals(18L, wl, "rest WL");
        assertEquals(2, s.enrolledCount(), "capacity invariant");
        assertEquals(18, s.waitlistedLearners().size(), "18 waiting, no duplicates");
        s.assertInvariants();
    }

    private static void t12() throws Exception {
        var s = svc("A");
        ExecutorService pool = Executors.newFixedThreadPool(10);
        CountDownLatch start = new CountDownLatch(1);
        List<Future<CourseWaitlistService.Outcome>> futures = new ArrayList<>();
        for (int i = 0; i < 10; i++) {
            futures.add(pool.submit(() -> {
                start.await();
                return s.enroll("A").outcome();
            }));
        }
        start.countDown();
        long en = 0, ae = 0;
        for (var f : futures) {
            var o = f.get();
            if (o == CourseWaitlistService.Outcome.EN) en++;
            else if (o == CourseWaitlistService.Outcome.AE) ae++;
        }
        pool.shutdown();
        assertEquals(1L, en, "exactly one EN");
        assertEquals(9L, ae, "nine AE duplicates");
        assertEquals(1, s.enrolledCount(), "single enrollment record");
        s.assertInvariants();
    }

    private static void t13() {
        var s = svc("A", "B", "C", "D", "E");
        s.enroll("A"); s.enroll("B"); s.enroll("C"); s.enroll("D");
        s.unmarkCompleted("C"); s.unmarkCompleted("D");
        s.drop("A"); s.drop("B"); // both seats free, C and D skipped
        s.markCompleted("C"); s.markCompleted("D");
        var r = s.enroll("E");
        assertEquals(List.of("C", "D"), r.promotedLearners(), "waiters take the free seats first");
        assertEquals(CourseWaitlistService.Outcome.WL, r.outcome(), "newcomer waits");
        assertEquals(1, r.waitPosition(), "E now first in line");
        assertEquals(List.of("C", "D"), s.enrolledLearners(), "FIFO order kept");
        s.assertInvariants();
    }

    private static void t14() {
        var s = svc("A", "B", "C", "D", "E");
        s.markPassed("E");
        assertEquals(CourseWaitlistService.Outcome.AC, s.enroll("E").outcome(), "AC");
        assertEquals(0, s.enrolledCount(), "no record");
        s.enroll("A"); s.enroll("B"); s.enroll("C"); s.enroll("D");
        s.markPassed("C"); // passed AFTER waitlisting
        assertEquals(List.of("D"), s.drop("A").promotedLearners(), "completed C skipped");
        assertEquals("COURSE ALREADY COMPLETED", s.lastSkipReason("C"), "reason");
        s.assertInvariants();
    }

    private static void t15() {
        var s = svc("A", "B", "C");
        s.enroll("A"); s.enroll("B"); s.enroll("C");
        s.deactivate("A"); s.deactivate("C");
        assertEquals(CourseWaitlistService.Outcome.CL, s.enroll("A").outcome(), "enrolled but inactive");
        assertEquals(CourseWaitlistService.Outcome.CL, s.enroll("C").outcome(), "waiting but inactive");
        assertEquals(2, s.enrolledCount(), "nothing changed");
        assertEquals(List.of("C"), s.waitlistedLearners(), "queue unchanged");
        s.assertInvariants();
    }

    // ---- harness ----
    private static void run(String name, ThrowingRunnable test) {
        try { test.run(); passed++; System.out.println("PASS " + name); }
        catch (Throwable t) { failed++; System.out.println("FAIL " + name + ": " + t); }
    }
    @FunctionalInterface
    private interface ThrowingRunnable { void run() throws Exception; }
    private static void assertEquals(Object expected, Object actual, String what) {
        if (expected == null ? actual != null : !expected.equals(actual)) {
            throw new AssertionError(what + ": expected <" + expected + "> but was <" + actual + ">");
        }
    }
    private static void assertTrue(boolean c, String what) {
        if (!c) throw new AssertionError(what + ": expected true");
    }
}
