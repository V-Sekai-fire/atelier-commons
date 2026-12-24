# Tapered capsule colliders on the wearer's body

This page covers the colliders that keep an avatar's hair and cloth out of the wearer's own head and arms:
what a VRM file carries, what the client adds when it runs, and what stays out of every file.

> Built in the client. An earlier form of this page proposed an extension to VRM for a collider with two
> radii. That is withdrawn: this project reads and writes standard VRM only, and adds nothing of its own to a
> VRM file.

## What a file carries

A VRM file's spring bone colliders are spheres and capsules, and a capsule has one radius. That is what the
client reads and what it would write. Nothing the client makes at run time is put into a file.

The VRM consortium also publishes `VRMC_springBone_extended_collider`, version 1.0, in its specification
repository. It was read for this page and is not adopted. It defines three shapes: a sphere and a capsule,
each of which may be marked `inside` so that it holds a joint in and not out, and a plane with an `offset` and
a `normal`. Its capsule has one `radius`. No shape in it is tapered.

## What the client adds when it runs

A body is not a capsule of one radius. An upper arm is wider at the shoulder than at the elbow, and a capsule
of one radius either leaves a gap at the wide end, where hair passes through, or stands proud at the narrow
end, where hair floats. So the client can give the colliders it makes itself a radius at each end.

The shape is the convex hull of two spheres: every sphere whose centre is on the line between the two centres
and whose radius is the straight-line blend of the two radii, and nothing else. It's the capsule shape of the
glTF 2.1 draft, with a top and a bottom radius, used here as a shape only.

These colliders are made when an avatar is loaded and are sized from the person's stature. They live in
memory beside the model's own. The collider resource that carries the second radius doesn't store it, so
saving one gives a capsule of one radius. The VRM add-on isn't changed for this: the client's collider is the
add-on's collider resource with one thing more, and the add-on asks any collider resource for its runtime
collider.

## The collision

A spring bone joint is a sphere of its hit radius at the joint's tail. Collision with the tapered capsule is a
pure function of numbers, with no node and no skeleton in it:

```
push_out(bottom, top, radius_bottom, radius_top, point, point_radius) -> point
```

1. Let `d` be the distance from `bottom` to `top`, and `u` the unit vector along it. If `d` is not more than
   the difference of the radii, the shape is the larger sphere; go to step 5 with its centre and radius.
2. Let `s` be `(radius_bottom - radius_top) / d` and `c` be `sqrt(1 - s * s)`.
3. Let `x` be the length of `point - bottom` along `u`, and `y` its length across.
4. The nearest of the shape's spheres is the one at `x - y * s / c` along the axis, held between 0 and `d`. Its
   centre is that far from `bottom` along `u`, and its radius is the blend of the two radii at that place.
5. If `point` is nearer that centre than the sphere's radius plus `point_radius`, it moves out along the line
   from the centre to exactly that distance. A point on the centre itself moves along any fixed direction
   across the axis. Otherwise it stays.

After the push the joint is put back at its bone's length from the joint's head, as the add-on does for a
sphere. With equal radii, step 4 is the ordinary capsule. With `d` of zero it's the sphere.

## Two fixes to the add-on's standard capsule

Two defects were found in the add-on's own capsule collider. Both made it differ from the VRM specification,
and both are fixed in the client's copy of the add-on. They are the only changes to it.

- It worked out how far along its axis the joint is as `dot / length`, which is a distance, and compared it
  with 1 as if it were a share. That is right only for a capsule one metre long. The share is
  `dot / length squared`.
- It chose its place along the axis from the bone's head, where the specification collides the joint's tail.
  A tail inside one end of a capsule whose bone begins beside the other end stayed inside.

Each is one small change to one file and can be offered to the add-on as it stands. Neither has been sent.

## Default sizes

The client makes a capsule on the head and on each upper arm, forearm and hand. The sizes come from the sample
output of the organisation's generator of capsules for a parametric body: forty capsules, read at commit
`e03107aeb429fd7e3558a2423585a6290fe56c13` of its repository. That body is 1.99 m tall, and the radii below
are its radii over that height.

| Part      | Radius, as a share of stature |
| --------- | ----------------------------- |
| Head      | 0.0515                        |
| Upper arm | 0.033                         |
| Forearm   | 0.026                         |
| Hand      | 0.019                         |

Each is one radius, the mean over the part, and none is tapered. The sample gives every bone two overlapping
segments, the first 5 mm narrower at its far end and the second 5 mm wider, on every bone alike. No direction
of taper can be read from that, so none is guessed. The generator isn't brought in, and only these four
numbers are used. The tapered shape is built and checked, and no default uses it yet.

## If a tapered capsule ever has to travel in a file

Nothing here is built. These are the standard routes, and a tapered capsule would take one of them and not a
VRM extension of this project's own.

- The glTF 2.1 draft has a capsule shape with a radius at each end, at commit
  `8f63bfc62dd12d242f7c77944191725e4086785f` of the glTF repository, file
  `specification/2.1/schema/shape.capsule.schema.json`: `height`, `radiusBottom` and `radiusTop`. A file would
  carry the shape through glTF's own shape and physics mechanisms, on a node, and not through VRM. It's a
  draft, so this waits for it to be final.
- The VRM consortium's `VRMC_springBone_extended_collider` is the standard place for spring bone collider
  shapes beyond the base two. Today it has none that is tapered. If the consortium adds one, that is the route
  for a spring bone collider.

## An earlier mistake worth keeping

A first attempt at colliders seemed to stop every spring from moving. The springs had not stopped. When its
colliders change, the add-on makes its skeleton modifier again, and the new one runs after everything already
on the skeleton. The check read the bones from a modifier of its own that was then no longer last, so it read
them before the springs had moved them. The check's modifier now puts itself last again.

## The checks

Each check has a planted control, which must fail.

- The function agrees with a slow one that tries 10,000 spheres along the axis, to 0.01 mm, on seeded cases.
  Control: the function with `s` left at zero, which is an ordinary capsule.
- With equal radii it agrees with the add-on's ordinary capsule. Control: the capsule's earlier formula, on a
  capsule that isn't 1 m long.
- A pushed point is never inside the shape, and a point outside doesn't move. Control: a push by the smaller
  radius.
- A collider with a second radius, saved and loaded again, has one radius, and the saved text doesn't name
  the second. Control: the first radius, which is stored, is found in the same text.
- The add-on's capsule pushes a tail out on capsules 0.2 m, 1 m and 2 m long. Controls: its two earlier
  formulas.
- On a model, a spring's tail that lies inside the wide end of a tapered collider on the hand is kept out of
  it, and the springs still swing when the wearer is shaken. Control: the narrow radius at both ends.
