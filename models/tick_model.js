// A small explicit-state model of the write-behind commit and lease rules of tick.md.
// Kept outside the tree. node model.js  -> explores every interleaving within the bounds,
// once with the rules on (must hold) and once per planted defect (each must break its invariant).
//
// Database: lease (owner, epoch), committed (sequence, tick), applied (how many span writes landed).
// Holders "a" and "b": each has memory (tick), the last sequence and tick it knows committed, at most
// one span in flight, and may be killed. A transaction is checked at the moment it lands, which is what
// strict serializability gives a transaction whose reads are in its conflict set.
const WINDOW = 2, MAX_TICK = 4, MAX_EPOCH = 3, MAX_WIRE = 2;

function initial() {
	return {
		lease: { owner: "a", epoch: 1 }, committed: { sequence: 0, tick: 0 }, applied: 0,
		holders: {
			a: { holds: true, epoch: 1, tick: 0, known: { sequence: 0, tick: 0 }, span: null },
			b: { holds: false, epoch: 0, tick: 0, known: { sequence: 0, tick: 0 }, span: null },
		},
		// Transactions on the wire: each may land, or be lost. "late" ones are those the sender has
		// stopped waiting for (a timeout), which may still land.
		wire: [], bad: null,
	};
}
const copy = (s) => JSON.parse(JSON.stringify(s));

function land(s, t, rules) {
	// The lease read: the transaction fails if the lease is not (me, my epoch).
	if (rules.lease_read && (s.lease.owner !== t.from || s.lease.epoch !== t.epoch)) return "fenced";
	// The sequence read: already there means done; anything but the one before means a stale writer.
	if (rules.sequence_check) {
		if (s.committed.sequence === t.sequence) return "already";
		if (s.committed.sequence !== t.sequence - 1) return "fenced";
	}
	if (s.lease.owner !== t.from || s.lease.epoch !== t.epoch) s.bad = "a write landed from a holder that had lost the lease";
	if (s.committed.sequence >= t.sequence) s.bad = s.bad || "one span was applied twice";
	s.committed = { sequence: t.sequence, tick: t.last };
	s.applied += 1;
	return "committed";
}

function resolved(s, name, outcome, t, rules) {
	const h = s.holders[name];
	if (!h.span || h.span.sequence !== t.sequence || h.epoch !== t.epoch) return;
	if (outcome === "fenced") { h.holds = false; h.span = null; h.tick = 0; return; }
	// "committed" or "already": the holder now believes its span is saved up to span.last.
	if (h.holds && s.lease.owner === name && s.lease.epoch === h.epoch && s.committed.tick !== h.span.last)
		s.bad = s.bad || "the holder believes ticks are saved that are not in the rows";
	h.known = { sequence: h.span.sequence, tick: h.span.last };
	h.span = null;
}

function next(s, rules) {
	const out = [];
	const push = (label, f) => { const n = copy(s); f(n); out.push([label, n]); };
	for (const name of ["a", "b"]) {
		const h = s.holders[name];
		if (h.holds) {
			// Step: only inside the durability window.
			if (h.tick < MAX_TICK && (!rules.window || h.tick - h.known.tick < WINDOW))
				push(name + " steps", (n) => { n.holders[name].tick += 1; });
			// Send a span: one in flight; it covers everything stepped since the last known commit.
			if (!h.span && h.tick > h.known.tick && s.wire.length < MAX_WIRE)
				push(name + " sends a span", (n) => {
					const m = n.holders[name];
					m.span = { sequence: m.known.sequence + 1, last: m.tick, state: "sent" };
					n.wire.push({ from: name, epoch: m.epoch, sequence: m.span.sequence, last: m.span.last, late: false });
				});
			// Retry after an unknown result or a timeout: the same sequence; the same ticks unless the defect widens.
			if (h.span && h.span.state === "unknown" && s.wire.length < MAX_WIRE)
				push(name + " retries", (n) => {
					const m = n.holders[name];
					if (!rules.frozen_span) m.span.last = m.tick;
					m.span.state = "sent";
					n.wire.push({ from: name, epoch: m.epoch, sequence: m.span.sequence, last: m.span.last, late: false });
				});
			// Kill: memory is gone. What is lost is the motion after the committed tick.
			push(name + " is killed", (n) => {
				const m = n.holders[name];
				if (n.lease.owner === name && n.lease.epoch === m.epoch && m.tick - n.committed.tick > WINDOW)
					n.bad = n.bad || "a kill lost more motion than the window";
				m.holds = false; m.span = null; m.tick = 0;
				n.wire.forEach((t) => { if (t.from === name) t.late = true; });
			});
		} else if (s.lease.epoch < MAX_EPOCH) {
			// Claim: any holder may take the lease once the term has run out for it (a stall). The
			// claim bumps the epoch and loads memory from the rows.
			push(name + " claims", (n) => {
				n.lease = { owner: name, epoch: n.lease.epoch + 1 };
				n.holders[name] = { holds: true, epoch: n.lease.epoch, tick: n.committed.tick, known: copy(n.committed), span: null };
			});
		}
	}
	s.wire.forEach((t, i) => {
		// The transaction lands and the sender hears the result.
		if (!t.late) push(`${t.from} span ${t.sequence} lands, answered`, (n) => {
			n.wire.splice(i, 1);
			resolved(n, t.from, land(n, t, rules), t, rules);
		});
		// It lands, or it does not, and the sender hears "unknown" (not in flight any more).
		if (!t.late) for (const lands of [true, false]) push(`${t.from} span ${t.sequence} unknown, ${lands ? "landed" : "not landed"}`, (n) => {
			n.wire.splice(i, 1);
			if (lands) land(n, t, rules);
			const m = n.holders[t.from];
			if (m.span && m.span.sequence === t.sequence && m.epoch === t.epoch) m.span.state = "unknown";
		});
		// The sender stops waiting (a timeout); the transaction may still land later.
		if (!t.late) push(`${t.from} span ${t.sequence} times out`, (n) => {
			n.wire[i].late = true;
			const m = n.holders[t.from];
			// The rule: a timeout is an unknown result. The defect: it is taken as a failure, the span is
			// dropped, and a fresh span goes out under the same sequence.
			if (m.span && m.span.sequence === t.sequence && m.epoch === t.epoch) {
				if (rules.timeout_is_unknown) m.span.state = "unknown";
				else m.span = null;
			}
		});
		if (t.late) push(`${t.from} late span ${t.sequence} lands`, (n) => {
			const m = n.holders[t.from];
			// The case asked for: a timed-out commit lands after the holder has sent its next span.
			if (m.holds && m.epoch === t.epoch && m.span && m.span.sequence > t.sequence) witness.late_after_next += 1;
			n.wire.splice(i, 1); land(n, t, rules);
		});
		if (t.late) push(`${t.from} late span ${t.sequence} is lost`, (n) => { n.wire.splice(i, 1); });
	});
	return out;
}

let witness = { late_after_next: 0 };
function explore(rules) {
	witness = { late_after_next: 0 };
	const start = initial();
	const seen = new Map([[JSON.stringify(start), null]]);
	let frontier = [start];
	while (frontier.length > 0) {
		const following = [];
		for (const s of frontier) {
			for (const [label, n] of next(s, rules)) {
				const key = JSON.stringify(n);
				if (seen.has(key)) continue;
				seen.set(key, [JSON.stringify(s), label]);
				if (n.bad) {
					const trace = [];
					for (let k = key; seen.get(k); k = seen.get(k)[0]) trace.unshift(seen.get(k)[1]);
					return { states: seen.size, bad: n.bad, trace };
				}
				following.push(n);
			}
		}
		frontier = following;
	}
	return { states: seen.size, bad: null };
}

const all = { lease_read: true, sequence_check: true, frozen_span: true, window: true, timeout_is_unknown: true };
let failures = 0;
const sound = explore(all);
console.log(`a timed-out span landed after the next span was sent: reached ${witness.late_after_next} times`);
if (witness.late_after_next === 0) failures += 1;
console.log(`rules on: ${sound.states} states, ${sound.bad ? "BROKEN: " + sound.bad + " <- " + sound.trace.join("; ") : "every invariant holds"}`);
if (sound.bad) failures += 1;
for (const defect of Object.keys(all)) {
	const result = explore({ ...all, [defect]: false });
	console.log(`planted defect, ${defect} off: ${result.states} states, ${result.bad ? "caught: " + result.bad : "NOT CAUGHT"}`);
	if (result.bad) console.log("    " + result.trace.join("; "));
	else failures += 1;
}
console.log(failures === 0 ? "PASS" : `FAIL (${failures})`);
process.exit(failures === 0 ? 0 : 1);
