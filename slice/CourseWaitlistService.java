import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * CourseWaitlistService - ONE course offering, in-memory.
 *
 * Bounded slice for the Focused AI-Assisted Engineering Assessment
 * (see slice/DESIGN.md). This is the same enroll / drop / FIFO
 * promotion rule as CRSENAL (cobol/CRSENAL.cbl), reduced to a single
 * offering with no database, no frontend and no configurable policy
 * engine, so it runs anywhere with Java 17+.
 *
 * Offering (fixed): COURSE_ID=C0000001, CAPACITY=2,
 * PREREQ_COURSE_ID=C0000000 (learner must have completed it).
 *
 * Assumptions (stated, not configurable):
 *  - Any non-blank learner ID is a valid learner. There is no
 *    learner registry in this slice.
 *  - Prerequisite evidence is the completed set (markCompleted).
 *  - A learner who passed this course (markPassed) cannot take it again.
 *  - A learner is INACTIVE only after deactivate(id); active by
 *    default. Inactive learners cannot enroll or be promoted.
 *  - Ineligible waitlist policy: SKIP BUT RETAIN. An ineligible
 *    learner at the front is skipped, keeps FIFO position, gets
 *    skipCount+1 and a lastSkipReason, and scanning continues.
 *
 * Outcomes (same codes as the z/OS system):
 *  EN enrolled/reactivated, WL waitlisted, AE already enrolled,
 *  AW already waitlisted, NP prerequisite not met,
 *  AC course already completed,
 *  CL learner inactive (course is always open in this slice),
 *  DR dropped (promotion scan ran), DW dropped from waitlist,
 *  ND not dropped (no seat-count change).
 * Invalid (blank) IDs throw IllegalArgumentException - they are
 * programming errors, not business outcomes.
 *
 * Thread safety: every public method is synchronized on this
 * instance (one lock, mirroring the COURSE row lock held by
 * CRSENAL), so capacity and queue invariants hold under
 * concurrent calls.
 *
 * CLI (no arguments): reads commands from stdin, one per line:
 *   enroll <id> | drop <id> | complete <id> | uncomplete <id> |
 *   pass <id> | deactivate <id> | activate <id> | status | reset | help | exit
 * Run:  java CourseWaitlistService.java   (Java 17+ single-file)
 *   or: javac CourseWaitlistService.java && java CourseWaitlistService
 */
public class CourseWaitlistService {

    public static final String COURSE_ID = "C0000001";
    public static final String PREREQ_COURSE_ID = "C0000000";
    public static final int CAPACITY = 2;

    public enum Outcome { EN, WL, AE, AW, NP, CL, DR, DW, ND, AC }

    /** Result of enroll/drop. promotedLearners lists waiters given a free seat by this call. */
    public record Result(Outcome outcome, int waitPosition,
                         List<String> promotedLearners, int skippedCount,
                         String message) {
        public Result { promotedLearners = List.copyOf(promotedLearners); }
    }

    private static final class WaitEntry {
        final String learnerId;
        int skipCount;
        String lastSkipReason = "";
        WaitEntry(String learnerId) { this.learnerId = learnerId; }
    }

    // LinkedHashMap preserves enrollment order; ArrayDeque is the FIFO queue.
    private final Map<String, Boolean> enrolled = new LinkedHashMap<>();
    private final ArrayDeque<WaitEntry> waitlist = new ArrayDeque<>();
    private final Set<String> completed = new HashSet<>();
    private final Set<String> inactive = new HashSet<>();
    private final Set<String> passed = new HashSet<>();

    // ---- prerequisite / eligibility administration (test + CLI use) ----

    public synchronized void markCompleted(String learnerId) {
        completed.add(requireId(learnerId));
    }

    public synchronized void unmarkCompleted(String learnerId) {
        completed.remove(requireId(learnerId));
    }

    public synchronized void markPassed(String learnerId) {
        passed.add(requireId(learnerId));
    }

    public synchronized void deactivate(String learnerId) {
        inactive.add(requireId(learnerId));
    }

    public synchronized void activate(String learnerId) {
        inactive.remove(requireId(learnerId));
    }

    // ---- core operations ----

    /** Enroll (or waitlist/reactivate). Never creates duplicate records. */
    public synchronized Result enroll(String learnerId) {
        String id = requireId(learnerId);
        // Inactive gate comes before the duplicate checks, as in CRSENAL.
        if (inactive.contains(id)) {
            return new Result(Outcome.CL, 0, List.of(), 0, "LEARNER " + id + " IS INACTIVE");
        }
        if (enrolled.containsKey(id)) {
            return new Result(Outcome.AE, 0, List.of(), 0, "ALREADY ENROLLED");
        }
        if (findWait(id) != null) {
            return new Result(Outcome.AW, waitPosition(id), List.of(), 0, "ALREADY WAITLISTED");
        }
        if (passed.contains(id)) {
            return new Result(Outcome.AC, 0, List.of(), 0, "COURSE ALREADY COMPLETED");
        }
        if (!completed.contains(id)) {
            return new Result(Outcome.NP, 0, List.of(), 0,
                    "PREREQ NOT MET: " + PREREQ_COURSE_ID);
        }
        // Waiting learners get any free seat before a newcomer.
        List<String> promoted = new ArrayList<>();
        int skipped = promote(promoted);
        if (enrolled.size() < CAPACITY) {
            enrolled.put(id, Boolean.TRUE);
            return new Result(Outcome.EN, 0, promoted, skipped, "ENROLLED");
        }
        waitlist.addLast(new WaitEntry(id));
        return new Result(Outcome.WL, waitlist.size(), promoted, skipped, "WAITLISTED");
    }

    /** Drop an enrollment (DR + promotion scan) or a waitlist entry (DW). */
    public synchronized Result drop(String learnerId) {
        String id = requireId(learnerId);
        if (enrolled.remove(id) != null) {
            List<String> promoted = new ArrayList<>();
            int skipped = promote(promoted);
            return new Result(Outcome.DR, 0, promoted, skipped, "DROPPED");
        }
        WaitEntry w = findWait(id);
        if (w != null) {
            int pos = waitPosition(id);
            waitlist.remove(w);
            return new Result(Outcome.DW, pos, List.of(), 0, "DROPPED FROM WAITLIST");
        }
        return new Result(Outcome.ND, 0, List.of(), 0,
                "NOT DROPPED - NO ACTIVE ENROLLMENT");
    }

    // ---- introspection (for tests / CLI status) ----

    public synchronized int enrolledCount() { return enrolled.size(); }

    public synchronized List<String> enrolledLearners() {
        return List.copyOf(enrolled.keySet());
    }

    public synchronized List<String> waitlistedLearners() {
        List<String> out = new ArrayList<>();
        for (WaitEntry w : waitlist) out.add(w.learnerId);
        return List.copyOf(out);
    }

    public synchronized int waitPosition(String learnerId) {
        String id = requireId(learnerId);
        int i = 1;
        for (WaitEntry w : waitlist) {
            if (w.learnerId.equals(id)) return i;
            i++;
        }
        return 0;
    }

    public synchronized int skipCount(String learnerId) {
        WaitEntry w = findWait(requireId(learnerId));
        return w == null ? 0 : w.skipCount;
    }

    public synchronized String lastSkipReason(String learnerId) {
        WaitEntry w = findWait(requireId(learnerId));
        return w == null ? "" : w.lastSkipReason;
    }

    /** Invariants that must hold after every operation. */
    public synchronized void assertInvariants() {
        if (enrolled.size() > CAPACITY) {
            throw new IllegalStateException("over-enrolled: " + enrolled.size() + " > " + CAPACITY);
        }
        Set<String> seen = new HashSet<>();
        for (String id : enrolled.keySet()) {
            if (!seen.add(id)) throw new IllegalStateException("duplicate enrolled: " + id);
        }
        for (WaitEntry w : waitlist) {
            if (!seen.add(w.learnerId)) {
                throw new IllegalStateException("learner in two places or duplicated: " + w.learnerId);
            }
            if (enrolled.containsKey(w.learnerId)) {
                throw new IllegalStateException("enrolled and waitlisted: " + w.learnerId);
            }
        }
    }

    // ---- internals ----

    /** Fills free seats in FIFO order; ineligible learners are skipped but retained. */
    private int promote(List<String> promoted) {
        int skipped = 0;
        for (WaitEntry w : new ArrayList<>(waitlist)) {
            if (enrolled.size() >= CAPACITY) break;
            String reason = ineligibilityReason(w.learnerId);
            if (reason != null) {
                w.skipCount++;
                w.lastSkipReason = reason;
                skipped++;
                continue;
            }
            waitlist.remove(w);
            enrolled.put(w.learnerId, Boolean.TRUE);
            promoted.add(w.learnerId);
        }
        return skipped;
    }

    private String ineligibilityReason(String learnerId) {
        if (inactive.contains(learnerId)) return "LEARNER INACTIVE";
        if (enrolled.containsKey(learnerId)) return "ALREADY ENROLLED";
        if (passed.contains(learnerId)) return "COURSE ALREADY COMPLETED";
        if (!completed.contains(learnerId)) return "PREREQ NOT MET: " + PREREQ_COURSE_ID;
        return null;
    }

    private WaitEntry findWait(String learnerId) {
        for (WaitEntry w : waitlist) {
            if (w.learnerId.equals(learnerId)) return w;
        }
        return null;
    }

    private static String requireId(String learnerId) {
        if (learnerId == null || learnerId.isBlank()) {
            throw new IllegalArgumentException("learnerId must not be blank");
        }
        return learnerId.trim();
    }

    // ---- CLI ----

    public static void main(String[] args) throws Exception {
        CourseWaitlistService svc = new CourseWaitlistService();
        System.out.println("CourseWaitlistService - one offering " + COURSE_ID
                + " capacity " + CAPACITY + ", prereq " + PREREQ_COURSE_ID);
        System.out.println("Type 'help' for commands.");
        try (java.io.BufferedReader in = new java.io.BufferedReader(
                new java.io.InputStreamReader(System.in))) {
            String line;
            while ((line = in.readLine()) != null) {
                String trimmed = line.trim();
                if (trimmed.isEmpty()) continue;
                String[] parts = trimmed.split("\\s+");
                String cmd = parts[0].toLowerCase();
                if (parts.length < 2 && cmd.matches("enroll|drop|complete|uncomplete|pass|deactivate|activate")) {
                    System.out.println("ERROR: " + cmd + " needs a learner ID, e.g. " + cmd + " A");
                    continue;
                }
                try {
                    switch (cmd) {
                        case "enroll" -> System.out.println(svc.enroll(parts[1]));
                        case "drop" -> System.out.println(svc.drop(parts[1]));
                        case "complete" -> { svc.markCompleted(parts[1]); System.out.println("OK completed " + parts[1]); }
                        case "uncomplete" -> { svc.unmarkCompleted(parts[1]); System.out.println("OK uncompleted " + parts[1]); }
                        case "pass" -> { svc.markPassed(parts[1]); System.out.println("OK passed " + parts[1]); }
                        case "deactivate" -> { svc.deactivate(parts[1]); System.out.println("OK deactivated " + parts[1]); }
                        case "activate" -> { svc.activate(parts[1]); System.out.println("OK activated " + parts[1]); }
                        case "status" -> System.out.println("enrolled=" + svc.enrolledLearners()
                                + " waitlist=" + svc.waitlistedLearners());
                        case "reset" -> { svc = new CourseWaitlistService(); System.out.println("OK reset"); }
                        case "help" -> System.out.println(
                                "enroll <id> | drop <id> | complete <id> | uncomplete <id> | "
                                + "pass <id> | deactivate <id> | activate <id> | status | reset | exit");
                        case "exit", "quit" -> { return; }
                        default -> System.out.println("Unknown command: " + cmd + " (try 'help')");
                    }
                } catch (RuntimeException e) {
                    System.out.println("ERROR: " + e.getMessage());
                }
            }
        }
    }
}
