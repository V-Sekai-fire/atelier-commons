# fabric.md — what the vendor documents about the fabric file, naming a map service, and the module API

Sources, read as data, nothing run. Citations are `file:line`.

* `MetaversalCorp/SneezeDoc` at `11a1670` (2026-12-10), the engine's public documentation: `docs/api/msf/MSF.md`, `CHAIN.md`, `docs/api/scene/FABRIC.md`, `NODE.md`, `SCENE.md`, `docs/api/network/*.md`, `docs/systems/msf.md`, `scene.md`, `wasm.md`, `network.md`, `docs/spec/index.md`, `docs/spec/msf-node-tree.md`, `docs/architecture/sneeze-architecture.md`, `docs/overview/core-concepts.md`, `docs/examples/*.md`, `examples/`.
* `MetaversalCorp/start-fabric` at `650d480` (2026-12-15): `README.md`, `editor-setup.md`, `using-the-editor.md`, `01-basic.json`, `02-start.json`, `03-test.json`, `worker/index.js`.
* Both were fetched again from `raw.githubusercontent.com` on 2026-12-23 into the new directory `scratchpad/docs003/`; every fetched file is byte-identical to the copy under `scratchpad/spec/src/`.
* Three things outside the two repositories are cited because SneezeDoc does not contain the answer and local copies existed: the SDK's API pages (`SneezeSDK/docs/api/FABRIC.md`, `SERVICES.md`), the engine's own note `Sneeze/src/context/msf/MsfFile.md`, and the wiki page `omb.wiki/en/guides/fabric-json` (copy of 2026-12-22 in `scratchpad/omb/`), which `start-fabric/README.md:22` links to. They are marked where used.

---

## 1. The documented fabric (.msf) schema

There are three documented generations of the same file. They do not agree, and no one document says which is current.

### 1.1 SneezeDoc's API and system pages (the oldest)

`docs/systems/msf.md:40`: "An MSF file is a fabric's **manifest**: a JSON document describing the fabric's container name, the WebAssembly modules it loads, the network services it talks to, and an optional successor reference."

`docs/systems/msf.md:49-54`, "the engine reads a fixed set of typed fields":

* "a **container** name"
* "a list of **modules**, each a `{ url, hash }` pair naming a WebAssembly module to fetch and its expected integrity hash"
* "a list of **services**, each a `{ name, type, endpoint, modules }` record describing an external service (for example a websocket game server) the fabric connects to"
* "an optional **successor** reference"
* and, for the primary fabric only, "an optional `primary` block" with a camera pose and lights (`:159`).

`docs/api/msf/MSF.md:277-285`, `MSF::SERVICE`: `sName` "Service name", `sType` "Protocol/type (e.g. `"websocket"`)", `sEndpoint` "Endpoint URL", `aModules` "Names of modules this service uses". `AddService` "Append a service entry to the payload's `services` array" (`:212`). `MSF::MODULE`: `sUrl`, `sHash` "Expected SHA-256 hex digest" (`:287-293`).

Envelope: plain JSON, or a JWS compact serialization with the certificate chain in `x5c` and the payload in the `data` claim (`docs/systems/msf.md:40-45`, `:75-83`). Verification sets a trust level and does not stop loading (`:133-146`).

### 1.2 The examples (SneezeDoc `examples/`, start-fabric `01-basic.json`)

Top-level keys in Proper Case: `Container`, `Services`, `Modules` (each `{ "sUrl": ..., "sHash": ... }`), `Primary` (`Camera`, `Ambient`, `Directional`, `rgbBackground`), `Data` (free; `Data.Scene` is the node tree `map.wasm` reads).

`SneezeDoc/examples/01-stool/stool.json` (whole file):

```json
{
   "Container": "example-stool",
   "Services": [],
   "Modules":
   [
      {
         "sUrl": "wasm/map.wasm"
      }
   ],
   "Data":
   {
      "Scene":
      { "Head": { "Self": "P-?" }, "Name": "Stool", "Resource": { "sReference": "assets/Stool.glb" } }
   }
}
```

Nodes in this generation: `Head.Self` (a class letter, a hyphen, an index or `?`), `Name`, `Type`, `Resource.sReference`, `Transform.Position` / `.Rotation` / `.Scale`, `Bound.Max`, `Properties`, children in `aChildren` (`examples/02-stool-and-bucket/stool-and-bucket.json`; `start-fabric/02-start.json:44-60`).

`Services` here is an empty array, and the text says: "**`Services`** describes the connection settings for outside services that a running module connects to, such as a map or a live data source. This example does not utilize services, so the list is empty. Services are covered in a later example." (`SneezeDoc/examples/01-stool/README.md:109`, the same in `docs/examples/test.md:75`). No later example covers them: examples 02 and 03 also have `"Services": []` (`docs/examples/02-stool-and-bucket.md:48`, `03-signing.md:64`).

### 1.3 start-fabric `02-start.json` and `03-test.json` (the newest statement about `Services`)

`start-fabric/02-start.json:2` (a `"comment"` key, since "The host parser rejects // comments and ignores keys it does not know"):

> "Container is this fabric's runtime name; fabrics that share one share network, storage, cache, and console. Services is a name-keyed object of outside connections (a live map, and so on). {} means none. It must be an object; an array is not looked up."

So `"Services": {}` (`02-start.json:4`, `03-test.json:3`), while `01-basic.json` in the same repository still has `"Services": []`.

Other statements there: `sHash` is "sha256- plus the lowercase SHA-256 of that exact file ... Leave sHash empty to skip the check" (`02-start.json:7`), which differs from SneezeDoc's "SHA-256 hex digest"; "World frame: right-handed, Z-up, metres. +X east, +Y north, +Z up" (`:2`); "`Resource.sReference` currently has a **127-character limit**" (`README.md:20`); `Data` is a "Read-only bag for modules. map.wasm reads one path inside it, Scene." (`02-start.json:45`).

### 1.4 The draft node format (`SneezeDoc/docs/spec/msf-node-tree.md`)

"**Status: DRAFT.**" (line 13). It defines only the node tree, not the top-level keys: "This document defines how map nodes are written in JSON: the node tree inside an MSF fabric file, and the node body that a map service sends to the browser." (`:15-16`).

A node: `sType` (a word such as `planet-system`, `parcel`; any other word is a physical object, `:218-220`), `sSubtype`, `twObjectIx`, `sName` ("At most 47 characters (UTF-16 code units)"), `bFiction`, `sAttachment`, `Resource`, `dp3Position`, `dq4Rotation`, `dd3Scale`, `dd3Bound`, `aChild` (`:130-143`). Z-up, metres, ticks of 1/64 second (`:105-122`). Placement rules (`:222-245`), attachment points (`:400-409`), error handling (`:413-430`). Appendix A maps the older keys of 1.2 (`Head.Self`, `Name`, `Transform`, `Bound.Max`) to these (`:542-610`).

Section 9, "The map-service form" (`:522-538`), whole text of the rule: "A map service sends each node as its own JSON record rather than as one tree. A record is a node exactly as above, with two differences: It has no `aChild`. Instead, an `ObjectHead` group links it into the tree and carries the service's bookkeeping. It has no `twObjectIx` of its own; the head carries it. An update may send only the keys that changed." with `ObjectHead` keys `wClass_Self`, `twObjectIx_Self`, `wClass_Parent`, `twObjectIx_Parent`, `wFlags`, `twEventIz`.

Its "Open items" say what is not built: "the placement rules of section 4.2, and the error handling of section 7" (`:619-621`).

### 1.5 How the generations disagree

| Point | SneezeDoc API pages | Examples | start-fabric 02 / 03 | Draft format | Version-003 service output |
|---|---|---|---|---|---|
| top-level key case | `container`, `services`, `modules`, `primary` | `Container`, `Services`, `Modules`, `Primary`, `Data` | the same | not covered | — |
| `Services` | array of `{ name, type, endpoint, modules }` | `[]` | object keyed by name; "an array is not looked up" | not covered | — |
| module hash | SHA-256 hex | absent | `sha256-` + hex | not covered | — |
| node keys | — | `Head.Self`, `Name`, `Transform`, `Bound.Max`, `aChildren` | the same | `sType`, `sName`, `dp3Position`, `dd3Bound`, `aChild` | `bType`, `bSubtype`, `wsName`, `dp3Position`, `dd3Bound` |
| head of a service record | — | — | — | flat `wClass_Self`, `twObjectIx_Self`, ... | nested `ObjectHead.Parent` / `.Self` |
| bound | — | "Bound.Max is [width, depth, height]" (`02-start.json:54`) | the same | "half-widths" (`:142`) | full widths, origin at the bottom (`MSF_Map_Db/Docs/Core-Concepts.md:85`) |

Dates: SneezeDoc 2026-12-10; start-fabric 2026-12-15; the database and service 2026-12-23. The newest statement on each row is the rightmost one that has an entry. The engine source read in `artemis_client.md` agrees with start-fabric 02 on `Services` (an array is dropped on load, `artemis_client.md` 1.1).

---

## 2. How a fabric is documented to name a map service

Not in SneezeDoc, and not in start-fabric beyond the one sentence of 1.3. The documentation that does say it:

**The engine's note** (`Sneeze/src/context/msf/MsfFile.md:71`, outside SneezeDoc): "`Services` is a **name-keyed JSON object** in the payload (not an array): each key is a service name and its value is a free-form object carrying whatever fields the fabric author chose (a map service, for example, uses `sNamespace`, `sService`, `sConnect`, `bAuth`, `sRootUrl`, `wClass`, `twObjectIx`)." Its example: `msf.Service_Add ("Map", nlohmann::json {{"sNamespace", "com.example.game"}, {"sService", "websocket"}, {"sConnect", "wss://rt.example.com/game"}});` (`:61`).

**The SDK** (`SneezeSDK/docs/api/SERVICES.md:3-5`): "A service is a discrete unit of functionality the fabric author declared in the manifest's `Services` block ... addressed by service *name* (`"Map"`) ... A service object may carry **any fields the fabric author chose**".

So the documented shape is

```json
"Services": { "Map": { "sNamespace": "...", "sService": "...", "sConnect": "...", "bAuth": false, "sRootUrl": "...", "wClass": 73, "twObjectIx": 1 } }
```

with the name `Map` a convention of the examples, not a rule.

What the values must be is not documented consistently. The two documented examples give `"sService": "websocket"`, `"sConnect": "wss://rt.example.com/game"` (`MsfFile.md:61`) and `.Service ("rmap").Connect ("wss://map.rp1.com")` (`SneezeSDK/docs/api/FABRIC.md:27`). The client code reads `sConnect` as `key=value;` pairs and accepts only the service id `Socket.IO` (`artemis_client.md` 1.2, 3.1), and the stock service's `/fabric/` page writes `"sService": "MVIO"` under a top-level key `map` (`service.md` 7.5). No document gives a value set that the code accepts. This stays as `artemis_client.md` found it: the working values are known only from the client's source.

The wiki's fabric guide says only: "Services — Connection settings for outside services (maps, live data). Empty here." and "Large worlds (millions of nodes) load nearby nodes from a map service instead. The field names stay the same — only where the tree comes from changes." (`omb.wiki/en/guides/fabric-json`, section "What each top-level part is for" and the format note of example 2). The second sentence is not true of version-003, whose service records use `bType` / `wsName` and not the file's `Type` / `Name` or the draft's `sType` / `sName`.

The architecture document states the role without the form: "Every spatial fabric has one required component: the map service." (`SneezeDoc/docs/architecture/sneeze-architecture.md:159`).

---

## 3. The module API for maps

### 3.1 As SneezeDoc documents it (older ABI)

`docs/systems/wasm.md:108-118`: host functions are "grouped under a module name the guest imports from (`Console`, `Storage`, `Scene`, `Timer`)". "**Scene** (12 functions)": `Node_Root`, `Node_Open`, `Node_Map`, `Node_Panel`, `Node_Close`, and the mutators `Node_Position`, `Node_Scale`, `Node_Bound`, `Node_Color`, `Node_Name`, `Node_Radius`, `Node_Texture`. "`Node_Map` ... given a dot-separated path argument, it reads a node tree out of the fabric's verified MSF `data` block (the generic `map.wasm` passes its hardcoded `"scene"`...) and builds the entire node graph host-side in one call, a stand-in for a map service injecting nodes".

The example module (`SneezeDoc/examples/wasm/map/src/lib.rs:26-30`, `:42`): "This module owns no scene data. On Open it hands the fabric over to the browser's map-managed path: a single call to Scene.Node_Map ... This stands in for a real map service until network connectivity to one is built in." with the import `fn Node_Map (twFabricIx: u64, dwOffset: u32, dwLength: u32) -> u64;` from module `Scene`.

SneezeDoc does not contain the names `Node_Map_Service`, `Node_Map_Service_Ex` or `Node_Map_Data` anywhere, nor `subscribe`, `recover`, `refresh`, `Socket.IO`, `sService` or `sConnect`. `docs/api/scene/FABRIC.md`, `NODE.md` and `SCENE.md` document the engine's C++ classes and say nothing of a map service. `docs/api/network/*.md` document the file cache and fetches (`CACHE`, `FILE`, `IFILE`, `NETWORK`), not a service connection.

### 3.2 As the SDK documents it (current ABI; outside SneezeDoc)

`SneezeSDK/docs/api/FABRIC.md:7-10`: "There are two ways to fill a fabric, and they are mutually exclusive per fabric: **Guest-assigned** - the module builds the node tree itself with `Node_Root` / `Node_Open` / `Node_Close` (or `Node_Map_Data` to build a subtree from the manifest's `Data` block) ... **Browser-assigned** - the module hands the fabric to a map service with `Node_Map_Service` / `Node_Map_Service_Ex`, and the browser drives the node tree from that service. **After a map-service call the module no longer mutates the fabric's nodes directly.**"

* `Node_Map_Service (&self, pService: &MAP_SERVICE) -> bool` — "Connects a map service from a caller-filled `MAP_SERVICE` ... the raw 592-byte wire struct" (`:14-22`).
* `Node_Map_Service_Ex (&self, sName: &str) -> bool` — "Connects a map service the **host** reads from the fabric's `Services[name]`" (`:33-41`); example `pHost.Fabric ().Node_Map_Service_Ex ("Map");` (`:45`).
* `Node_Map_Data (&self, sPath: &str) -> NODE` — "read a node description from the fabric's `Data` block at `sPath` and build the entire subtree" (`:50-58`); example `Node_Map_Data ("Scene")` (`:62`).
* `SERVICES::Has (sName)`, `SERVICES::Get (sName)` return the named service's JSON text (`SERVICES.md:11-47`).

The two generations differ: SneezeDoc's `Scene.Node_Map (fabric, path)` is the SDK's `Node_Map_Data (path)`; the SDK adds the two service calls and uses one import in place of four module names (`artemis_client.md` section 5).

---

## 4. Does any documented example use a map service

No.

* SneezeDoc: all three examples have `"Services": []` and build their scene from `Data.Scene` through `map.wasm` (`examples/01-stool/stool.json`, `02-stool-and-bucket/stool-and-bucket.json`, `03-signing/signed-stool-and-bucket.json`); the promised "later example" for services does not exist.
* start-fabric: `01-basic.json` `"Services": []`; `02-start.json` and `03-test.json` `"Services": {}`, "{} means none". All three run `modules/map.wasm`, which "holds no scene of its own: on open it asks the host to read Data.Scene and build that tree" (`02-start.json:7`). `worker/index.js` is the editor's save path to GitHub and has nothing about services. `editor-setup.md` and `using-the-editor.md` are about the editor only.
* The SDK pages give one-line calls (`Node_Map_Service_Ex ("Map")`) with no fabric to go with them, and their example values are not ones the client code accepts (section 2).
* The stock service's own `/fabric/` page names a service, in a form the Sneeze client does not read (`service.md` V9).

So a fabric that reaches a version-003 map service is documented nowhere end to end. It has to be assembled from: `Services` as a name-keyed object (start-fabric 02), the field names (`MsfFile.md:71`), the `Socket.IO` id and the `secure=...;server=...;port=...` grammar (client source), and a module that calls `Node_Map_Service_Ex` (SDK), which the published `map.wasm` does not.

---

## 5. Is anything here a normative specification

No. The one document titled a specification is `SneezeDoc/docs/spec/msf-node-tree.md`, a draft of the node tree, whose seventeen-line map-service section does not match what the version-003 service sends or what the client reads (1.5). There is no schema file, no versioned format identifier in a fabric, and no specification of the top-level fabric keys: `Container`, `Services`, `Modules`, `Primary`, `Data` are documented only by examples and by the comment strings in `start-fabric/02-start.json`. Details in `service.md` section 12.3.

---

## 6. Checklist

| File | Covered |
|---|---|
| SneezeDoc `docs/api/msf/MSF.md` | covered (1.1) |
| SneezeDoc `docs/api/msf/CHAIN.md` | searched: X.509 chain validation; no statement about services or the wire |
| SneezeDoc `docs/api/scene/FABRIC.md`, `NODE.md`, `SCENE.md` | searched: engine classes; no map-service statement (3.1) |
| SneezeDoc `docs/api/network/CACHE.md`, `FILE.md`, `IFILE.md`, `NETWORK.md`, `index.md` | searched: file fetching and cache; no service connection (3.1) |
| SneezeDoc `docs/systems/msf.md`, `wasm.md` | covered (1.1, 3.1) |
| SneezeDoc `docs/systems/scene.md`, `network.md`, `docs/architecture/fabric-loading.md` | searched for map-service, `Services`, subscribe, recover, refresh: none |
| SneezeDoc `docs/spec/index.md`, `docs/spec/msf-node-tree.md` | covered (1.4, 5) |
| SneezeDoc `docs/architecture/sneeze-architecture.md` | covered for the RMAP and map-service statements only (2; `service.md` 12.3) |
| SneezeDoc `examples/` and `docs/examples/` | covered (1.2, 4) |
| SneezeDoc `examples/wasm/map/src/lib.rs` | covered (3.1) |
| start-fabric `README.md`, `editor-setup.md`, `using-the-editor.md` | covered (1.3, 4) |
| start-fabric `01-basic.json`, `02-start.json`, `03-test.json` | covered (1.2, 1.3, 4) |
| start-fabric `worker/index.js` | read: GitHub save proxy for the editor; nothing on fabrics' services |
| `SneezeSDK/docs/api/FABRIC.md`, `SERVICES.md`; `Sneeze/src/context/msf/MsfFile.md`; wiki `guides/fabric-json` | used where SneezeDoc is silent (2, 3.2); outside the two named repositories |
