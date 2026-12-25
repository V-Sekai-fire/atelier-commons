# Interop

This page covers what comes in and what goes out: glTF, VRChat content, and files. Read
[content format](content_format.md) first, and then [inventory](inventory.md), where everything that comes in
lands.

> Decided, not yet built. The web editor writes avatars, and the client takes a VRM avatar in.
> Nothing here brings a world, a prop, or a VRChat package in or out.

## Who owns what

- Scene export is other work, and this plan uses it as it is. The scene exporter,
  `V-Sekai-fire/interactor-scene-bake-guest`, is a program: a call list goes in and a Godot `.scn` comes out,
  and back. It covers scene export only.
- The import and export of glTF, avatars, props, and worlds have no other owner. They're tasks of
  [the plan](CORE.md#the-plan).
- Body and devices have no other owner either. They're tasks of the plan. See
  [avatars and props](avatars_and_props.md).

> Important: A `.scn` file from someone else can carry scripts. It isn't safe to open as it is.

## glTF

- The target is the glTF 2.1 draft, pinned at the `draft-2.1` branch of `KhronosGroup/glTF`, commit
  `8f63bfc62dd12d242f7c77944191725e4086785f`. The pin was read on December 23, 2026, and the commit is dated
  December 8, 2026. The draft is still moving, so moving the pin is a deliberate step.
- Interop means two things. A file this system writes validates against the schemas of that commit. A file
  this system reads is accepted when it validates.
- The schemas are fetched at that commit as a fixed input of the build, and the import and export checks use
  them offline.
- Where an importer that's reused reads only glTF 2.0, the file is written as 2.1, and a 2.0 file is written
  beside it and named as a fallback.
- The interactivity graphs are an extension, not part of the 2.1 core as far as the draft's file list shows.
  The first task that uses the extension pins its revision, from the same repository.

From the draft's file list and commit subjects only, the draft adds or changes: external assets with an
expected scene graph, file entries and file aliases, a third binary container version, unique ids, a node
bounding volume, animatable node visibility, the promotion of existing extensions into the core, gaps in
indexed attribute semantics, refined accessor bounds, and the deprecation of multiple scenes. The
specification text hasn't been read yet. The first task that uses the draft reads it.

## VRChat

- In: one VRChat-style avatar or package is brought in and worn. The prior art is `V-Sekai/unidot_importer`,
  and `V-Sekai-fire/udon2godot` for scripts.
- Out: one avatar or prop goes out in a form that uploads. This work uploads nothing to a third party.
- An entry keeps the terms it came with. An entry whose terms forbid export isn't exported.

## Gates

| Gate                                                                     | Planted control, which must fail       |
| ------------------------------------------------------------------------ | -------------------------------------- |
| An exported file validates against the pinned schemas and round-trips    | A file that breaks a schema is accepted |
| A package brought in arrives as an inventory entry, and a peer sees it worn | A tampered package is accepted       |
| An entry whose terms forbid export is refused                            | With the terms ignored, it's exported  |

## Prior art for interop

None of this is in the tree. Each is in the inventory of prior art.

- A design record on the forms of an asset: OpenUSD inside, and glTF, VRM, or a zipped package for
  transmission. This page hasn't been compared with it. See [content and storage](prior_art_servers.md#content-and-storage).
- OpenUSD read in a guest. See [scene export and bake](prior_art_world.md#scene-export-and-bake).
- A Gaussian splat add-on. See
  [splats, impostors and level of detail](prior_art_engine.md#splats-impostors-and-level-of-detail).
