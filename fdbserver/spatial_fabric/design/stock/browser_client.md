# Sneeze / Artemis: from a fabric file to calls on a map service

Read from public source on 2026-12-22. Everything below is quoted from code unless marked **INFERRED**.
Local copies of every file cited are under
`C:\Users\ernest.lee\AppData\Local\Temp\claude\s\205688832927\scratchpad\spec\src\<repo>\`.

## Repositories read (all `github.com/MetaversalCorp/<repo>`, branch `main` unless noted)

| Repo | Role | Head read |
|---|---|---|
| `Sneeze` | the engine (MSF parse, scene, wasm host, network) | 26350bd, 2026-12-22 |
| `RMAP` | C++ "realtime model access" library; holds the Socket.IO service client (`RMAP_Svc_SocketIO`) | 8ab66de, 2026-12-21 |
| `Map` | RMAP plugin: the map models and their Socket.IO sources (`RMRoot:update` and so on) | b397be6, 2026-12-20 |
| `SneezeSDK`, `SneezeSDK_Rust`, `SneezeSDK_AS`, `SneezeSDK_CPP` | the wasm guest ABI and SDKs | 2026-12-22 |
| `start-fabric` | sample fabrics and the published `map.wasm` | 2026-12-15 |
| `MSF_Map_Svc` | the stock Node server (same as the local `stock\svc`) | 9625b5c, 2026-04-21 |
| `MSF_Map_Db` | stock database; branch `version-003` (2026-12-20) differs from `main` (2026-10-07), see section 4.5 | |
| `Rubidium` | public browser shell on Sneeze | 2026-12-22 |
| `socketio/socket.io-client-cpp` @ `3b7be7e4173b5bdeed393966e3274f65d513a280` | the Socket.IO library both Sneeze and RMAP pin | |

The map-service client code **is public**: it is `RMAP/RMAP_Svc_SocketIO` plus `Map/src/Source_IO_*.cpp`, driven by
`Sneeze/src/context/scene/MapSvc.cpp`. Artemis itself has no public repository (the public shell is Rubidium), so whether a
given Artemis release binary contains today's `main` is **unknown**.

---

## 1. The fabric file (MSF)

### 1.1 Top-level keys the client reads

| Key | Shape | Consumer |
|---|---|---|
| `Container` | string | `Sneeze/src/context/msf/MsfFile.cpp:24` `#define MSF_KEY_CONTAINER "Container"`, read at `:383-389`; becomes the container identity in `Sneeze/src/context/Context.cpp:108` |
| `sSuccessor` | string | `MsfFile.cpp:25`, `:398-404` (successor fingerprint) |
| `Services` | **object keyed by service name**; each value a free-form object | `MsfFile.cpp:26`, `:430-465`; `Sneeze/src/deps/wasm/HostFunctions.cpp:52` `#define PAYLOAD_KEY_SERVICES "Services"` |
| `Modules` | array of `{ "sUrl": string, "sHash": string }` | `MsfFile.cpp:27-29`; fetched in `Sneeze/src/context/scene/Fabric.cpp:135-146` |
| `Primary` | `{ Camera{dp3Position,dq4Rotation}, rgbBackground, Ambient{fBrightness,rgbColor}, Directional{fBrightness,rgbColor,dq4Rotation}, Celestial{fSpread,fTimeScale,fTrailLength,ttNow,sNow} }` | `Sneeze/src/context/scene/Scene.cpp:43-60`; applied only for the primary fabric (`Scene.cpp:534-535`) |
| `Data` | free-form; read by modules on demand, and by the host for `Node_Map_Data` | `HostFunctions.cpp:48` `#define PAYLOAD_KEY_DATA "Data"` |

Unknown keys are ignored (the payload is kept as raw `nlohmann::json`, `MsfFile.cpp:140`).

An older format is still converted on load (`Scene.cpp:521`, `Msf_Convert`), scheduled for removal "on or after March 31, 2027"
(`Sneeze/src/context/msf/MsfFile.md:122-140`). One conversion matters here:

`Sneeze/src/context/msf/MsfConvert.cpp:977-982`
```cpp
if (itServices != jOut.end ()  &&  itServices->is_array ())
{
   if (!itServices->empty ())
      Note_Add (Report.aNote, "Services list of " + ... + " entries dropped (Services is an object keyed by service name)", "Services");
   *itServices = ORDERED_JSON::object ();
```
So `"Services": []` (as in `artemis.msf.json`) becomes `{}`; an array of services is **dropped**, never looked up.

### 1.2 A `Services` entry

`Sneeze/src/context/msf/MsfFile.md:71`:
> `Services` is a **name-keyed JSON object** ... a map service, for example, uses `sNamespace`, `sService`, `sConnect`, `bAuth`, `sRootUrl`, `wClass`, `twObjectIx`.

The code that consumes it, `Sneeze/src/deps/wasm/HostFunctions.cpp:671-685`:
```cpp
static void Map_Service_From_Json (const nlohmann::json& jService, SNEEZE_ABI_MAP_SERVICE& svc)
...
if (jService.contains ("sNamespace")  &&  jService["sNamespace"].is_string  ())   Field_Set (svc.sNamespace, ...
if (jService.contains ("sService"  )  &&  jService["sService"  ].is_string  ())   Field_Set (svc.sService,   ...
if (jService.contains ("sConnect"  )  &&  jService["sConnect"  ].is_string  ())   Field_Set (svc.sConnect,   ...
if (jService.contains ("sRootUrl"  )  &&  jService["sRootUrl"  ].is_string  ())   Field_Set (svc.sRootUrl,   ...
if (jService.contains ("bAuth"     )  &&  jService["bAuth"     ].is_boolean ())   svc.bAuth      = ...
if (jService.contains ("wClass"    )  &&  jService["wClass"    ].is_number  ())   svc.wClass     = ...
if (jService.contains ("twObjectIx")  &&  jService["twObjectIx"].is_number  ())   svc.twObjectIx = ...
```
Type rules are strict: a string `"70"` for `wClass` or a number for `bAuth` is silently skipped.
Field sizes (`SneezeSDK/include/sneeze_abi.h:559-570`): `sNamespace[32]`, `sService[32]`, `sConnect[256]`, `sRootUrl[256]`,
each truncated to size-1 bytes.

What each field does afterwards (`HostFunctions.cpp:687-711`, `Sneeze/src/context/scene/MapSvc.cpp:47-61`):

| Field | Use |
|---|---|
| `sNamespace` | RMAP namespace name; only a label and a cache key. `MapSvc.cpp:58` `pCore->Require ("Map", sService, sNamespace)` then `LnG_Open (sNamespace, sService, sConnect, "")` |
| `sService` | RMAP service id. Must equal the id of an installed service class that the `Map` plugin has a package for. For Socket.IO that id is the literal **`Socket.IO`**: `RMAP/RMAP_Svc_SocketIO/src/Service.cpp:95` `return new FACTORY ("Socket.IO");` and `Map/src/Package_IO.cpp:86` `return new FACTORY ("Socket.IO", "Map", aService, aModel, aSource);`. Matching is exact string compare: `RMAP/RMAP/src/Plugin.cpp:183` `if (pFactory_Package->sID_Service ().compare (sID_Service) == 0)`. The other id is `Statabase` (binary protocol, `Map/src/Package_SB.cpp:82`). |
| `sConnect` | `key=value;key=value` string, not a URL (section 3) |
| `wClass`, `twObjectIx` | the object the map view is rooted at: 70 root, 71 celestial, 72 terrestrial, 73 physical (`Map/include/Map/Map_Object.h:20-23`) |
| `sRootUrl` | only logged (`HostFunctions.cpp:702`); **not passed** to `CreateMapSvc` (`:710`) |
| `bAuth` | only logged (`:703`); no login is ever attempted (section 4.2) |

Caution, **INFERRED**: the documentation examples use other values (`MsfFile.md:61` `"sService", "websocket"`, `"sConnect", "wss://rt.example.com/game"`;
`SneezeSDK/docs/api/FABRIC.md:27` `.Service ("rmap").Connect ("wss://map.rp1.com")`) and the stock server's own `/fabric/` page emits
`"sService": "MVIO"` (`MSF_Map_Svc/svc/mapbase.js:104`). None of those strings is a service id in the C++ RMAP, so with them
`Require` installs no package, `Service_Open` finds no service class and `LnG_Open` returns null: no connection, and no error beyond
`m_pLnG` staying null (`MapSvc.cpp:56-60`). I did not find a public fabric that carries a working `Services.Map`.

### 1.3 Minimal fabric for a map service

```json
{
   "Container": "map-test",
   "Services": {
      "Map": {
         "sNamespace": "test/map",
         "sService":   "Socket.IO",
         "sConnect":   "secure=true;server=map.example.com;port=443",
         "bAuth":      false,
         "sRootUrl":   "https://map.example.com",
         "wClass":     70,
         "twObjectIx": 1
      }
   },
   "Modules": [
      { "sUrl": "modules/mapsvc.wasm" }
   ]
}
```
This is assembled from the code above; it has **not been run**. Three conditions for it to show anything:

1. `modules/mapsvc.wasm` must be a module that calls `Node_Map_Service_Ex ("Map")` (section 5). The published `map.wasm` does not.
2. `server=` and `port=` must both be given (section 3).
3. With `wClass` 70 only **celestial** children of the root become nodes (section 4.4). To show physical objects, root the view at
   a terrestrial (`"wClass": 72`) or physical (`"wClass": 73`) object, as the stock server's own default does
   (`MSF_Map_Svc/svc/mapbase.js:143` `this.GenerateMSF (req, res, 73, 1);`).

---

## 2. Service-backed objects versus inline data; what triggers the connection

There is **no per-node reference** to a service. A fabric is filled one of two mutually exclusive ways
(`SneezeSDK/docs/api/FABRIC.md:7-10`, `HostFunctions.cpp:726-728`):

- inline: the module calls `Node_Map_Data ("Scene")` and the host builds the tree from `Data.Scene`;
- service: the module calls `Node_Map_Service` (a filled 592-byte struct) or `Node_Map_Service_Ex (name)` (host reads `Services[name]`).

The trigger for a Socket.IO connection is that guest call, nothing in the JSON alone:

`HostFunctions.cpp:774-799`
```cpp
case kSNEEZE_ABI_METHOD_FABRIC_NODE_MAP_SERVICE_EX:
...
if (jPayload.is_object ()  &&  jPayload.contains (PAYLOAD_KEY_SERVICES)  &&  jPayload[PAYLOAD_KEY_SERVICES].is_object ()  &&  jPayload[PAYLOAD_KEY_SERVICES].contains (sName))
{
   SNEEZE_ABI_MAP_SERVICE svc;
   Map_Service_From_Json (jPayload[PAYLOAD_KEY_SERVICES][sName], svc);
   Map_Service_Connect (pContainer, twFabricIx, svc, pFabric);
```
`Map_Service_Connect` logs `"Map service connect (fabric N): namespace=... service=... connect=... rootUrl=... auth=... class=... objectIx=... fingerprint=..."`
under tag `FABRIC` (`:697-708`) and calls `pContainer->CreateMapSvc (...)` (`:710`), which makes one `MAPSVC` per container, first one wins
(`Sneeze/src/context/Container.cpp:583-591`).

The only node-level reference to something outside the fabric is an attachment point: a node with `Type.bSubtype == 255` and a
`Resource.sReference` spawns a child **fabric** from that URL (`Sneeze/src/context/scene/Node.cpp:241-247`).

---

## 3. The connection

### 3.1 `sConnect` grammar

`RMAP/RMAP/src/base/Service.cpp:63-94`: `pConnect = UTILS::Decode (sConnect);` then keys `secure` (`== "true"`), `server`
(`host` or `host:port`), `port` (overrides). `RMAP/RMAP_Svc_SocketIO/src/Service.cpp:24` also reads `session`.
`UTILS::Decode` (`RMAP/RMAP/src/Utils.cpp:74-119`) splits on `;` then `=`, lower-cases and trims keys, trims values, `\` escapes.
`wPort` defaults to 0 (`Service.cpp:65`).

The stock server prints the same grammar: `MSF_Map_Svc/svc/mapbase.js:105`
`"sConnect": "secure=true;server=<host>;port=<port>;session=RP1"`.

### 3.2 URL actually dialled

`RMAP/RMAP_Svc_SocketIO/src/Control.cpp:41-42`
```cpp
sEndPoint = (pNetSettings->bSecure ? "wss" : "ws");
sEndPoint += "://" + pNetSettings->sHost + ":" + std::to_string (pNetSettings->wPort);
```
`RMAP/RMAP_Svc_SocketIO/src/Net.cpp:402` `m_pClient->connect (sEndPoint);` (a default-constructed `sio::client`, `:300`; no query,
no headers, no auth).

socket.io-client-cpp then rebuilds the URL, `src/internal/sio_client_impl.cpp:244-265` at the pinned commit:
```cpp
#if SIO_TLS
            ss<<"wss://";
#else
            ss<<"ws://";
#endif
...
const std::string path(uo.get_resource() == "/" ? "/socket.io/" : uo.get_resource());
ss<<":"<<uo.get_port()<<path<<"?EIO=4&transport=websocket";
if(m_sid.size()>0){ ss<<"&sid="<<m_sid; }
ss<<"&t="<<time(NULL)<<queryString;
```
Result: **`wss://<host>:<port>/socket.io/?EIO=4&transport=websocket&t=<unix seconds>`**. WebSocket only, no HTTP long-polling
first, Engine.IO protocol 4. No path can be configured (RMAP never appends one).

### 3.3 TLS is always on; the certificate is not checked

- Both Sneeze and RMAP build the TLS variant: `Sneeze/deps/socketio.cmake:3-4` "Built into a static sioclient_tls";
  upstream `CMakeLists.txt:111` `target_compile_definitions(sioclient_tls PRIVATE -DSIO_TLS)`. With `SIO_TLS` the scheme written
  is `wss://` whatever `secure=` says (quote above). So `secure=false` still dials TLS: **plain `ws://` / `http://` cannot be used
  for the map service.** (`secure` only changes RMAP's own label and cache key.)
- TLS library: BoringSSL on every platform, **not Schannel** (`RMAP/README.md:76-77` "socket.io-client-cpp's TLS path has no
  Schannel backend, so it uses BoringSSL on every platform").
- Trust: the TLS context sets no verify mode and loads no CA, `sio_client_impl.cpp:628-642`:
  ```cpp
  context_ptr ctx = context_ptr(new  asio::ssl::context(asio::ssl::context::tls));
  ctx->set_options(asio::ssl::context::default_workarounds | asio::ssl::context::no_tlsv1 | asio::ssl::context::no_tlsv1_1 | asio::ssl::context::single_dh_use,ec);
  return ctx;
  ```
  **INFERRED** from that: the server certificate is not verified (default mode is verify-none), so a self-signed certificate is
  accepted. TLS 1.0 and 1.1 are refused. SNI is sent: websocketpp 0.8.2 `transport/asio/security/tls.hpp:239-243`
  `SSL_set_tlsext_host_name(...)` for clients.
- Contrast: the separate guest-facing sockets (`Sneeze/src/sneeze/network/Socket.cpp`) do verify, against an embedded Mozilla
  bundle (`Sneeze/src/sneeze/network/Network.md` "TLS uses BoringSSL through asio, verifying against the same embedded Mozilla CA
  bundle curl uses (`g_szCaCertPem`), with hostname verification on"). That is not the map-service path.

### 3.4 Headers

No `Origin`, no cookies, no extra headers (`m_http_headers` is empty, `sio_client.cpp:77-80` `m_impl->connect(uri, {}, {}, {})`).
websocketpp 0.8.2 adds `Upgrade: websocket`, `Connection: Upgrade`, `Sec-WebSocket-Version: 13`, `Host: host:port`,
`Sec-WebSocket-Key` (`processors/hybi13.hpp:244-269`) and `User-Agent: WebSocket++/0.8.2` (`version.hpp:57`,
`impl/connection_impl.hpp:1456-1458`). A server that requires an `Origin` header will reject this client.

### 3.5 Handshake and port

- Server must send the Engine.IO open packet with `sid`; `pingInterval` / `pingTimeout` default to 25000 / 60000 when missing
  (`sio_client_impl.cpp:500-530`); missing `sid` closes with "Handshake error".
- Client sends Socket.IO CONNECT for namespace `/` with no auth payload (`sio_socket.cpp:287-296`), waits 20 s for the reply.
  Emits made before the reply are queued and flushed on connect (`sio_socket.cpp:316-338`, `:508-530`).
- **INFERRED**: with no `port=` the endpoint is `wss://host:0`, which websocketpp's URI parser rejects
  (`uri.hpp:157-160`, port 0 is an error). Always give the port, including 443.

### 3.6 Reconnect

RMAP's own reconnect is commented out (`RMAP_Svc_SocketIO/src/Source_IO_Session.cpp:208-231`, the `setTimeout` lines).
The `sio::client` default still applies: unlimited attempts, 5 s growing by 1.5x to 25 s
(`sio_client_impl.cpp:39-41`, `:367-368`). On every (re)open RMAP re-sends `subscribe` for each object it holds:
`Net.cpp:321` `m_pIControl->SocketConnect_Complete (true, false);` then `Control.cpp:350-351`
`if (bVoluntary == false && bLoggedIn == false) pSubscription->Subscribe_Aux ();`. It does **not** re-send the `:update` calls.

---

## 4. Events

### 4.1 Wire shape of every emit

`RMAP_Svc_SocketIO/src/Net.cpp:251-257`
```cpp
std::string sRequest = m_pIAction->GetRequestEx ();
m_pClient->socket ()->emit ( m_pIAction->GetAction (), sRequest, [&](message::list const& msg) { ...
```
- One argument, and it is a **string holding JSON text** (`Client.cpp:154` `return jRequest_Out.dump ();`), not an object:
  `42<id>["RMRoot:update","{\"twRMRootIx\":1}"]`. The stock server accepts both (`@metaversalcorp/mvsf` `server.js:203-214`,
  `typeof pDataIn === "string"` then `JSON.parse`).
- Every emit asks for an acknowledgement. Ack ids start at 1 and are global to the process.
- The ack's first argument must be an **object** (or array); it is converted by `createJson` (`Net.cpp:145-234`), which drops
  nulls and binary. A string ack is ignored (`createJson` handles only array and object flags).
- Success test: `Client.cpp:174` `return (m_pImpl->m_jOut["nResult"] == 0);`.

### 4.2 No login

`MapSvc.cpp:58` passes an empty session: `LnG_Open (sNamespace, sService, sConnect, "")`. `RMAP/RMAP/src/LnG.cpp:147-163`
`Login_Call` does nothing when the session string is empty, and the only session source in the Map package is
`Socket.IO:Session_Null` (`Map/src/Package_IO.cpp:78`), whose `Login_Request` returns `NULL`
(`RMAP_Svc_SocketIO/src/Source_IO_Session_Null.cpp:84-87`). **No `login` event is ever emitted.** The server must serve
anonymous reads.

### 4.3 Order after connecting

On the socket opening, the LnG reaches `LOGGEDOUT`, `MAPSVC::ReadyStateEx` runs (`MapSvc.cpp:172-194`), logs
`"Open Model ROOT: <ix>"` under tag `MAPSVC`, and opens the model named by `wClass`:

| `wClass` | model | index field |
|---|---|---|
| 70 | `RMRoot` | `twRMRootIx` |
| 71 | `RMCObject` | `twRMCObjectIx` |
| 72 | `RMTObject` | `twRMTObjectIx` |
| 73 | `RMPObject` | `twRMPObjectIx` |

Opening a model attaches its source. `Map/src/Source_IO_RMRoot.cpp:389-405`:
```cpp
bool bResult = IO_OBJECT::Attach ();          // -> Object_Subscribe -> emit "subscribe"
if (bResult)
{
   ... Request ("UPDATE") ... pRequest["twRMRootIx"] = pModelIO->twObjectIx ();
   pIAction->Send (this->m_pImpl, 0, 0);       // -> emit "RMRoot:update"
```
`IO_OBJECT::Attach` is `RMAP_Svc_SocketIO/src/Source_IO_Object.cpp:252-267`; the subscribe emit is
`RMAP_Svc_SocketIO/src/Subscription.cpp:355-372` with template `:113-121`. The same pattern for the other classes:
`Map/src/Source_IO_RMCObject.cpp:626-642`, `Source_IO_RMTObject.cpp:505-521`, `Source_IO_RMPObject.cpp:374-390`.

So the first events, in order, for `wClass` 70, `twObjectIx` 1:

1. `subscribe` `"{\"twObjectIx\":1,\"wClass_Object\":70}"`
2. `RMRoot:update` `"{\"twRMRootIx\":1}"`
3. when the ack of 2 has been applied, for each child the client keeps (section 4.4), in server order:
   `subscribe` `"{\"twObjectIx\":<ix>,\"wClass_Object\":71}"` then `RMCObject:update` `"{\"twRMCObjectIx\":<ix>}"`
   (`MapSvc.cpp:346-381` `OpenChild`: each new child is `Model_Open`'d at once).
4. Deeper tiers only on proximity: the compositor calls `Expand` for a node in view, which re-uses the child's open model and
   enumerates its children when that model is ready (`MapSvc.cpp:432-479`). Each newly enumerated child again produces
   `subscribe` + `RM?Object:update`.
5. `unsubscribe` `"{\"twObjectIx\":<ix>,\"wClass_Object\":<class>}"` when a node is collapsed or closed
   (`Subscription.cpp:377-419`). The ack of `subscribe` / `unsubscribe` is not inspected (`Subscription.cpp:238-307`, body commented
   out), but the callback is still required to arrive for the action to be released.

The model name comes from the object's class (`MapSvc.cpp:16-29`); `RMRoot:update` is only sent for the root object.
Many other actions are declared (`RMCObject:search`, `:info`, `:name`, `:transform`, `RMRoot:rmcobject_open`, ...;
`Map/src/Source_IO_RM*.cpp`) but nothing in Sneeze calls them. The viewer is read-only: `subscribe`, `unsubscribe`, four `:update`.

### 4.4 Which children become nodes

`MapSvc.cpp:206-225`
```cpp
case RMAP::MAP::MAP_OBJECT_CLASS_ROOT:         pRMXSub->Child_Enum ("RMCObject", ...);  break;
case RMAP::MAP::MAP_OBJECT_CLASS_CELESTIAL:    Child_Enum ("RMCObject"...); Child_Enum ("RMTObject"...); break;
case RMAP::MAP::MAP_OBJECT_CLASS_TERRESTRIAL:  Child_Enum ("RMTObject"...); Child_Enum ("RMPObject"...); break;
case RMAP::MAP::MAP_OBJECT_CLASS_PHYSICAL:     Child_Enum ("RMPObject"...); break;
```
Under a root only celestial children are opened, even though the stock `get_RMRoot_Update` also returns the root's terrestrial
and physical children. A node is created only once the model is `RECOVERED` (`RMAP/RMAP/src/base/Model_Object.cpp:113-115`).

### 4.5 What the acknowledgement of `RM?:update` must contain

`Map/src/Source_IO_Object.cpp:241-310`:
```cpp
if (jResponse["aResultSet"].is_array () && jResponse["aResultSet"].size () > 0 && jResponse["aResultSet"][0].is_array () && jResponse["aResultSet"][0].size () > 0 && Object_Parse (jResponse["aResultSet"][0][0], jObject))
   jResult["Parent"] = jObject;
...
for (size_t i = 1; i < jResponse["aResultSet"].size (); i++)   // every later result set: rows of children
...
ordered_json jSelf = jResult["Parent"]["ObjectHead"]["Self"];
... pObjectBank->Get (NULL, jSelf["twObjectIx"].get<uint64_t> ()) ... pObject->Recovering (); pClientIO->Object_Recover (jResult["Parent"]); ... children ... pObject->Recovered ();
```
- `nResult` must be `0`.
- `aResultSet` is an array of arrays of rows. Row `[0][0]` is the object itself; every row of sets `1..n` is a child.
- Each row is `{ "Object": "<JSON text>" }`; `Object` must be a **string** (`Object_Parse`, `:221-239`: `it->is_string ()`).
- Rows whose text does not parse are skipped.
- The object at `[0][0]` must be the one that was opened (its `ObjectHead.Self` is looked up in the client's object bank); if it is
  not, the whole response is dropped silently and the model never becomes ready.

`ObjectHead` inside the `Object` text, `RMAP_Svc_SocketIO/src/Client.cpp:371-382`:
```cpp
ordered_json jHead = jData["ObjectHead"];
if (jHead["Parent"]["wClass"].is_number_integer ()  &&  jHead["Parent"]["twObjectIx"].is_number_integer ()  &&  jHead["Self"]["wClass"].is_number_integer ()  &&  jHead["Self"]["twObjectIx"].is_number_integer ()  &&  jHead["wFlags"].is_number_integer ()  &&  jHead["twEventIz"].is_number_integer ())
```
All six must be integers or the object is skipped. `wFlags` is masked with 0x30 and must then be exactly `0x10` (partial) or
`0x20` (full), else the object is ignored (`RMAP/RMAP/src/mem/Mem.cpp:269-271`). The stock procedures send `0x20` for the object
itself and `0x10` for children (`MSF_Map_Db@version-003/MySQL/Procedures/RMPObject/call_RMPObject_Select.sql:30-33`).
The parent given in a child's head must be the opened object, since children are found through it.

Body fields read (all optional, all at the top level of the `Object` text beside `ObjectHead`):

| Class | Fields | Source |
|---|---|---|
| root | `wsName`, `twRPersonaIx` | `Map/src/Source_IO_RMRoot.cpp:375-387` |
| celestial | `bType`, `bSubtype`, `bFiction`, `twRPersonaIx`, `dp3Position` or `dv3Precession` or `Orbit.d3Precession` (3 numbers), `dq4Rotation` (4), `dd3Scale` (3), `dd3Bound` (3), `Orbit{dttxPeriod,dttxOrigin,dA,dB,dv3Axis}`, `Spin{dttxPeriod,dttxOrigin}`, `Ring{dOuter,dInner}`, `fMass`, `fGravity`, `fBrightness`, `fReflectivity`, `fTemperature` (stars) or `rgbColor` ("RRGGBB", `#`/`0x` allowed, or integer), `Resource{qwResource,sName,sReference}`, `sAttachment`, `nChildren`, `wsName` | `Map/src/Source_IO_RMCObject.cpp:509-624` |
| terrestrial | `bType`, `bSubtype`, `bFiction`, `twRPersonaIx`, `dp3Position`, `dq4Rotation`, `dd3Scale`, `dd3Bound`, `bLockToGround`, `bYouth`, `bAdult`, `bAvatar`, `Resource{...}`, `sAttachment`, `nChildren`, `wsName` | `Map/src/Source_IO_RMTObject.cpp:448-503` |
| physical | `bType`, `bSubtype`, `bFiction`, `twRPersonaIx`, `dp3Position`, `dq4Rotation`, `dd3Scale`, `dd3Bound`, `Resource{...}`, `sAttachment`, `nChildren`, `wsName` | `Map/src/Source_IO_RMPObject.cpp:324-372` |

Arrays are read only when they hold exactly the expected count of numbers (`Source_IO_Object.cpp:192-204`). Defaults: rotation
`[0,0,0,1]`, scale `[1,1,1]`. `sAttachment`, when present, replaces `Resource.sReference`.

**Server version mismatch.** This shape is what `MSF_Map_Db` branch **`version-003`** emits
(`MySQL/Functions/Format_ObjectHead.sql:38-55` `"ObjectHead": { "Parent": { "wClass", "twObjectIx" }, "Self": {...}, "twEventIz", "wFlags" }`;
`Format_Transform.sql:54,73,91` `"dp3Position"`, `"dq4Rotation"`, `"dd3Scale"`; `Format_Bound.sql:34` `"dd3Bound"`;
`Format_Name.sql` `"wsName"`). `MSF_Map_Db` **`main`** (and the local `stock\db`) still emits the old shape
(`"pObjectHead": { "wClass_Parent", "twParentIx", "wClass_Object", "twObjectIx", "wFlags", "twEventIz" }`, `"pTransform": { "Position", ... }`,
`"pName"`, `"pType"` ...), which today's client cannot read: `jData["ObjectHead"]` is absent, every object is skipped, nothing appears.
A compatible server must speak the `version-003` shape. Also, the stock `MSF_Map_Svc/svc/utils.js:85` still reads
`JSON.parse (...).pObjectHead`, so the stock Node service has not been updated for `version-003` either (on `subscribe` it would throw).

### 4.6 `refresh` and `recover`

Handlers exist and are registered by name:

- `recover` (`RMAP_Svc_SocketIO/src/Recover.cpp:43`, `:68-153`): payload `{ nResult: 0, aResultSet: [[{Object:"..."}], [children...], ...] }`,
  same layout as an `:update` ack. First set must hold exactly one row; its `ObjectHead.Self` must be an object the client has open.
  The client expires that object, applies the object and every child row, then purges what was not re-sent.
- `refresh` (`RMAP_Svc_SocketIO/src/Refresh.cpp:25`, `:53-70`): payload
  `{ pControl: { wClass_Object, twObjectIx, wClass_Child, twChildIx, wFlags }, pObject, pChild, pChange }`; applied through
  `Object_Change`. The stock builder is `MSF_Map_Db/MySQL/Procedures/ETL/etl_Events.sql:52-55`.

Two things stand between the wire and those handlers:

1. The listener takes the argument as a string: `Net.cpp:333` `ordered_json jAction = ordered_json::parse (data->get_string ());`.
   So a pushed event must carry **JSON text as a string argument**. The stock server emits objects
   (`MSF_Map_Svc/svc/utils.js:90-95`, `:145`); for a non-string `get_string()` returns empty in a release build
   (`sio_message.h:61-67`), the parse throws, and the catch discards it.
2. The listener is registered as `m_pClient->socket ()->on ("*", ...)` (`Net.cpp:324-343`). At the pinned commit `on` binds an exact
   event name (`sio_socket.cpp:206-210` `m_event_binding[event_name] = func;`, lookup `:534-543`); the catch-all is the separate
   `on_any` (`:212-220`), which RMAP does not call. **INFERRED**: only an event literally named `*` reaches RMAP, so `refresh` and
   `recover` are never delivered in this build. Consistent with that, RMAP carries temporary diagnostics for exactly this symptom:
   `Subscription.cpp:16-19` "TEMPORARY -- SUBDBG: finds subscriptions the server never recovers", which logs under tag `SUBDBG`
   `"class N ix M: no recover 10 s after subscribe (send ok, K waiting)"`.

Practical effect: the initial scene comes entirely from the `:update` acknowledgements; live updates do not arrive. A test server
needs correct `:update` acks and an ack for `subscribe`; it may emit `recover` (as a string) but should not depend on it being read.

---

## 5. The wasm module

- The **native engine** speaks to the map service (RMAP inside the host process). The module only asks for it.
- Imports: exactly one, `Sneeze.Call (i32 nOffset, i32 nSize) -> i64` (`SneezeSDK/include/sneeze_abi.h:30-31`;
  `SneezeSDK_Rust/src/ffi.rs:20-24`). Decoding the published `map.wasm`
  (sha256 `a7b9b03a...6718`, identical in `artemis\map.wasm` and `start-fabric/modules/map.wasm`) gives
  `import Sneeze Call func`; exports `memory, Alloc, Close, Free, Init, Notify, Open, Shutdown`.
- Requests are packets routed by `(wType, wMethod)`; FABRIC is type 7 with methods 1 `NODE_MAP_SERVICE`, 2 `NODE_MAP_SERVICE_EX`,
  3 `NODE_MAP_DATA` (`sneeze_abi.h:111`, `:286-288`).
- The published `map.wasm` never contacts a service. Source `Sneeze/tools/wasm/map/src/lib.rs:26-30`:
  "This module owns no scene data. On Open it hands the fabric over to the browser's map-managed path: a single call to
  SCENE::Node_Map_Data ... This stands in for a real map service until network connectivity to one is built in." and `:55`
  `let pNode = pFabric.Scene ().Node_Map_Data (SCENE_PATH);` with `SCENE_PATH = "Scene"`.
- To reach a map service a module must call (Rust SDK 0.3.0, `SneezeSDK_Rust/src/objects.rs:536`;
  `SneezeSDK/docs/api/FABRIC.md:45`) `pHost.Fabric ().Node_Map_Service_Ex ("Map");`. The only public code that calls it is the
  AssemblyScript SDK test (`SneezeSDK_AS/test/assembly/index.ts:223`). **No prebuilt public module does this**; one has to be
  built (a few lines against the `sneeze` crate, target `wasm32-unknown-unknown`).
- A guest can also open its own Socket.IO connection through the NETWORK subsystem (`Sneeze/include/Network.h:576-581`,
  `Sneeze/src/sneeze/network/SocketIO.cpp`); that path accepts `http://`, `https://`, `ws://`, `wss://` (`SocketIO.cpp:27-40`),
  uses `on_any` (`:198`) and turns reconnection off (`:190`). It is a separate route and is not what `Node_Map_Service` uses.

---

## 6. Fetching the fabric and resolving URLs

- The fabric URL is fetched as an ordinary cached file: `Scene.cpp:153` `pContainer->Cache ()->File_Open (sUrl, this);`, by libcurl
  (`Sneeze/src/sneeze/control/Fetch.cpp:436-477`): follows redirects, 15 s connect timeout, stalls abort after 30 s. Status must be
  2xx (`:505`). `file://` also works (status 0 accepted for non-http schemes).
- TLS trust for these HTTPS fetches (`Fetch.cpp:464-475`): "Win32 Schannel and iOS Secure Transport use the OS trust store"; elsewhere
  the embedded Mozilla bundle `g_szCaCertPem`. So on Windows the **fabric, module and asset host needs a certificate the Windows store
  trusts**, while the map service socket (section 3.3) does not check at all.
- **No content type is required.** `OnMsfReady` reads bytes and sniffs: leading `{` or `[` is JSON, otherwise a dotted string is a JWS
  (`MsfFile.cpp:73-83`). `FILE::ContentType ()` is used only for guest requests (`Sneeze/src/deps/wasm/Wasm_Network.cpp:599`). A UTF-8
  BOM is tolerated; an empty body is an error ("MSF was empty for ...").
- Relative URLs resolve against the fabric's own URL by RFC 3986 (`Sneeze/src/context/scene/UrlResolve.h:21-39`): module
  `Fabric.cpp:141` `ResolveUrl (m_sUrl, Module.sUrl)`; node resources `Node.cpp:127` `sUrl = pFabric->Resolve (Pod.Resource.sReference);`.
  `"/res/texture/x.jpg"` is taken from the fabric host's root; `"assets/a.glb"` from the fabric's folder. This holds for
  **map-service objects too**: their `Resource.sReference` resolves against the fabric URL, not `sRootUrl`.
  `Resource.sReference` is capped at 127 characters (`start-fabric/README.md:20`).
- `sHash` is `sha256-` / `sha384-` / `sha512-` plus the digest; a mismatch is rejected; empty skips the check
  (`Sneeze/src/sneeze/network/Asset.cpp:369-397`, `:519-536`).
- Failure of the primary fabric shows a built-in error panel (`Scene.cpp:583-616`); log lines "Failed to fetch MSF from ...",
  "Failed to parse MSF from ...", "Failed to open fabric ...".

---

## 7. Signatures

- A fabric may be plain JSON or a JWS compact string (payload claim `data` holds the JSON, header `x5c` the chain)
  (`MsfFile.cpp:85-135`). Nothing requires a JWS.
- Plain JSON gets a synthetic identity: `MsfFile.cpp:142-143`
  `m_sFingerprint = CHAIN::String_Hash (sUrl + sJws); m_sOrganizationHash = CHAIN::String_Hash (sUrl);`.
- Verification runs but gates nothing: `Scene.cpp:518-519` `Signature_Verify (); Chain_Verify ();` then `Fabric_Open` regardless.
  The result only sets the container's trust level (`Context.cpp:111-117`), and that is then overwritten unconditionally:
  `Context.cpp:118` `CID.eTrust = kTRUST_EXPIRED;`. Trust is used for the display name and storage identity only
  (`Container.cpp:73`); no code refuses to load, run a module, or open a map service below a trust level.
- There is **no host allow-list or "default host" rule** in Sneeze or Rubidium: an unsigned fabric from any host loads the same way.
  The public guide agrees (local `omb\guides_fabrics-signing.txt:35`: "refuse unsigned or untrusted fabrics — it still loads them").
- The container fingerprint is logged with the map-service request (`HostFunctions.cpp:690-708`) and not sent to the service.

---

## Open unknowns

1. Whether a released Artemis build contains this code. Artemis has no public repository; the published `map.wasm` and
   `artemis.msf.json` (`"Services": []`, inline scene) use no map service.
2. No public fabric or module exercises the path end to end, and the diagnostics in RMAP suggest the authors are still debugging it.
3. The `on ("*")` reading (section 4.6) and the unverified-TLS reading (section 3.3) come from library source, not from a run.
4. Behaviour with a missing port, and after a dropped connection, was not run.
5. The `Statabase` service (binary protocol, `RMAP_Svc_SB`) is a second way to reach a map; not examined.
