# Taking an island over without waiting for its lease

**Proposal, not decided.** Written on December 25, 2026. Nothing of it is built, and nothing here was measured.

When the holder of an island dies, another instance takes the island once the lease has passed. Until then everybody of
that island stands. With a small island that is expected to be 3.5 to 4.5 s: up to 3 s for the lease, up to 0.5 s until
an instance that stands by asks again, the reading of the rows, and the time in which each client finds the new holder.

## Must an instance wait for the lease?

Not for the safety of the rows. Each commit of a holder reads the lease's row in its own transaction, and a claim
writes a higher epoch into that row. So the old holder's next commit conflicts, or finds that it no longer holds the
island, whatever the clocks say. Two holders can't both commit. The expiry only decides how long a takeover takes.

What the expiry does protect is what clients see, because a tick is shown up to 8 ticks ahead of the last commit.

## The order proposed

1. **A planned end hands the island over.** Before it ends, a holder commits its last tick, gives its lease back, and
   tells its clients where to go. That needs no early takeover, and the gap is expected to be well under a second.
2. **After a crash, the cluster controller's word takes the place of the lease's age,** together with a word to the
   clients. The controller already watches every instance. It tells one instance that stands by: take the island from
   owner X at epoch E. The claim is made only if the row still says X and E.

## What breaks

| Case | What happens |
| --- | --- |
| A holder lives, and is cut off from the controller | One takeover that wasn't needed, as visible as a real one. Two instances don't take the island from each other by turns, because one controller decides. It must give no island to an instance that it can't reach |
| Two holders have clients at once | The old one shows at most 8 ticks (0.25 s) past its last commit, and then stands. Its clients see up to 0.25 s that the new holder never had, as after any death today. The visibility check allows no tick of the old holder after the new one has the island, and that would become 8. Clients go by the epoch |
| The old holder is cut off from the database too | It stands after 8 ticks, but keeps its sessions until it goes quiet at 2.25 s. It would have to close them earlier |
| An island that commits once a second | The rows are safe. The old holder can show the island asleep for up to 1 s longer |
| A new controller | It knows the instances only when they have registered. So the lease's age stays as the way that always works |

## What it gains

| What dies | The server is ready after | Why |
| --- | --- | --- |
| The process, and its machine lives | About 0.3 to 0.5 s | The connection closes at once. The controller waits 1 s today, and wouldn't have to for a closed connection |
| The machine, or its network | About 3 s, as today | Nothing says so but silence, and the connection monitor takes up to about 3 s |

**The client's own search is the longer half.** A process that dies closes no session. The client that our tests use
waits for 3 s of silence before it asks the directory. Unless something tells it where to go, the island's people stand
as long as today, and only the server is ready sooner.

## To decide

- May the controller's word take an island from a holder that may still be alive?
- May clients see up to 0.25 s that is then taken back?
- Who tells the client where to go: the directory, or another holder that it is connected to?
