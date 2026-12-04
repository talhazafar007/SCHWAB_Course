// Run: node ui/ui.test.js   Tests the rules block of index.html (no browser needed).
const assert = require("assert");
const html = require("fs").readFileSync(__dirname + "/index.html", "utf8");
const rules = html.match(/<script id="rules">([\s\S]*?)<\/script>/)[1];
const api = new Function(rules + `;return {seed,enroll,drop,lid,enrolledIn,queueOf,positionOf,courseById,learnerById,
  revoke:(id,cid)=>completed.delete(key(cid,id)), pass:(id,cid)=>completed.add(key(cid,id)), row:(id,cid)=>enrollment.get(key(cid,id))};`)();
const {enroll, drop, lid} = api;
const C = n => "C000000" + n;
let passed = 0;
function test(name, body) { api.seed(); body(); passed++; console.log("PASS " + name); }
const is = (r, code) => assert.strictEqual(r.code, code, r.code + ": " + r.message);

test("EN when a seat is free", () => { is(enroll(lid(11), C(1)), "EN"); assert.strictEqual(api.enrolledIn(C(1)).length, 1); });
test("WL when full, positions in order", () => {
  enroll(lid(11), C(1)); enroll(lid(12), C(1));
  is(enroll(lid(3), C(1)), "WL"); is(enroll(lid(13), C(1)), "WL"); assert.strictEqual(api.positionOf(C(1), lid(13)), 2);
});
test("AE and AW add no rows; AW reports own position", () => {
  enroll(lid(11), C(1)); enroll(lid(12), C(1)); enroll(lid(3), C(1)); enroll(lid(13), C(1));
  is(enroll(lid(11), C(1)), "AE"); const r = enroll(lid(3), C(1)); is(r, "AW"); assert.match(r.message, /position 1/);
  assert.strictEqual(api.queueOf(C(1)).length, 2);
});
test("NP when a prerequisite is not passed", () => { is(enroll(lid(3), C(2)), "NP"); assert.strictEqual(api.queueOf(C(2)).length, 0); });
test("CL for closed course and inactive learner", () => { is(enroll(lid(11), C(6)), "CL"); is(enroll(lid(6), C(1)), "CL"); });
test("NF for unknown ids", () => { is(enroll("NOBODY", C(1)), "NF"); is(drop(lid(11), "NOPE"), "NF"); });
test("DR then ND; seats unchanged by ND", () => {
  enroll(lid(11), C(1)); is(drop(lid(11), C(1)), "DR"); is(drop(lid(11), C(1)), "ND"); is(drop(lid(9), C(1)), "ND");
  assert.strictEqual(api.enrolledIn(C(1)).length, 0);
});
test("DW leaves the waitlist without freeing a seat", () => { is(drop(lid(2), C(7)), "DW"); assert.strictEqual(api.enrolledIn(C(7)).length, 1); assert.strictEqual(api.queueOf(C(7)).length, 8); });
test("re-enroll after drop", () => { enroll(lid(11), C(1)); drop(lid(11), C(1)); is(enroll(lid(11), C(1)), "EN"); assert.strictEqual(api.row(lid(11), C(1)).status, "A"); });
test("drop promotes the first in line", () => { const r = drop(lid(1), C(7)); assert.deepStrictEqual(r.promoted, [lid(2)]); assert.strictEqual(api.row(lid(2), C(7)).source, "W"); });
test("seeded skip queue (TEST2)", () => {
  let r = drop(lid(1), C(8)); assert.deepStrictEqual(r.promoted, [lid(4)]); assert.strictEqual(r.skipped, 2);
  r = drop(lid(4), C(8)); assert.deepStrictEqual(r.promoted, [lid(2)]);
  r = drop(lid(2), C(8)); assert.deepStrictEqual(r.promoted, []);
  assert.deepStrictEqual(api.queueOf(C(8)).map(w => [w.learner, w.skip]), [[lid(6), 3], [lid(3), 3]]);
  is(enroll(lid(7), C(8)), "NP"); is(enroll(lid(1), C(8)), "EN");
});
test("newcomer cannot jump an eligible waiter", () => {
  enroll(lid(11), C(1)); enroll(lid(12), C(1)); enroll(lid(13), C(1));
  api.learnerById(lid(13)).active = false; drop(lid(11), C(1)); api.learnerById(lid(13)).active = true;
  const r = enroll(lid(5), C(1)); is(r, "WL"); assert.deepStrictEqual(r.promoted, [lid(13)]);
});
test("at most 10 promotions per request", () => {
  const c = api.courseById(C(7)), old = c.cap;
  for (const n of [12, 13, 14]) enroll(lid(n), C(7));
  c.cap = 20;
  const r = enroll(lid(15), C(7)); assert.strictEqual(r.promoted.length, 10); is(r, "WL"); c.cap = old;
});
test("signed-in candidate is Talha Zafar", () => { assert.strictEqual(api.learnerById(lid(16)).name, "TALHA ZAFAR"); is(enroll(lid(16), C(7)), "WL"); });
test("Talha starts with 2 droppable courses; a full course only waitlists", () => {
  is(drop(lid(16), C(2)), "DR"); is(drop(lid(16), C(5)), "DR");
  is(enroll(lid(16), C(7)), "WL"); assert.strictEqual(api.enrolledIn(C(7)).length, 1);
});
test("AC for a completed course; a completed waiter is skipped", () => {
  is(enroll(lid(1), C(1)), "AC"); assert.strictEqual(api.enrolledIn(C(1)).length, 0);
  api.pass(lid(2), C(7)); const r = drop(lid(1), C(7)); assert.deepStrictEqual(r.promoted, [lid(3)]); assert.strictEqual(r.skipped, 1);
});
console.log(passed + " passed");
