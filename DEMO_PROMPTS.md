# Prompts

Reference prompts for building this feature. They are not a record of the prompts used.

## 1

```text
You are a senior Java engineer. We are building one feature: enrollment,
drop and FIFO waitlist for a single course (C0000001, capacity 2,
prerequisite C0000000).

A learner can enroll when a seat is free and the prerequisite is met.
When the course is full, an eligible learner joins the waitlist only once.
When someone drops, the earliest eligible waiting learner gets the seat.
An ineligible learner is skipped but keeps their place. Invalid requests
and repeated drops must give a clear result and change nothing.
```

## 2

```text
Propose the design: public API, data structures and concurrency approach.
These must always hold: capacity is never exceeded, a learner is never
listed twice, queue order never changes, and a newcomer never passes an
eligible waiting learner.

Compare two options, recommend one, explain the tradeoff in a few lines,
and wait for my approval.
```

## 3

```text
Design approved. Write the tests first, without a test library: free
seat, full course, duplicate request, FIFO promotion, ineligible learner
at the head of the queue (skipped but keeps position), invalid and
repeated drop, missing prerequisite, and concurrent enrolls. Check the
state after each action, not only the result code.
```

## 4

```text
Now implement the service so all tests pass. Do not change the tests. If
a test conflicts with the rules, stop and tell me. Keep it small and
readable. Run the tests and paste the real output.
```

## 5

```text
Review your own implementation as if you wanted to break it. Focus on
check order, queue behaviour when eligibility changes, concurrency and
bad input. For each defect give the exact steps, expected result and
actual result. Do not fix anything yet.
```

## 6

```text
Fix defects 1 and 2 only. Add a test that fails before each fix and
passes after it. Show the changed lines and the test output.
```

## 7

```text
A learner who has already completed the course must not enroll again,
and must be skipped if already waiting. Add this rule with its own result
code and tests. Tell me every file you changed.
```

## 8

```text
Check the work against each acceptance criterion. Answer pass, partial or
fail, with the test or command that proves it. List anything you did not
run.
```

## 9

```text
Write the README with run commands, a short design note and the known
limitations. Use only facts you verified. Do not claim anything you did
not execute, and leave the section for my own review empty.
```
