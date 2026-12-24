# A tapered capsule collider for spring bones

This page proposes a glTF extension that gives a VRM spring bone collider two radii, one at each end, and says
how the VRM add-on would read, write and collide with it. Read the VRM spring bone specification first.

> Built in the client's copy of the add-on, and not sent to the add-on's own repository. Three choices are
> provisional and may be overruled: the fallback radius, the `height` carried beside `offset` and `tail`, and
> the name. Each is marked where it is made.

## Why

Hair and cloth on an avatar are kept out of the body by colliders. VRM has two: a sphere, and a capsule with one
radius. A body is neither. An upper arm is wider at the shoulder than at the elbow, a thigh wider at the hip
than at the knee, a neck narrower than the chest it joins. A capsule of one radius either leaves a gap at the
wide end, where hair then passes through the body, or stands proud at the narrow end, where hair then floats.
A capsule with a radius at each end fits a limb with one shape.

## The shape

The shape is the capsule of the glTF 2.1 draft, at commit `8f63bfc62dd12d242f7c77944191725e4086785f` of the
glTF repository, file `specification/2.1/schema/shape.capsule.schema.json`. It has three numbers:

| Property       | Meaning                                              |
| -------------- | ---------------------------------------------------- |
| `height`       | The distance between the centres of the two spheres  |
| `radiusBottom` | The radius of the sphere at the -Y end               |
| `radiusTop`    | The radius of the sphere at the +Y end               |

The solid is the convex hull of the two spheres: every sphere whose centre is on the line between the two
centres and whose radius is the straight-line blend of the two radii, and nothing else. Nothing new is defined
here; the extension reuses that shape and its names.

## The extension

The name is `VSEKAI_springBone_tapered_collider`. It goes in the `extensions` of one collider of
`VRMC_springBone`, in the way `VRMC_springBone_extended_collider` does: the collider keeps an ordinary shape
that every reader understands, and the extension holds the better one.

```json
{
  "node": 12,
  "shape": {
    "capsule": { "offset": [0, 0, 0], "tail": [0, 0.26, 0], "radius": 0.066 }
  },
  "extensions": {
    "VSEKAI_springBone_tapered_collider": {
      "specVersion": "1.0-draft",
      "capsule": { "height": 0.26, "radiusBottom": 0.066, "radiusTop": 0.052 }
    }
  }
}
```

The rules:

- The ordinary shape must be a `capsule`. Its `offset` is the centre of the bottom sphere and its `tail` the
  centre of the top sphere, both in the node's space as VRM defines them. The extension does not place the
  shape a second time; it adds the two radii.
- `height` must equal the distance from `offset` to `tail`, to 0.01 mm. It's there so that the object is the
  draft's capsule whole. A reader that finds it different by more than that warns, leaves the extension out,
  and uses the ordinary capsule. Provisional.
- The ordinary capsule's `radius` is the larger of the two radii. A reader that doesn't know the extension then
  gets a collider that never lets hair into the body, at the cost of standing proud at the narrow end, which is
  the lesser fault. Provisional.
- The file lists the name in `extensionsUsed` and never in `extensionsRequired`.
- A radius is zero or more. A top sphere inside the bottom one, or the reverse, is allowed: the shape is then
  the larger sphere.

The name is provisional too. The pinned glTF commit is a draft, and the name is looked at again when the
capsule shape is final.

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

After the push the add-on does what it does today for a sphere: it puts the joint back at its bone's length
from the joint's head. With equal radii, step 4 is the ordinary capsule. With `d` of zero it's the sphere.

Two defects of the add-on's capsule were found, and they come first in the patches because the new shape
would inherit them. The second: the capsule chose its place along the axis from the bone's head, where the VRM
specification collides the joint's tail, so a tail inside one end of a capsule whose bone begins beside the
other end stayed inside. The first: In `vrm_collider.gd` the capsule works out how far along its axis the joint is as
`dot / length`, which is a distance, and compares it with 1 as if it were a share. It's right only for a
capsule one metre long. The share is `dot / length squared`.

## Reading and writing

- The collider resource of the add-on gains one property, the radius at the tail, which is absent for an
  ordinary capsule. A collider with it makes the tapered runtime collider; without it nothing changes.
- Import, in the VRM 1.0 spring bone reader: when the extension is on a capsule collider and its `height`
  agrees, the collider takes `radiusBottom` as its radius and `radiusTop` as its tail radius. Otherwise it
  takes the ordinary capsule.
- Export, in the same file: a collider with a tail radius different from its radius is written as the
  ordinary capsule with the larger radius, plus the extension. A collider with equal radii is written as it
  is today, with no extension.
- The editor's collider outline draws the two end circles at their own radii and the four lines between them.
- VRM 0.x has no capsule collider at all, so nothing is read from or written to it.
- The engine's own tapered capsule, where a build has one, is a physics shape for bodies. Spring bones don't
  go through physics, so the extension doesn't need it and works on any engine the add-on runs on.

## Default sizes

When an avatar has no colliders of its own, the client makes them from the person's stature: a capsule on the
head and on each upper arm, forearm and hand. The sizes come from the sample output of the organisation's
generator of capsules for a parametric body: forty capsules, read at commit
`e03107aeb429fd7e3558a2423585a6290fe56c13` of its repository. That body is 1.99 m tall, and the radii below
are its radii over that height.

| Part      | Radius, as a share of stature |
| --------- | ----------------------------- |
| Head      | 0.0515                        |
| Upper arm | 0.033                         |
| Forearm   | 0.026                         |
| Hand      | 0.019                         |

Each is one radius, the mean over the part, and none is tapered. A second look at the sample showed why: it
gives every bone two overlapping segments, the first 5 mm narrower at its far end and the second 5 mm wider,
on every bone alike. No direction of taper can be read from that, so none is guessed. The generator isn't
brought in, and only these four numbers are used.

## The patches

A series against the add-on at commit `dfadba0`. Each changes only the add-on's files:

1. Correct the capsule's share along its axis.
2. Take the capsule's place along its axis from the joint's tail.
3. Add the pure collision function, with nothing calling it.
4. Add the tail radius to the collider resource, the tapered runtime collider, and its outline.
5. Read the extension.
6. Write the extension.

An earlier attempt at colliders seemed to stop every spring from moving. The springs had not stopped. When its
colliders change, the add-on makes its skeleton modifier again, and the new one runs after everything already
on the skeleton. The check read the bones from a modifier of its own that was then no longer last, so it read
them before the springs had moved them. The check's modifier now puts itself last again.

## The checks

Each check has a planted control, which must fail.

- The function agrees with a slow one that tries 10,000 spheres along the axis, to 0.01 mm, on seeded cases.
  Control: the function with `s` left at zero, which is an ordinary capsule.
- With equal radii it agrees with the corrected ordinary capsule. Control: the uncorrected capsule, on a
  capsule that isn't 1 m long.
- A pushed point is never inside the shape, and a point outside doesn't move. Control: a push by the smaller
  radius.
- A collider written as JSON and read again has the same two radii and the same axis. A whole file through
  the engine's glTF writer and reader is not checked: a VRM 1.0 file does not load outside the editor here.
  Control: the extension dropped on writing.
- The same JSON read with the extension unknown gives a capsule of the larger radius. Control: a fallback of
  the smaller radius.
- A `height` that disagrees with `offset` and `tail` gives the ordinary capsule and a warning. Control: the
  disagreement accepted.
- On a model, a spring's tail that lies inside the wide end of a tapered collider on the hand is kept out of
  it, and the springs still swing when the wearer is shaken. Control: the narrow radius at both ends.
