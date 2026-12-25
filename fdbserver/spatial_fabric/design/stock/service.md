# service.md — the Node map service in version-003, exactly

Sources, all read as text and never run:

* Service tree `stock003/MSF_Map_Svc` at `315d1b0c91b29477ac640bae933dddad64f42273`: `svc/Handlers/RMBase.js`, `RMRoot.js`, `RMCObject.js`, `RMTObject.js`, `RMPObject.js`, `svc/mapbase.js`, `svc/utils.js`, `svc/handler.json`, `svc/config/{MySQL,Railway,SQL_Server}/` (`server.js`, `install.js`, `sample.js`, `package.json`, settings), `package.json`, `README.md`, `sample/objects/`. The folders `db/` and `sa/` are git submodules (`.gitmodules`) and are empty in this checkout; `db` is the database repository specified in `physical.md` and `search.md`, `sa` (SceneAssembler, the web site copied to `web/`) was not available and is not specified.
* npm packages, read from the public registry copies already in the scratchpad. They are the versions version-003 needs: its `svc/config/*/package.json` ask for `@metaversalcorp/mvsf ^0.3.0`, `@metaversalcorp/mvsql_mysql ^0.1.0`, `@metaversalcorp/mvsql_mssql ^0.1.0`, and the registry's `latest` tags on 2026-12-23 were `0.3.41`, `0.1.7`, `0.1.2`, the copies read here.
  * `mvsf/server.js` (class `MVSF`), `mvsf/handler.js` (class `MVHANDLER`)
  * `mvsql_mysql/server.js` (class `MVSQL_MYSQL`: `Compose`, `ComposeETL`, `Exec`)
  * `mvsql_mssql/server.js` (class `MVSQL_MSSQL`)
* What the browser client expects: `spec/artemis_client.md`, and for two points the client source it cites (`RMAP/RMAP_Svc_SocketIO/src/Refresh.cpp`, `Recover.cpp`).

`express`, `cors`, `socket.io`, `mysql2` were not read. What is said about them is marked "library default" and is inferred. "inferred" also marks conclusions from Node behaviour.

Citations are `file:line`. "IO" is a Socket.IO event with an optional acknowledgement callback `fn`. "REST" is an HTTP POST with a JSON body.

---

## 0. Architecture

```
config/<db>/server.js   new MVSF_Map () -> MVSF_MapBase constructor -> new MVSQL_MYSQL (cfg, onSQLReady)
mapbase.js              onSQLReady: new MVSF (settings.MVSF, handler.json, __dirname, new AuthSimple (settings), 'application/json')
                                    LoadHtmlSite (__dirname, ['./web']); three GET routes; Run (); InitSQL (pMVSQL, pServer, settings.Info)
mvsf/server.js          one express app, one http(s) server, socket.io on it; loads Handlers/<Module>.js for each name in handler.json "Modules"
mvsf/handler.js         MVHANDLER (sName_REST, Action_REST, fnCB_REST, Action_IO, fnCB_IO)
utils.js                RunQuery (REST default), RunQuery2 / RunQuery2Ex (IO default), the event poller, GetInfo
```

`svc/handler.json`, whole file:

```json
{
   "Modules":   [ "RMBase", "RMRoot", "RMCObject", "RMPObject", "RMTObject" ],
   "aProtocol":  {
      "REST":     true,
      "SocketIO": true
   }
}
```

Dispatch (`mvsf/handler.js:49-73`): `Exec (bREST, sAction, pConn, Session, pData, fnRSP, fn)` takes the REST or the IO action map. If the action has `sCB` it calls `this[sCB] (pConn, Session, pData, fnRSP, fn)`. Otherwise it calls the handler's default callback `fnCBDefault (Session, pData, fnRSP, fn, pAction[sAction].SqlData)`. Unknown action: `fnRSP (fn, { nResult: -1 })`.

* REST default callback of the four object handlers: `RunQuery`. IO default callback of all five: `RunQuery2`.
* There is one result formatter, `RawResult` (`utils.js:32-36`). `Object` columns go out as JSON text; the service parses them only inside `subscribe` (to name the room) and in the event poller.
* `Param` in `SqlData` (0, 1 or `true`) is read by no code; the only trace is a commented-out condition (`utils.js:70`).

---

## 1. Actions per handler

REST route = `POST <prefix><sName_REST>/<action>`; the prefix is `settings.MVSF.REST.sPrefix` forced to end in `/` (`mvsf/server.js:62-68`); no shipped settings file has that key, so the prefix is `/`.
IO rows go through `RunQuery2` (persona added, escape type 2); REST rows through `RunQuery` (no persona, escape type 0); section 4.
"MySQL" = does the positional `CALL` fit the MySQL procedure in version-003 (checked mechanically for every row against `MySQL/Procedures/**`: IN parameter names in order, exactly one OUT).

### 1.1 RMBase.js — 2 IO actions, 0 REST (`super (null, null, null, {...}, RunQuery2)`, `:50-64`)

| # | Action | Dispatch | Lines |
|---|---|---|---|
| 1 | `subscribe` | `sCB: "Subscribe"` | 56-58, 67-95 |
| 2 | `unsubscribe` | `sCB: "Unsubscribe"` | 59-61, 97-101 |

### 1.2 RMRoot.js — REST name `rmroot`; 1 REST action, 9 IO actions

| # | Kind | Action | sProc | aData (exact order) | Lines | MySQL |
|---|---|---|---|---|---|---|
| R1 | REST | `update` | `get_RMRoot` | `twRMRootIx` | 34-40 | fits |
| 1 | IO | `RMRoot:update` | `get_RMRoot_Update` | `twRMRootIx` | 44-50 | fits |
| 2 | IO | `RMRoot:name` | `set_RMRoot_Name` | `twRMRootIx`, `Name_wsRMRootId` | 52-58 | fits |
| 3 | IO | `RMRoot:owner` | `set_RMRoot_Owner` | `twRMRootIx`, `Owner_twRPersonaIx` | 60-66 | fits |
| 4 | IO | `RMRoot:rmcobject_close` | `set_RMRoot_RMCObject_Close` | `twRMRootIx`, `twRMCObjectIx_Close`, `bDeleteAll` | 68-76 | fits |
| 5 | IO | `RMRoot:rmcobject_open` | `set_RMRoot_RMCObject_Open` | `twRMRootIx`, `Name_wsRMCObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `Orbit_Spin_dttxPeriod`, `Orbit_Spin_dttxOrigin`, `Orbit_Spin_dA`, `Orbit_Spin_dB`, `Bound_dX`, `Bound_dY`, `Bound_dZ`, `Properties_fMass`, `Properties_fGravity`, `Properties_fColor`, `Properties_fBrightness`, `Properties_fReflectivity` (31) | 78-93 | fits |
| 6 | IO | `RMRoot:rmpobject_close` | `set_RMRoot_RMPObject_Close` | `twRMRootIx`, `twRMPObjectIx_Close`, `bDeleteAll` | 95-101 | fits |
| 7 | IO | `RMRoot:rmpobject_open` | `set_RMRoot_RMPObject_Open` | `twRMRootIx`, `Name_wsRMPObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Type_bMovable`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `Bound_dX`, `Bound_dY`, `Bound_dZ` (23) | 103-116 | fits |
| 8 | IO | `RMRoot:rmtobject_close` | `set_RMRoot_RMTObject_Close` | `twRMRootIx`, `twRMTObjectIx_Close`, `bDeleteAll` | 118-124 | fits |
| 9 | IO | `RMRoot:rmtobject_open` | `set_RMRoot_RMTObject_Open` | `twRMRootIx`, `Name_wsRMTObjectId`, `Type_bType`, `Type_bSubtype`, `Type_bFiction`, `Owner_twRPersonaIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `Bound_dX`, `Bound_dY`, `Bound_dZ`, `Properties_bLockToGround`, `Properties_bYouth`, `Properties_bAdult`, `Properties_bAvatar`, `bCoord`, `dA`, `dB`, `dC` (30) | 126-141 | fits |

### 1.3 RMCObject.js — REST name `rmcobject`; 2 REST actions, 20 IO actions

| # | Kind | Action | sProc | aData (exact order) | Lines | MySQL |
|---|---|---|---|---|---|---|
| R1 | REST | `update` | `get_RMCObject` | `twRMCObjectIx` | 34-40 | fits |
| R2 | REST | `search` | `search_RMCObject` | `twRMCObjectIx`, `dX`, `dY`, `dZ`, `sText` | 41-47 | NO (`search.md` S2) |
| 1 | IO | `RMCObject:update` | `get_RMCObject_Update` | `twRMCObjectIx` | 51-57 | fits |
| 2 | IO | `RMCObject:search` | `search_RMCObject` | `twRMCObjectIx`, `dX`, `dY`, `dZ`, `sText` | 58-64 | NO: no OUT parameter, always `-1` |
| 3 | IO | `RMCObject:info` | `sCB: "Info"` | request fields `sType`, `twRMCObjectIx` | 66-68, 252-255 | no database |
| 4 | IO | `RMCObject:bound` | `set_RMCObject_Bound` | `twRMCObjectIx`, `Bound_dX`, `Bound_dY`, `Bound_dZ` | 70-76 | fits |
| 5 | IO | `RMCObject:name` | `set_RMCObject_Name` | `twRMCObjectIx`, `Name_wsRMCObjectId` | 78-84 | fits |
| 6 | IO | `RMCObject:orbit` | `set_RMCObject_Orbit` | `twRMCObjectIx`, `Orbit_dttxPeriod`, `Orbit_dttxOrigin`, `Orbit_dA`, `Orbit_dB`, `Orbit_Precession_dX`, `Orbit_Precession_dY`, `Orbit_Precession_dZ`, `Orbit_Axis_dX`, `Orbit_Axis_dY` (10) | 86-94 | fits |
| 7 | IO | `RMCObject:owner` | `set_RMCObject_Owner` | `twRMCObjectIx`, `Owner_twRPersonaIx` | 96-102 | fits |
| 8 | IO | `RMCObject:properties` | `set_RMCObject_Properties` | `twRMCObjectIx`, `Properties_fMass`, `Properties_fGravity`, `Properties_fColor`, `Properties_fBrightness`, `Properties_fReflectivity` | 104-112 | fits |
| 9 | IO | `RMCObject:resource` | `set_RMCObject_Resource` | `twRMCObjectIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference` | 114-122 | fits |
| 10 | IO | `RMCObject:rmcobject_close` | `set_RMCObject_RMCObject_Close` | `twRMCObjectIx`, `twRMCObjectIx_Close`, `bDeleteAll` | 124-132 | fits |
| 11 | IO | `RMCObject:rmcobject_open` | `set_RMCObject_RMCObject_Open` | `twRMCObjectIx`, then the same 30 fields as `RMRoot:rmcobject_open` after its index (31) | 134-149 | fits |
| 12 | IO | `RMCObject:rmtobject_close` | `set_RMCObject_RMTObject_Close` | `twRMCObjectIx`, `twRMTObjectIx_Close`, `bDeleteAll` | 151-159 | fits |
| 13 | IO | `RMCObject:rmtobject_open` | `set_RMCObject_RMTObject_Open` | `twRMCObjectIx`, then the same 29 fields as `RMRoot:rmtobject_open` after its index (30) | 161-176 | fits |
| 14 | IO | `RMCObject:position` | `set_RMCObject_Position` | `twRMCObjectIx`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ` | 178-186 | fits |
| 15 | IO | `RMCObject:precession` | `set_RMCObject_Precession` | `twRMCObjectIx`, `Precession_dX`, `Precession_dY`, `Precession_dZ` | 188-196 | fits |
| 16 | IO | `RMCObject:ring` | `set_RMCObject_Ring` | `twRMCObjectIx`, `Ring_dInner`, `Ring_dOuter` | 198-206 | fits |
| 17 | IO | `RMCObject:rotation` | `set_RMCObject_Rotation` | `twRMCObjectIx`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW` | 208-216 | fits |
| 18 | IO | `RMCObject:scale` | `set_RMCObject_Scale` | `twRMCObjectIx`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ` | 218-226 | fits |
| 19 | IO | `RMCObject:spin` | `set_RMCObject_Spin` | `twRMCObjectIx`, `Spin_dttxPeriod`, `Spin_dttxOrigin`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ` | 228-236 | fits |
| 20 | IO | `RMCObject:type` | `set_RMCObject_Type` | `twRMCObjectIx`, `Type_bType`, `Type_bSubtype`, `Type_bFiction` | 238-246 | fits |

### 1.4 RMTObject.js — REST name `rmtobject`; 2 REST actions, 14 IO actions

| # | Kind | Action | sProc | aData (exact order) | Lines | MySQL |
|---|---|---|---|---|---|---|
| R1 | REST | `update` | `get_RMTObject` | `twRMTObjectIx` | 34-40 | fits |
| R2 | REST | `search` | `search_RMTObject` | `twRMTObjectIx`, `dX`, `dY`, `dZ`, `sText` | 41-47 | NO (`search.md` S2) |
| 1 | IO | `RMTObject:update` | `get_RMTObject_Update` | `twRMTObjectIx` | 51-57 | fits |
| 2 | IO | `RMTObject:search` | `search_RMTObject` | `twRMTObjectIx`, `dX`, `dY`, `dZ`, `sText` | 58-64 | NO: always `-1` |
| 3 | IO | `RMTObject:info` | `sCB: "Info"` | request fields `sType`, `twRMTObjectIx` | 65-67, 196-199 | no database |
| 4 | IO | `RMTObject:bound` | `set_RMTObject_Bound` | `twRMTObjectIx`, `Bound_dX`, `Bound_dY`, `Bound_dZ` | 69-77 | fits |
| 5 | IO | `RMTObject:name` | `set_RMTObject_Name` | `twRMTObjectIx`, `Name_wsRMTObjectId` | 79-87 | fits |
| 6 | IO | `RMTObject:owner` | `set_RMTObject_Owner` | `twRMTObjectIx`, `Owner_twRPersonaIx` | 89-97 | fits |
| 7 | IO | `RMTObject:properties` | `set_RMTObject_Properties` | `twRMTObjectIx`, `Properties_bLockToGround`, `Properties_bYouth`, `Properties_bAdult`, `Properties_bAvatar` | 99-107 | fits |
| 8 | IO | `RMTObject:resource` | `set_RMTObject_Resource` | `twRMTObjectIx`, `Resource_qwResource`, `Resource_sName`, `Resource_sReference` | 109-117 | fits |
| 9 | IO | `RMTObject:rmpobject_close` | `set_RMTObject_RMPObject_Close` | `twRMTObjectIx`, `twRMPObjectIx_Close`, `bDeleteAll` | 119-127 | fits |
| 10 | IO | `RMTObject:rmpobject_open` | `set_RMTObject_RMPObject_Open` | `twRMTObjectIx`, then the same 22 fields as `RMRoot:rmpobject_open` after its index (23) | 129-142 | fits |
| 11 | IO | `RMTObject:rmtobject_close` | `set_RMTObject_RMTObject_Close` | `twRMTObjectIx`, `twRMTObjectIx_Close`, `bDeleteAll` | 144-152 | fits |
| 12 | IO | `RMTObject:rmtobject_open` | `set_RMTObject_RMTObject_Open` | `twRMTObjectIx`, then the same 29 fields as `RMRoot:rmtobject_open` after its index (30) | 154-169 | fits |
| 13 | IO | `RMTObject:transform` | `set_RMTObject_Transform` | `twRMTObjectIx`, `Transform_Position_dX`, `Transform_Position_dY`, `Transform_Position_dZ`, `Transform_Rotation_dX`, `Transform_Rotation_dY`, `Transform_Rotation_dZ`, `Transform_Rotation_dW`, `Transform_Scale_dX`, `Transform_Scale_dY`, `Transform_Scale_dZ`, `bCoord`, `dA`, `dB`, `dC` (15) | 171-180 | fits |
| 14 | IO | `RMTObject:type` | `set_RMTObject_Type` | `twRMTObjectIx`, `Type_bType`, `Type_bSubtype`, `Type_bFiction` | 182-190 | fits |

### 1.5 RMPObject.js — REST name `rmpobject`; 1 REST action, 11 IO actions

Field lists and procedures: `physical.md` section 0. Actions: REST `update`; IO `RMPObject:update`, `:info`, `:bound`, `:name`, `:owner`, `:resource`, `:rmpobject_close`, `:rmpobject_open`, `:parent`, `:transform`, `:type`. All ten SQL-backed IO rows and the REST row fit their MySQL procedures.

### 1.6 Auth — not a handler file (`mapbase.js:29-69`, registered in `mvsf/server.js:75-79`, `95-99`)

IO events `login`, `logout`; REST `POST /login`, `POST /logout` (no prefix).

### 1.7 Counts

| Handler | IO actions | of which SQL / `info` / callback | REST actions |
|---|---|---|---|
| RMBase | 2 | 0 / 0 / 2 | 0 |
| RMRoot | 9 | 9 / 0 / 0 | 1 |
| RMCObject | 20 | 19 / 1 / 0 | 2 |
| RMTObject | 14 | 13 / 1 / 0 | 2 |
| RMPObject | 11 | 10 / 1 / 0 | 1 |
| auth | 2 (`login`, `logout`) | — | 2 (`/login`, `/logout`) |

Handler IO actions: 56 (51 SQL-backed, 3 `info`, 2 RMBase). IO event names with auth: 58. Handler REST routes: 6. POST routes with auth: 8.

Procedures in the version-003 database with no service action (so not reachable through the service): `set_RMTObject_Campus_Close`, `set_RMTObject_Campus_Configure`, `set_RMTObject_Campus_Open_Earth`, `set_RMTObject_Fabric_Close`, `set_RMTObject_Fabric_Configure`, `set_RMTObject_Fabric_Open_Earth`, `set_RMTObject_Fabric_Open_Misc`, `get_RMTObject_Compute`.

No event name is registered by two handlers. (If one were, the handler later in `handler.json` order would take it, `mvsf/handler.js:38-47`.)

---

## 2. Connection, session, rooms

`mvsf/server.js:84`: `const io = socketio (this.#Server);` — no options. Library defaults (inferred): path `/socket.io/`, Engine.IO protocol 4, transports polling and websocket, ping interval 25 s, ping timeout 20 s, 1 MB message limit, no CORS headers on the polling transport (a browser page from another origin can use only the websocket transport), default namespace `/` only.

On `connection` (`mvsf/server.js:101-127`):

1. `aSession[socket.id] = { io, socket }`. The session lives in a module-level array keyed by socket id.
2. If `settings.MVSF.IO.bGlobalNotify` is true the socket joins room `GLOBALREFRESH` (110-111). It is true in all three shipped settings files.
3. Console line `Socket connected: <id> (<handshake address>)`.
4. `socket.onAny (...)`: every event name goes to one function (section 4.1).
5. On `disconnect`: the session is deleted. Nothing is sent; nothing in the database changes.

No authentication at connect; no handshake data is read; nothing is sent to a new socket.

Rooms:

| Room | Who joins | Who is sent to it |
|---|---|---|
| `GLOBALREFRESH` | every socket, at connect | every `refresh` (section 5) |
| `<wClass>-<twObjectIx>`, for example `73-42` | a socket after a successful `subscribe` | nothing, ever |
| the socket's own id (library default) | the socket | nothing by this code; `recover` is emitted on the socket object itself |

Session fields: `io`, `socket`, `sIPAddress` (set on every event from `socket.request.connection.remoteAddress`, `mvsf/server.js:201`), `twRPersonaIx` (set by `login` / `logout`). The server listens on `0.0.0.0` (IPv4), so the address is dotted IPv4 (inferred). Behind a proxy it is the proxy's address; `X-Forwarded-For` is used only on REST.

---

## 3. `subscribe`, `unsubscribe`, `info`

### 3.1 The class table (`RMBase.js:26-44`)

| wClass_Object | sParam | sProc |
|---|---|---|
| 70 | `twRMRootIx` | `get_RMRoot_Update` |
| 71 | `twRMCObjectIx` | `get_RMCObject_Update` |
| 72 | `twRMTObjectIx` | `get_RMTObject_Update` |
| 73 | `twRMPObjectIx` | `get_RMPObject_Update` |

### 3.2 `subscribe` (`RMBase.js:67-95`, `utils.js:66-114`)

Request: `{ wClass_Object, twObjectIx }`.

```js
   Subscribe (pConn, Session, pData, fnRSP, fn)
   {
      let pParam = {};
      let aParam;

      if (pData.wClass_Object && g_awClass_Data[pData.wClass_Object])
      {
         if (g_awClass_Data[pData.wClass_Object].sParam != '')
         {
            aParam = [ g_awClass_Data[pData.wClass_Object].sParam ];
            pParam[g_awClass_Data[pData.wClass_Object].sParam] = pData.twObjectIx;
         }
         else aParam = [];

         RunQuery2Ex (Session, pParam, fnRSP, fn, true, { sProc: g_awClass_Data[pData.wClass_Object].sProc, aData: aParam, Param: true });
      }
   }
```

Step by step:

1. `pData.wClass_Object` must be truthy and a key of the table. The number 73 and the string `"73"` both work (it is used as an object key); the model takes the number alone (rule 8 of `README.md`). Anything else (0, missing, 74, 52): the function returns without doing anything and **no acknowledgement is ever sent** (section 8, item V2).
2. What is read: one call `CALL <sProc>(<ip>, <persona>, <twObjectIx>, @result); SELECT @result AS result;` — the same procedure, arguments and value rules as the `:update` action of that class (section 4). `twObjectIx` missing, boolean or an object: no call, acknowledgement `{ nResult: -1, aResultSet: [] }`.
3. If the call succeeds with `nResult == 0` (`utils.js:83-96`):
   1. `JSON.parse` the `Object` text of the first row of the first result set; take `.ObjectHead.Self.wClass` and `.ObjectHead.Self.twObjectIx`.
   2. The socket joins room `<wClass>-<twObjectIx>` built from those two numbers (from the database's answer, not from the request).
   3. The socket is sent event `recover` with one argument, the object `{ nResult: 0, aResultSet: <all result sets> }`. `aResultSet` is what the `:update` action would have put in its acknowledgement: set 0 holds one row `{ Object: "<text>" }` with `wFlags` 32; later sets hold the children, `wFlags` 16 (class 73: one child set, `physical.md` 6.10; class 70: three child sets — celestial, terrestrial, physical; classes 71 and 72: as their procedures select them).
   4. Then the acknowledgement: `{ nResult: 0, aResultSet: [] }`. The data is in `recover`, not in the acknowledgement. `recover` is written to the socket before the acknowledgement.
4. If the procedure reports failure (`nResult != 0`, for example an unknown index): no join, no `recover`; acknowledgement `{ nResult: <negative>, aResultSet: [ [ { dwError, sError }, ... ] ] }` (for class 73: `{ nResult: -2, aResultSet: [[{ dwError: 3, sError: 'PObject does not exist' }]] }`).
5. SQL error: acknowledgement `{ nResult: -1, aResultSet: [] }`.
6. A second `subscribe` to the same object joins again (no effect) and sends `recover` again. The source carries `// TODO: Only Join the socket and send recover IF we are not subscribed` (`utils.js:82`).
7. No login is needed. Nothing is written to the database. No list of subscriptions is kept beyond the Socket.IO room membership.

Wire example, class 73 index 1 on the sample data (the `Object` strings are the texts of `physical.md` 3.4 with `"` written `\"`):

```
client -> 421["subscribe","{\"twObjectIx\":1,\"wClass_Object\":73}"]
server -> 42["recover",{"nResult":0,"aResultSet":[[{"Object":"{ \"ObjectHead\": { \"Parent\": { \"wClass\": 70, \"twObjectIx\": 1 }, \"Self\": { \"wClass\": 73, \"twObjectIx\": 1 }, \"twEventIz\": 1, \"wFlags\": 32 }, \"bType\": 1, ... , \"nChildren\": 1 }"}],[{"Object":"{ \"ObjectHead\": { \"Parent\": { \"wClass\": 73, \"twObjectIx\": 1 }, \"Self\": { \"wClass\": 73, \"twObjectIx\": 2 }, \"twEventIz\": 0, \"wFlags\": 16 }, ... , \"nChildren\": 0 }"}]]}]
server -> 431[{"nResult":0,"aResultSet":[]}]
```

### 3.3 `unsubscribe` (`RMBase.js:97-101`)

```js
   Unsubscribe (pConn, Session, pData, fnRSP, fn)
   {
      if (Session.pSocket)
         Session.pSocket.leave (pData.wClass_Object + '-' + pData.twObjectIx);
   }
```

Literal: the session keeps its socket as `Session.socket` (`mvsf/server.js:108`), so `Session.pSocket` is always undefined; nothing is left, nothing is read, and `fnRSP` is never called: **no acknowledgement** (section 8, item V1).
Request fields the code names: `wClass_Object`, `twObjectIx`; the room it means to leave is `<wClass_Object>-<twObjectIx>` built from the request.

### 3.4 `info` (`RMCObject.js:252-255`, `RMTObject.js:196-199`, `RMPObject.js:152-155`, `utils.js:174-197`)

IO only: `RMCObject:info`, `RMTObject:info`, `RMPObject:info`. Request fields `sType` and `twRMCObjectIx` / `twRMTObjectIx` / `twRMPObjectIx`.

```js
function GetInfo (sEntry, twObjectIx, fnRSP, fn)
{
   if (g_pInfo)
   {
      let sObjectIx = twObjectIx.toString ();
      for (let i=sObjectIx.length; i < 10; i++)
         sObjectIx = '0' + sObjectIx;
      let sFileName = g_pInfo[sEntry] + sEntry + '\\' + sObjectIx.slice (0, 1) + '\\' + sObjectIx.slice (1, 4) + '\\' + sObjectIx.slice (4, 7) + '\\' + sObjectIx + '.json';
      fs.readFile (sFileName, 'utf8', (err, data) => {
         if (err) fnRSP (fn, { nResult: -1 });
         else     fnRSP (fn, { nResult: 0, sData: data });
      });
   }
   else fnRSP (fn, { nResult: -2 });
}
```

* No database. `g_pInfo` is the top-level settings key `Info` (`mapbase.js:160`), a map from `sType` to a path prefix. No shipped settings file has it, so on a stock deployment every `info` answers `{ nResult: -2 }`.
* With `Info` set: file = `Info[sType]` + `sType` + `\` + D0 + `\` + D1D2D3 + `\` + D4D5D6 + `\` + D0...D9 + `.json`, the index in decimal left-padded with `0` to ten digits; backslashes are fixed. Answers `{ nResult: 0, sData: "<file text, not parsed>" }` or `{ nResult: -1 }` on any read error.
* No `aResultSet` in any `info` answer.

---

## 4. From event to `CALL` to acknowledgement

### 4.1 Entry

IO (`mvsf/server.js:196-227`), called for every event as `(sEventName, pDataIn, fn)`:

```js
      Session.sIPAddress = socket.request.connection.remoteAddress;
      if (typeof pDataIn === "object")
         pData = pDataIn;
      else if (typeof pDataIn === "string")
      {
         try { pData = JSON.parse (pDataIn); } catch (e) { pData = ''; }
      }
      if (this.#aIOEventMap[sEventName])
      {
         console.log ('ActionIO: ' + sEventName, (Session.twRPersonaIx ? Session.twRPersonaIx : '<anonymous>'), pData);
         this.#aIOEventMap[sEventName].Exec (false, sEventName, this.#pAuth, Session, pData, this.#SendRSP_IO.bind (this), fn);
      }
      else
      {
         console.log ('ERROR Unhandled Event: ' + sEventName, ...);
          this.#SendRSP_IO (fn, { nResult: -1 });
      }
```

* The first argument may be an object (used as it is; `null` and arrays are objects) or a string holding JSON (parsed; a string that does not parse becomes the empty string `''`). A number or boolean first argument, or none, leaves `pData` undefined. Only the first argument is read.
* The answer is the acknowledgement callback called with one argument, a result object (`#SendRSP_IO`, 181-185). If the client asked for no acknowledgement, nothing is sent.
* Unknown event name: `{ nResult: -1 }`.
* The whole request, with every field, is written to the console.

REST (`mvsf/server.js:229-244`):

```js
      const pData = req.body;
      let fn = res.end.bind (res);
      let Session = { acToken64U_RP1: req.headers['session-token'], sIPAddress: req.headers['x-forwarded-for'] || req.connection.remoteAddress };
      if (this.#sHeader) res.setHeader ('Content-Type', this.#sHeader);        // 'application/json'
      pHandler.Exec (true, sAction, this.#pAuth, Session, pData, this.#SendRSP_REST.bind (this), fn);
```

* Body parsed by `express.json ()`. Answer: status 200 always, `Content-Type: application/json`, body `JSON.stringify (result)` (187-194).
* The session is made new for each request. The `session-token` header is read and never checked. No REST request has a persona.
* A request with no JSON content type gives `pData = {}`; a body that is not a JSON object or array gives an HTTP 400 from the parser (library default, inferred).

### 4.2 `RunQuery` (REST) and `RunQuery2` (IO) (`utils.js:42-119`)

```js
function RunQuery (Session, pData, fnRSP, fn, pSQLData)
{
   let pResult = { nResult: -1, aResultSet: [] };
   const Query = g_pMVSQL.Compose (pSQLData.sProc, pData, pSQLData.aData, Session.sIPAddress);
   if (Query)
      g_pMVSQL.Exec (Query).then ((result) => { if (result != null) RawResult (pResult, result); fnRSP (fn, pResult); });
   else fnRSP (fn, pResult);
}
```

`RunQuery2 (...)` is `RunQuery2Ex (..., bRecover = false, ...)`, which differs in one line:

```js
      const Query = g_pMVSQL.Compose (pSQLData.sProc, pData, pSQLData.aData, Session.sIPAddress, (Session.twRPersonaIx ? Session.twRPersonaIx : 0), 2);
```

and, after the call, in the `bRecover` branch of section 3.2.

| | REST | IO |
|---|---|---|
| leading arguments | `sIPAddress` | `sIPAddress`, `twRPersonaIx` (the session's, or 0) |
| escape type | 0 | 2 |
| a `twRPersonaIx` in the request | ignored | ignored (no `aData` list names it) |

`RawResult`: `pResult.nResult = result.output.nResult; pResult.aResultSet = result.recordsets;`.

### 4.3 `Compose`, MySQL adapter (`mvsql_mysql/server.js:25-44`, `60-120`)

The statement is `CALL <sProc>(?, ?, ..., @result); SELECT @result AS result;`: one `?` for the IP, one for the persona (IO only), one for each `aData` entry in order, then the literal `@result`. Field names only pick values out of the request; the database sees positions.

Value rules, for each `aData` field, tested in this order (95-114):

| `pData[field]` | Accepted | Bound as |
|---|---|---|
| a JS number for which `Number.isFinite` is true (0, negatives and fractions included) | yes | the number |
| a JS string, any, `''` and `'12'` included (a numeric-looking string is a string) | yes | the changed string (below); the database converts it for a numeric parameter |
| `null` | yes | SQL NULL |
| missing / `undefined` | no | — |
| boolean | no | — |
| object, array | no | — |
| `NaN`, `Infinity` (cannot arrive in JSON) | no | — |

On the first field that is not accepted: console line `ERROR: Missing PARAM for sProc: <sProc>, sParam: <field>`, `Compose` returns null, no database call, answer `{ nResult: -1, aResultSet: [] }`. Extra request fields are ignored.

The adapter does not know a parameter's type, so a string reaches a numeric parameter and a number a text one, and the database converts each (`root.md` 0.3; measured in `measured.md`). The model departs here by rule 8 of `README.md`: a string for a numeric parameter, and a number for a text one, are answered as a field that is not accepted is, `{ nResult: -1, aResultSet: [] }`.

The three escape functions, verbatim:

```js
   #escapeString (sValue)   { return sValue.replace (/'/g, "''").replace (/\\/g, "\\\\").replace (/"/g, '\\"'); }
   #escapeString2 (sValue)  { return sValue.replace (/'/g, "''"); }
   #escapeString3 (sValue)  { sValue = sValue.replace (/[\u0000-\u001F\u007F-\u009F]/g, "");
                              return sValue.replace (/'/g, "''").replace (/\\/g, "\\\\").replace (/"/g, '\\"'); }
   #isNumeric (sValue)      { return !Number.isNaN (parseFloat (sValue))  &&  Number.isFinite (sValue); }
```

* IO (type 2, `#escapeString3`): remove every UTF-16 code unit U+0000 to U+001F and U+007F to U+009F (tab, line feed and carriage return included); then `'` -> `''`; then `\` -> `\\`; then `"` -> `\"`.
* REST (type 0, `#escapeString`): the last three steps only.
* No trimming, no length limit, no Unicode normalisation.
* The result is then bound through a `?` placeholder, which the driver quotes correctly on its own (library default), so the database receives and stores the changed text: `O'Brien` is stored as `O''Brien`, `a\b` as `a\\b`, `say "hi"` as `say \"hi\"` (section 8, item V5).

Numbers are bound as the driver writes them (library default, inferred: JavaScript's own number-to-text form, for example `0.1`, `1e+21`, `-0` as `0`).

`ComposeETL (sProc)` (50-58): `CALL <sProc>(@result); SELECT @result AS result;`.

SQL Server adapter (`mvsql_mssql/server.js:72-128`), for completeness: `exec @nResult = <sProc> @sIPAddress='<ip>', @<field>=<v>, ...;` with named parameters; numbers as `'<n>'`, strings as `N'<escaped>'`, null as `null`; the same accept and reject rules and escape functions; the persona is added by pushing `'twRPersonaIx'` onto the handler's own `aData` array and writing `pData.twRPersonaIx`; the IP is concatenated without escaping. Here the escaping is needed, because the values are concatenated into the statement text.

### 4.4 `Exec` and the result sets, MySQL adapter (`mvsql_mysql/server.js:122-156`)

```js
            this.#pool.query (Query.sQuery, Query.aParams, (err, results) => {
               if (err) return reject (err);
               results.output     = { nResult: results[results.length - 1][0].result };
               results.recordsets = [];
               for (let i=0; i < (results.length - 2); i++)
                  results.recordsets.push (results[i]);
               return resolve (results);
            });
      ...
      catch (err) { console.log ('QUERY EXCEPTION: ' + Query.sQuery); console.error (err); result = null; }
```

* The reply to the two statements is `[ set1, ..., setN, <status of the CALL>, [ { result: <OUT value> } ] ]`. `nResult` is the `result` of the last statement; `aResultSet` is everything except the last two entries, in the order the procedure selected.
* Each result set is an array of row objects keyed by column name. Integer and double columns are JS numbers, text columns JS strings (library default, inferred). A procedure that selects nothing gives `[]`.
* Any SQL error makes `Exec` return null; the answer is then `{ nResult: -1, aResultSet: [] }`.
* One connection from a pool of `connectionLimit` 10 is used for each call (settings); temporary tables and `@result` belong to that connection.

### 4.5 Every answer shape

Key order is as written. On IO the object is the acknowledgement argument; on REST it is the JSON body.

| Case | Answer |
|---|---|
| SQL action, success | `{ nResult: 0, aResultSet: [ ... ] }` |
| `*:update` / REST `update`, success | `{ nResult: 0, aResultSet: [ [ { Object: "<text>" } ], [ { Object: "<child text>" }, ... ], ... ] }` |
| `*_open`, success | `{ nResult: 0, aResultSet: [ [ { twRMCObjectIx \| twRMTObjectIx \| twRMPObjectIx: <new index> } ] ] }` |
| other `set_*`, success | `{ nResult: 0, aResultSet: [] }` |
| procedure ran and reported k errors | `{ nResult: -1 - k, aResultSet: [ [ { dwError: <number>, sError: "<text>" }, ... ] ] }` |
| write without login (persona 0) | `{ nResult: -2, aResultSet: [ [ { dwError: 1, sError: "twRPersonaIx is invalid" } ] ] }` |
| REST `update` of an unknown object (verified for class 73; `get_RMRoot` computes its code the same way) | `{ nResult: -2, aResultSet: [] }` (`physical.md` 6.11) |
| a field missing or of a wrong JS type (no call made) | `{ nResult: -1, aResultSet: [] }` |
| SQL error (argument does not fit, wrong argument count, leftover temporary table, connection failure) | `{ nResult: -1, aResultSet: [] }` |
| unknown event name / unknown action | `{ nResult: -1 }` (no `aResultSet`) |
| `subscribe`, success | `{ nResult: 0, aResultSet: [] }` after event `recover` |
| `subscribe`, procedure failure | as "procedure ran and reported k errors" |
| `subscribe`, class not 70 to 73 | no answer |
| `unsubscribe` | no answer |
| `info` | `{ nResult: 0, sData: "..." }`, `{ nResult: -1 }`, or `{ nResult: -2 }` |
| `login` ok / not ok | `{ nResult: 0, sSessionToken: "<key>" }` / `{ nResult: -1 }` |
| `logout` | `{ nResult: 0 }` |

### 4.6 Requests that throw

None of this is caught by the service.

| Request | What throws | Effect |
|---|---|---|
| IO, SQL action or `subscribe` or `info`, first argument absent, a number, a boolean, or `null` (or the JSON string `"null"`) | reading a property of `undefined` / `null` (`mvsql_mysql/server.js:99`, `RMBase.js:72`, handler `Info`) | an exception inside the socket's event listener; no answer; the Node process ends unless something outside catches it (inferred: no `uncaughtException` handler is installed) |
| IO with a first argument that is a string of JSON for a number or text (`"5"`, `"\"x\""`), or a string that does not parse | nothing: fields read as undefined | `{ nResult: -1, aResultSet: [] }` for SQL actions; no answer for `subscribe` |
| `info` with `Info` set and the index field missing | `twObjectIx.toString ()` | as the first row |
| `subscribe` success where the `Object` text is not JSON | `JSON.parse` inside the promise callback (`utils.js:85`) | no join, no `recover`, no answer; an unhandled promise rejection (inferred: ends the process on current Node) |
| the poller meets an `Object` text that is not JSON (`utils.js:141`) | `JSON.parse` | the rest of that batch is lost (already deleted from the queue); unhandled rejection |
| REST with no body | nothing: `req.body` is `{}`, fields read as undefined (library default, inferred) | `{"nResult":-1,"aResultSet":[]}` |
| REST with a body that is not a JSON object or array | the body parser refuses it (library default, inferred) | HTTP 400 from the framework, not from this code |

Intended behaviour for the first row cannot be read from the sources; an answer `{ nResult: -1, aResultSet: [] }` matches what every other malformed request gets.

---

## 5. Events: from the database to `refresh`

`utils.js:125-172`:

```js
function EventQueue (pServer)
{
   g_nTimeout = 0;
   let Query = g_pMVSQL.ComposeETL ('etl_Events');
   g_pMVSQL.Exec (Query).then ((result) => {
         if (result != null && result.output.nResult == 0 && result.recordsets.length == 2)
         {
            let aRow = result.recordsets[0];
            for (let i=0; i < aRow.length; i++)
            {
               pObject = JSON.parse (aRow[i].Object);
               let sChannelName = 'GLOBALREFRESH'; //pObject.pControl.Self.wClass + '-' + pObject.pControl.Self.twObjectIx;
               g_pServer.io.in (sChannelName).emit ('refresh', pObject);
            }
            if (result.recordsets[1][0].nCount > 0)
               setTimeout (EventQueue, 0);
         }
   });
}
function EventFetch () { if (g_nTimeout == 0) g_nTimeout = setTimeout (EventQueue, 100); }
function InitSQL (pSQL, pServer, pInfo) { ...; setInterval (EventFetch, 1000); }
```

* Timing: `EventFetch` runs every 1000 ms. If no fetch is waiting it schedules `EventQueue` 100 ms later. `EventQueue` clears the flag first, then calls the database. So one `CALL etl_Events(@result); SELECT @result AS result;` about every second, the first about 1.1 s after start. A write does not trigger a fetch (the call is commented out, `utils.js:101`), so an event reaches clients up to about 1.1 s after its commit.
* What is read: `etl_Events` (`physical.md` 4.3) returns at most 100 events, oldest first by `twEventIx`, one column `Object` holding the event text, and a second set with `nCount`, the number still queued.
* What marks an event delivered: `etl_Events` deletes the rows it returns, in the same transaction, before the service has sent them. There is no acknowledgement from clients and no retry; an event read while no client is connected is gone.
* If `nCount > 0` the poller runs again at once, until the queue is empty.
* For each row, in order: `JSON.parse` the text, then emit event `refresh` to room `GLOBALREFRESH` with the parsed object as the single argument. One emit per event.
* Who gets it: every connected socket (section 2), the writer included. The `<class>-<index>` rooms get nothing. With `bGlobalNotify` false nobody gets anything.
* Order: events of one write keep their order (`nOrder`); events of different writes are in commit order of their queue insert (`twEventIx`).
* The object sent (key order as listed; it is re-serialised by Socket.IO, so numbers are in JavaScript form, `physical.md` 3.6):

```
{ sType:    "<word>",
  pControl: { Self: { wClass, twObjectIx }, Child: { wClass, twObjectIx }, wFlags, twEventIz },
  pObject:  { ... } ,      changed members of the object itself, or {}
  pChild:   { ... } ,      the fields of an opened child, or {}
  pChange:  { ... } }      {} for every RMPObject event
```

  `wFlags`: 1 open, 2 close, 16 attribute change. `twEventIz`: the counter of `Self` before the change. The RMPObject event list is in `physical.md` 3.5.
* A null result (SQL error, for example a leftover temporary table `Events` on that connection) is skipped without a message; the next tick tries again, perhaps on another pooled connection.
* `pObject` in the code is an undeclared variable (an implicit global); no effect.

---

## 6. Login and session

`mapbase.js:29-69`:

```js
   #Login (Session, pData, fnRSP, fn)
   {
      let pResult = { nResult: -1 };
      if (pData && pData.acToken64U_RP1 == this.#pSettings.MVSF.key)
      {
         pResult.nResult       = 0;
         pResult.sSessionToken = this.#pSettings.MVSF.key;
         Session.twRPersonaIx  = 1;
      }
      fnRSP (fn, pResult);
   }
   #Logout (Session, pData, fnRSP, fn)
   {
      Session.twRPersonaIx = 0;
      fnRSP (fn, { nResult: 0 });
   }
```

* `login` request field: `acToken64U_RP1`, compared with `==` to the configured key `settings.MVSF.key`.
* Success: `{ nResult: 0, sSessionToken: <the key itself> }`; the session gets `twRPersonaIx = 1`. Persona 1 is the one seeded `Admin` row, so a logged-in socket may do every write. There are no other users, no per-user rights.
* Failure (wrong key, or a falsy request): `{ nResult: -1 }`; the session is not changed (a socket already logged in stays logged in).
* `logout`: persona 0; always `{ nResult: 0 }`.
* The persona is held only in the socket's session: it ends at disconnect, and a new connection is anonymous. `sSessionToken` is accepted back nowhere.
* REST `POST /login`, `POST /logout` run the same code on a throw-away session: `/login` only says whether the key is right; there is no REST session and no REST write.
* Reads (`*:update`, `subscribe`, REST `update`, search) need no login. Writes need persona 1, enforced in the database (`call_*_Validate`), not in the service.

---

## 7. HTTP: routes, static files, CORS, settings

### 7.1 Start-up

* `config/*/server.js:28-47`: `super ([ "host", "port", "user", "password", "database" ], Settings)` (MySQL, Railway) or `super (['connectionString'], Settings)` (SQL Server); `Settings.SQL.type` `'MYSQL'` -> `new MVSQL_MYSQL (Settings.SQL.config, onSQLReady)`, `'MSSQL'` -> `new MVSQL_MSSQL (...)`, otherwise console `No Database was configured for this service.`
* Environment substitution (`mapbase.js:168-188`): for each listed field, if the configured string contains `<NAME>` the whole value becomes `process.env[NAME]`. Applied to the `SQL.config` fields in the constructor and, in `onSQLReady` (119-122), to `MVSF.key`, `MVSF.sCompanyId`, `MVSF.LAN.port`, `MVSF.LAN.SSL.key`, `MVSF.LAN.SSL.cert`, `MVSF.WAN.host`, `MVSF.WAN.port`. A field that is not a string (a number, or absent) makes `sToken.match` throw or is skipped when falsy.
* `onSQLReady` (115-166): builds the server, mounts the site, adds three GET routes, `Run ()`, console `SQL Server READY`, `InitSQL`. The MySQL adapter calls it at once without testing the connection (`mvsql_mysql/server.js:12-19`).
* `MVSF` constructor (`mvsf/server.js:35-49`): an HTTPS server if `LAN.SSL.bUseSSL && key && cert` (files read as text; optional `ca`); otherwise plain HTTP. The Railway settings have `bUseSSL: true` and no key or cert: plain HTTP behind a TLS proxy, while the generated fabric text still says `secure=true` and `https`.
* `Run ()` (174-177): `listen (LAN.port, '0.0.0.0')`; console `Server running on port <port>`.
* Order on the one express app: `express.json ()`, `cors ()` (each registered twice, 64-65 and 87-88), the POST routes, `express.static` for `web`, the header middleware, `app.options ('*')`, then `GET /objects.json`, `GET /fabric/`, `GET /fabric/:num1/:num2/`.

### 7.2 POST routes (JSON body; status 200; `Content-Type: application/json`)

| Route | Action | Answer |
|---|---|---|
| `/rmroot/update` | `get_RMRoot`, body `{ twRMRootIx }` | section 4.5 |
| `/rmcobject/update` | `get_RMCObject`, body `{ twRMCObjectIx }` | section 4.5 |
| `/rmtobject/update` | `get_RMTObject`, body `{ twRMTObjectIx }` | section 4.5 |
| `/rmpobject/update` | `get_RMPObject`, body `{ twRMPObjectIx }` | `physical.md` 6.11 |
| `/rmcobject/search` | `search_RMCObject`, body `{ twRMCObjectIx, dX, dY, dZ, sText }` | broken on both dialects (`search.md` S2, S10) |
| `/rmtobject/search` | `search_RMTObject`, body `{ twRMTObjectIx, dX, dY, dZ, sText }` | broken on both dialects |
| `/login` | body `{ acToken64U_RP1 }` | `{"nResult":0,"sSessionToken":"<key>"}` or `{"nResult":-1}` |
| `/logout` | — | `{"nResult":0}` |

No authentication on any. No REST write routes. On REST, strings get escape type 0 (control characters are not removed) and the IP is the `X-Forwarded-For` header text if present.

### 7.3 Static site and headers (`mvsf/server.js:131-172`)

* `express.static (<service dir>/web)` mounted at `/`: GET and HEAD; `index.html` for `/`; content type by extension; ETag, Last-Modified, `Cache-Control: public, max-age=0` (library defaults).
* A served file whose path ends in `.msf` gets `Content-Type: application/json` (exactly that text).
* After static, a middleware sets on every request that reaches it (the three GET routes below and anything not found):
  `Access-Control-Allow-Origin: *`
  `Access-Control-Allow-Methods: GET, POST, PUT, DELETE`
  `Access-Control-Allow-Headers: Content-Type, Authorization`
* `app.options ('*')`: the same with `Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS`, status 200.
* But `cors ()` is registered before everything. With its defaults (library default, inferred) every response, static files and POST routes included, carries `Access-Control-Allow-Origin: *`, and an OPTIONS preflight is answered by it with status 204, `Access-Control-Allow-Methods: GET,HEAD,PUT,PATCH,POST,DELETE`, the request's `Access-Control-Request-Headers` echoed back. The hand-written OPTIONS handler is then not reached.
* `cors` is required by `mvsf` and is not in its `package.json`; it is found only because `socket.io` depends on it.
* The Socket.IO endpoint is not covered by either (section 2).

What is in `web/`: the build copies `sa/site` into it (`package.json` scripts `build:*:web`); `sample.js` copies `sample/` into it, giving `web/objects/capsule.glb` (3536012 bytes) and `web/objects/duck.glb` (120484 bytes) (`svc/config/MySQL/sample.js:36-50`).

### 7.4 `GET /objects.json` (`mapbase.js:126-140`)

Lists the plain files (not folders) of `<service dir>/web/objects`, names only, in directory order, as `JSON.stringify (names, null, 2)`: for the sample, `[\n  "capsule.glb",\n  "duck.glb"\n]`. `Content-Type: application/json` (the framework adds `; charset=utf-8`, library default). A missing folder throws (HTTP 500, library default).

### 7.5 `GET /fabric/` and `GET /fabric/:num1/:num2/` (`mapbase.js:90-113`, `142-155`)

`/fabric/` is `GenerateMSF (req, res, 73, 1)`. `/fabric/:num1/:num2/`: both segments must pass `Number.isInteger (Number (x))`, else status 400 with body `Missing/Invalid MSF Request`; then `GenerateMSF (req, res, num1, num2)` with the raw path text. No check that the class is 70 to 73 or that the object exists; no database.

Body, built by string concatenation:

```js
         '{\n' +
         '   "map": {\n' +
         '      "sRequire":    "MVRP_Dev,MVRP_Map",\n' +
         '      "sNamespace":  "' + MVSF.sCompanyId + '/map",\n' +
         '      "sService":    "MVIO",\n' +
         '      "sConnect":    "secure=' + (MVSF.LAN.SSL.bUseSSL ? 'true' : 'false') + ';server=' + MVSF.WAN.host + ';port=' + MVSF.WAN.port + ';session=RP1",\n' +
         '      "bAuth":       false,\n' +
         '      "sRootUrl":    "http' + (MVSF.LAN.SSL.bUseSSL ? 's' : '') + '://' + MVSF.WAN.host + sPort_WAN + '",\n' +
         '      "wClass":      ' + num1 + ',\n' +
         '      "twObjectIx":  ' + num2 + '\n' +
         '   }\n' +
         '}\n'
```

`sPort_WAN` is `:` + `WAN.port` unless `Number (WAN.port) == 443`, then empty. Example for company `acme`, host `map.example.com`, WAN port `443`, SSL on, `/fabric/73/42/` (line feeds, a final line feed, the alignment spaces are part of the text):

```
{
   "map": {
      "sRequire":    "MVRP_Dev,MVRP_Map",
      "sNamespace":  "acme/map",
      "sService":    "MVIO",
      "sConnect":    "secure=true;server=map.example.com;port=443;session=RP1",
      "bAuth":       false,
      "sRootUrl":    "https://map.example.com",
      "wClass":      73,
      "twObjectIx":  42
   }
}
```

Status 200, `Content-Type: application/json` (with `; charset=utf-8`, library default). Because the raw segments are inserted, anything `Number ()` reads as an integer is copied in as typed (`1e3`, `0x10`, `-5`); `0x10` gives text that is not JSON. Accept plain decimal integers.

### 7.6 Settings keys (`svc/config/*/settings.json*`)

| Key | Read by | Meaning |
|---|---|---|
| `MVSF.IO.bGlobalNotify` | `mvsf/server.js:110` | true: every socket joins `GLOBALREFRESH`. Shipped: `true` |
| `MVSF.LAN.port` | `mvsf/server.js:176` | listening port. Railway: `<PORT>` |
| `MVSF.LAN.SSL.bUseSSL` | `mvsf/server.js:36`, `mapbase.js:105-107` | TLS on (with key and cert), and the `secure=` / scheme in the fabric text. Shipped: `true` |
| `MVSF.LAN.SSL.key`, `.cert` | `mvsf/server.js:36-42` | PEM file paths. Samples: `./ssl/server.key`, `./ssl/server.cert`; absent in Railway |
| `MVSF.LAN.SSL.ca` | `mvsf/server.js:44-45` | optional; in no shipped file |
| `MVSF.WAN.host`, `MVSF.WAN.port` | `mapbase.js:96-107` | public host and port for the fabric text. Railway: `<RAILWAY_PUBLIC_DOMAIN>`, `443` |
| `MVSF.key` | `mapbase.js:52-55` | the admin key `login` compares against. Railway: `<MVSADMINKEY>` |
| `MVSF.sCompanyId` | `mapbase.js:103` | prefix of `sNamespace`. Railway: `<MYCOMPANYID>` |
| `MVSF.REST.sPrefix` | `mvsf/server.js:62` | optional REST prefix; in no shipped file |
| `SQL.type` | `config/*/server.js:36` | `MYSQL` or `MSSQL` |
| `SQL.config` (MySQL) | passed whole to the driver pool | `connectionLimit` 10, `host`, `port`, `user`, `password`, `database`, `multipleStatements` true (needed: two statements per call). Railway: `<MYSQLHOST>`, `<MYSQLPORT>`, `<MYSQLUSER>`, `<MYSQLPASSWORD>`, `<MYSQLDATABASE>` |
| `SQL.config.connectionString` (SQL Server) | passed to the driver | ODBC connection string |
| `SQL.install.db_name`, `.login_name` (SQL Server) | `config/SQL_Server/install.js` | used at install only |
| `Info` (top level) | `mapbase.js:160`, `utils.js:176-183` | optional map `sType` -> path prefix for `info`; in no shipped file |
| `_comment*` keys | nothing | notes |

`install.js` (MySQL, Railway) reads `MSF_Map.sql`, replaces `[{MSF_Map}]` with the database name, splits it on `DELIMITER` and runs the statements; `sample.js` copies `sample/` to `web/` and makes the two sample objects (`physical.md` 2.1). Neither is part of the running service.

---

## 8. Plainly broken

Each item: what happens as written, what was evidently intended, the evidence.

**V1. `unsubscribe` leaves nothing and never answers.**
Literal: `Session.pSocket` does not exist (the session field is `socket`, `mvsf/server.js:108`), so `leave` is not called; `fnRSP` is called on no path (`RMBase.js:97-101`).
Intended: the socket leaves room `<wClass_Object>-<twObjectIx>`. Evidence: the room name built in the same line; `subscribe` uses `Session.socket.join` (`utils.js:89`).
The intended answer cannot be determined from the service, which sends none. The client needs one to arrive (section 9, M4) and does not read it; `{ nResult: 0 }` is the natural choice and is an assumption.

**V2. `subscribe` with a class outside 70 to 73 never answers.**
Literal: the `if` at `RMBase.js:72` has no else.
Intended: cannot be determined; an error answer is evident (every other bad request gets one). `{ nResult: -1 }` matches "unknown action" and is an assumption.

**V3. The `<class>-<index>` rooms are joined and never used; every event goes to every socket.**
Literal: the room name in the poller is the constant `'GLOBALREFRESH'`; the per-object name is in a comment on the same line (`utils.js:143`).
Intended: each event goes to the sockets subscribed to the object it is about, that is to room `<pControl.Self.wClass>-<pControl.Self.twObjectIx>`. The vendor says so in four places: "MSF_Map_Svc drains the events and pushes them to the clients subscribed to the changed object, so a change made by one user is seen by everyone looking at that object" (`Docs/Event-System.md:3`); "every change is pushed to the clients looking at the changed object" (`Docs/Core-Concepts.md:12`, and `:167`); "When they subscribe, they join a Socket.IO channel identified by the object's class and ID" (the vendor's wiki, `omb.wiki/en/MSF_Map_Svc/Core-Concepts`, section "Real-Time Events"); and the service's own commit message for this version, "recover reads the nested ObjectHead (ObjectHead.Self.wClass / twObjectIx) to name the subscription channel" (commit `315d1b0`). The commented code on the same line names that room. The literal behaviour is the global broadcast; the settings file calls `bGlobalNotify` "Required for internal use" and ships it true, and nothing documents what it is for.

**V4. Search cannot work on MySQL** (`search.md` section 5): the IO actions always answer `{ nResult: -1, aResultSet: [] }`; the REST routes mis-place every argument. On SQL Server the REST routes fail for want of `@twRPersonaIx`.

**V5. Strings are escaped for SQL and then bound, so the escapes are stored.**
Literal: section 4.3. With the version-003 database, which JSON-escapes on output, clients read back `O''Brien` for `O'Brien` and `say \"hi\"` for `say "hi"`.
Intended (inferred): the text the client sent, less control characters, is stored. Evidence and the exact rule: `physical.md` section 8, item B2. The escape functions are right for the SQL Server adapter, which concatenates; they were carried into the MySQL adapter, which binds.

**V6. The admin key is compared with `==`.**
Literal: `pData.acToken64U_RP1 == MVSF.key` (`mapbase.js:52`). With the shipped sample key `""`, a token of `""`, `0`, `false` or `[]` logs in. With the key undefined (an environment variable that is not set), a request without the field, or with `null`, logs in.
Intended: the token is a string equal to a non-empty configured key. Evidence: the settings comment "Admin Key to allow user to modify the Map".

**V7. A request whose first argument is absent or `null` throws** (section 4.6). Intended: an error answer; the shape cannot be determined; `{ nResult: -1, aResultSet: [] }` is the shape of every other malformed SQL request.

**V8. Owner changes always fail** (`physical.md` B1); the service passes the database's answer through. `call_RMRoot_Event_Owner`, `call_RMCObject_Event_Owner` and `call_RMTObject_Event_Owner` also queue no event in version-003 (none holds an insert into `Event`), so `RMRoot:owner`, `RMCObject:owner` and `RMTObject:owner` meet the same `call_Event_Push` (inferred for those three: their setters were not read line by line here).

**V9. `/fabric/` describes a service the browser client cannot use** (section 9, M1): `"sService": "MVIO"`, a top-level key `map`.
Intended: this text is for the vendor's earlier JavaScript client, not for the Sneeze client. The vendor's wiki describes the service's client as "MVMF ... The recommended client interface is the MVRP_Map model (an MVMF model class)" (`omb.wiki/en/MSF_Map_Svc/Core-Concepts`, "The Three-Layer Stack"), which is what `"sRequire": "MVRP_Dev,MVRP_Map"` and `"sService": "MVIO"` name. The form the Sneeze client reads is documented elsewhere (`fabric.md`). The text is unchanged since main.

**V10. After an SQL error inside a procedure the pooled connection is left dirty** (temporary tables, an open transaction, for re-parent a named lock): later calls that land on that connection fail with `-1` until the pool drops it (inferred). Intended: each call independent of earlier ones.

**V11. Events are deleted when read, before they are sent.** A parse error or a crash between the read and the emit loses them (section 4.6). Intended: cannot be determined; the code makes no attempt at redelivery.

**V12. `Param`** is declared on every action and read nowhere; the commented condition (`utils.js:70`) suggests it once marked actions that need a non-guest session. No effect.

---

## 9. Against what the browser client expects (`artemis_client.md`)

What fits:

* The client sends one argument, a string of JSON, and wants an object acknowledgement with `nResult == 0`: the service parses string payloads and answers with objects (4.1).
* No login is sent; reads work anonymously (section 6).
* `RMRoot:update` `{ twRMRootIx }`, `RMCObject:update` `{ twRMCObjectIx }`, `RMTObject:update` `{ twRMTObjectIx }`, `RMPObject:update` `{ twRMPObjectIx }` exist with those field names.
* The acknowledgement of `:update` is `aResultSet[0][0].Object` as a string holding the object, later sets holding children, each `{ Object: "<text>" }`: exactly what the client parses (`artemis_client.md` 4.5).
* `ObjectHead` has integer `Parent.wClass`, `Parent.twObjectIx`, `Self.wClass`, `Self.twObjectIx`, `wFlags`, `twEventIz`; `wFlags` is 32 for the object and 16 for children: what the client requires.
* Body members the client reads for a physical object (`bType`, `bSubtype`, `bFiction`, `dp3Position`, `dq4Rotation`, `dd3Scale`, `dd3Bound`, `Resource{qwResource,sName,sReference}`, `sAttachment`, `nChildren`, `wsName`) are the ones version-003 writes. Numbers in exponent form (`1.5e+2`) are valid JSON.
* `subscribe` `{ twObjectIx, wClass_Object }` for classes 70 to 73 is answered; class 70 now passes its index (section 10).
* The `recover` payload layout (`nResult`, `aResultSet`, first set one row, `Object` strings, `ObjectHead.Self`) is what `Recover.cpp:68-147` reads.
* WebSocket-only connection to `/socket.io/?EIO=4&transport=websocket` with no `Origin` header: accepted by the Socket.IO defaults (inferred).

Mismatches:

**M1. The fabric text.** `GET /fabric/` writes `{ "map": { ..., "sService": "MVIO", ... } }`. The client reads a top-level `Services` object keyed by service name, and connects only when `sService` is exactly `Socket.IO` (`artemis_client.md` 1.2). `MVIO` matches no service class, so no connection is made. `sRequire` is not a key the client reads. The `sConnect` grammar, `bAuth`, `sRootUrl`, `wClass`, `twObjectIx` fit. `session=RP1` in `sConnect` is read by the client's Socket.IO service but no login follows.

**M2. `refresh` and `recover` are emitted as objects; the client reads the argument as a string.** `Net.cpp:333` parses `data->get_string ()`; for an object argument that is empty and the event is discarded (`artemis_client.md` 4.6, point 1). To be read at all, the pushed argument must be JSON text in a string.

**M3. `pControl`: resolved in the client on 2026-12-23.** The client's `Refresh.cpp` at RMAP commit `c4e7945` (2026-12-23T03:13:58Z, seventeen minutes after the database commit) reads `pControl.Self.wClass`, `pControl.Self.twObjectIx`, `pControl.Child.wClass`, `pControl.Child.twObjectIx`, `pControl.wFlags` (lines 61-65) and merges `pObject` and `pChild` into its copies (lines 86-90); its commit message: "REFRESH::Event_Refresh reads pControl.Self and pControl.Child ({ wClass, twObjectIx }) instead of the flat wClass_Object / twObjectIx / wClass_Child / twChildIx." What follows describes the client as `artemis_client.md` read it (RMAP `8ab66de`, 2026-12-21), which no longer holds. Version-003 sends `pControl: { Self: { wClass, twObjectIx }, Child: { wClass, twObjectIx }, wFlags, twEventIz }`. The client reads `pControl.wClass_Object`, `pControl.twObjectIx`, `pControl.wClass_Child`, `pControl.twChildIx`, `pControl.wFlags` (`RMAP/RMAP_Svc_SocketIO/src/Refresh.cpp:59-63`, `85`), the shape of main. So even as a string a version-003 `refresh` does not carry the fields the client's handler takes. The object texts and `recover` did move to the new shape on both sides; `refresh` control did not on the client side.

**M4. `unsubscribe` gets no acknowledgement.** The client does not inspect the answer but needs the callback to arrive to release the action (`artemis_client.md` 4.3, step 5). The stock service never calls it (V1).

**M5. Push events may not reach the client's handlers at all.** The client registers its listener with `on ("*")`, which at the pinned library version binds the literal event name `*` (`artemis_client.md` 4.6, point 2; marked inferred there). If so, neither `refresh` nor `recover` is delivered whatever the server sends, and the scene comes only from `:update` acknowledgements. A server must give correct `:update` and `subscribe` acknowledgements and must not depend on `recover` being read.

**M6. TLS.** The client always dials `wss://`, whatever `secure=` says, and does not verify the certificate (`artemis_client.md` 3.3; the second part inferred there). A service started with `bUseSSL` false, or without key and cert, speaks plain HTTP and cannot be reached unless a TLS proxy stands in front (the Railway layout). `port=` must be in `sConnect`, 443 included; the service always writes it.

**M7. `subscribe` data is doubled.** The client sends `subscribe` and then `:update` for every object it opens; the service runs the same procedure for both, sends the full data in `recover` (which the client, per M2 and M5, does not read) and again in the `:update` acknowledgement. Not an error; twice the database work.

**M8. Root children.** For a root the client opens only the celestial children; the service returns celestial, terrestrial and physical children of a root. Harmless.

**M9. Members the client reads that version-003 does not send for a physical object:** `twRPersonaIx` (the owner; removed from the text in version-003). The client treats every body member as optional. `bMovable` is sent and not read.

**M10. Reconnect.** After a reconnect the client re-sends `subscribe` for each object it holds and does not re-send `:update` (`artemis_client.md` 3.6). The fresh state would then come only through `recover`, which it does not read (M2, M5). A new connection is anonymous on the server, which does not matter to a client that never logs in.

**M11. Strings.** Names and references that hold `'`, `"` or `\` reach the client with the service's escape characters in them (V5).

Not a mismatch but a limit: the client never calls search, `info`, or any write; nothing in it exercises those actions.

---

## 10. Changed since main

Service tree (the only differences between the two commits' `svc/`):

* `RMBase.js:29`: class 70 `sParam` is `'twRMRootIx'`, was `''`. `subscribe` to a root now passes the index and works; on main it sent no index and always failed with `-1`.
* `utils.js:85-87`: the room name is read from `.ObjectHead.Self.wClass` and `.ObjectHead.Self.twObjectIx`; on main `.pObjectHead.wClass_Object` and `.pObjectHead.twObjectIx`. The variable is now declared with `let`. (`utils.js:143`: the commented room name changed the same way.)
* `RMCObject.js`: `RMCObject:orbit_spin` (`set_RMCObject_Orbit_Spin`, 4 values) is replaced by `RMCObject:orbit` (`set_RMCObject_Orbit`, 9 values); `RMCObject:transform` (`set_RMCObject_Transform`, 10 values) is replaced by `RMCObject:position`, `:rotation`, `:scale`; new `RMCObject:precession`, `:ring`, `:spin`. IO actions: 20, were 15.
* `RMCObject.js:143`, `RMRoot.js:87`: `Orbit_Spin_tmPeriod`, `Orbit_Spin_tmOrigin` are renamed `Orbit_Spin_dttxPeriod`, `Orbit_Spin_dttxOrigin` in the two `rmcobject_open` lists.
* Nothing else: `mapbase.js`, `handler.json`, `RMTObject.js`, `RMPObject.js`, the config folders, `package.json` and the three npm packages are the same.

Seen through the service because the database changed:

* The four REST `update` routes work on MySQL: `get_RMRoot`, `get_RMCObject`, `get_RMTObject`, `get_RMPObject` now exist there.
* Every `Object` text, the `recover` payload and the `refresh` payload have the version-003 shapes (`physical.md` sections 3 and 9); `pControl` is nested.
* The database escapes strings in its JSON, so the adapter's stored escapes now show in what clients read (V5); on main they were what kept the JSON valid.
* `OWNER` events are gone and owner changes fail (V8).
* Handler IO actions: 56, were 51. Event names with auth: 58, were 53.

Unchanged faults: V1 to V7, V9 to V12, and search.

---

## 11. Checklist

| File | Covered |
|---|---|
| `svc/Handlers/RMBase.js` | covered (1.1, 3.1-3.3) |
| `svc/Handlers/RMRoot.js` | covered (1.2) |
| `svc/Handlers/RMCObject.js` | covered (1.3, 3.4) |
| `svc/Handlers/RMTObject.js` | covered (1.4, 3.4) |
| `svc/Handlers/RMPObject.js` | covered (1.5, 3.4; `physical.md` 0) |
| `svc/handler.json` | covered (0) |
| `svc/mapbase.js` | covered (6, 7.1, 7.4, 7.5) |
| `svc/utils.js` | covered (3.2, 3.4, 4.2, 5) |
| `svc/config/MySQL/server.js`, `Railway/server.js`, `SQL_Server/server.js` | covered (7.1) |
| `svc/config/MySQL/settings.json.sample`, `Railway/settings.json`, `SQL_Server/settings.json.sample` | covered (7.6) |
| `svc/config/MySQL/package.json`, `Railway/package.json`, `SQL_Server/package.json` | covered (sources: dependency ranges) |
| `svc/config/MySQL/install.js`, `MySQL/sample.js` | covered (7.6; `physical.md` 2.1) |
| `svc/config/Railway/install.js`, `SQL_Server/install.js`, `SQL_Server/sample.js` | not read line by line: install-time only, same role as the MySQL ones |
| `package.json` (root) | covered (7.3: the build scripts that fill `dist/` and `web/`) |
| `sample/objects/capsule.glb`, `duck.glb` | covered as files served (7.3, 7.4); contents not examined |
| `README.md` | skimmed for behaviour; none beyond the above |
| `db/` | empty submodule; the database is `physical.md`, `search.md` |
| `sa/` | empty submodule; the site it would put in `web/` is not specified |
| npm `@metaversalcorp/mvsf@0.3.41` `server.js`, `handler.js` | covered (0, 2, 4.1, 7.1, 7.3); `service.js` (a Windows service installer) not part of behaviour |
| npm `@metaversalcorp/mvsql_mysql@0.1.7` `server.js` | covered (4.3, 4.4) |
| npm `@metaversalcorp/mvsql_mssql@0.1.2` `server.js` | covered for `Compose` (4.3); `Exec*` read, not specified |
| `spec/artemis_client.md` | compared (9) |

---

## 12. Against the vendor's documentation

Read for this section (as data): `stock003/MSF_Map_Svc/README.md`; `stock003/MSF_Map_Db/Docs/` (`Core-Concepts.md`, `Event-System.md`, the RMPObject and search pages); the commit messages of the database commit `8fd1361`, the service commit `315d1b0` and the client commit RMAP `c4e7945`; `SneezeDoc` (`docs/api/msf/MSF.md`, `CHAIN.md`, `docs/api/scene/*.md`, `docs/api/network/*.md`, `docs/systems/msf.md`, `scene.md`, `wasm.md`, `network.md`, `docs/spec/index.md`, `docs/spec/msf-node-tree.md`, `docs/architecture/sneeze-architecture.md` for RMAP, the examples); `start-fabric` (`README.md`, `editor-setup.md`, `using-the-editor.md`, the three JSON files, `worker/index.js`). The SneezeDoc and start-fabric files named by the coordinator were fetched again from `raw.githubusercontent.com` on 2026-12-23 into `scratchpad/docs003/` and are byte-identical to the copies of 2026-12-22 under `spec/src/` (SneezeDoc head `11a1670`, 2026-12-10; start-fabric head `650d480`, 2026-12-15).

Two further vendor pages were used because copies were already in the scratchpad (`scratchpad/omb/`, taken 2026-12-22): the wiki pages `omb.wiki/en/MSF_Map_Svc` and `omb.wiki/en/MSF_Map_Svc/Core-Concepts`. They are cited as "wiki, Core-Concepts" with the section heading, since the copy is plain text without stable line numbers. The wiki's pages `MSF_Map_Svc/Real-Time-Events`, `MSF_Map_Svc/RMBase` and `MSF_Map_Svc/Handler-Architecture` are named there ("Event polling, broadcasting, and the subscribe model"; "Subscribe and Unsubscribe — base handler for all object types"). They were not in the sources given and were not fetched. They are the place where the vendor is most likely to state what `unsubscribe` answers and how `recover` and `refresh` are sent.

### 12.1 What the documentation says about each broken item, mismatch and undetermined item

| Item | The documentation | Result |
|---|---|---|
| V1 `unsubscribe` leaves nothing and never answers | "Subscribe/Unsubscribe — Clients can subscribe to specific objects and receive live updates" (wiki, MSF_Map_Svc, Overview); `RMBase.js` is "Base handler, subscribe/unsubscribe" (`README.md:272`). Nothing on what `unsubscribe` does or answers. | That it leaves the object's room follows from V3. The acknowledgement is not documented; `{ nResult: 0 }` stays an assumption. |
| V2 `subscribe` to an unknown class never answers | Not mentioned. | Not settled. |
| V3 per-object rooms or global | "MSF_Map_Svc drains the events and pushes them to the clients subscribed to the changed object, so a change made by one user is seen by everyone looking at that object." (`Docs/Event-System.md:3`); "Stay current - every change is pushed to the clients looking at the changed object." (`Docs/Core-Concepts.md:12`); "MSF_Map_Svc pushes it to the clients subscribed to the changed object" (`Docs/Core-Concepts.md:167`); "Clients can subscribe to specific objects. When they subscribe, they join a Socket.IO channel identified by the object's class and ID." (wiki, Core-Concepts, Real-Time Events); "recover reads the nested ObjectHead (ObjectHead.Self.wClass / twObjectIx) to name the subscription channel" (commit message `315d1b0`). The same wiki paragraph also says the event queue "broadcasts them over Socket.IO". | Settled: the intent is delivery to the subscribers of the object the event is about, room `<Self.wClass>-<Self.twObjectIx>`. Corrected in place in V3. `bGlobalNotify` is documented nowhere beyond the settings comment. |
| `subscribe`: where the state is returned | "The subscribe action also returns the object's current state so the client can synchronize immediately." (wiki, Core-Concepts, Real-Time Events) | The state is meant to come with `subscribe`. Whether in the acknowledgement or in a `recover` event is not said; the code sends `recover` and an empty acknowledgement. |
| `recover` / `refresh` as object or as string (M2) | "Each event is returned as one JSON object in an `Object` column" (`Docs/Event-System.md:138`): this is the database's output, not the wire. No document states the Socket.IO argument type. | Not settled by documentation. Code against code: the service emits objects (`utils.js:90-95`, `:145`); the client parses a string (`Net.cpp:333`, unchanged at RMAP `c4e7945`). |
| `pControl` flat or nested (M3) | Nested: the documented event is `"pControl": { "Self": { "wClass": 71, "twObjectIx": 42 }, "Child": { "wClass": 0, "twObjectIx": 0 }, "wFlags": 16, "twEventIz": 7 }` (`Docs/Event-System.md:143-148`); "event control blocks carry Self and Child, and refresh events carry only the changed fields" (commit message `8fd1361`); the client was changed the same day to read it (RMAP `c4e7945`). | Settled: nested. M3 is resolved in the client; corrected in place. |
| How a client applies a `refresh` | "A client merges an event into its copy of the object: for each group the event carries, it first removes every key of that group, then copies in the event's keys." (`Docs/Event-System.md:79`); the groups are placement, colour, resource (`:73-77`) | New information for a client; nothing for the server to do beyond sending the documented keys. |
| V4 search | See `search.md` section 10. | — |
| V5 stored escapes | Nothing on the service's string handling. See `physical.md` 11.1, B2. | Still inferred. |
| V6 loose key comparison | "Clients log in by providing an admin key (`acToken64U_RP1`) that matches the key in the server's settings. On success, the session's `twRPersonaIx` is set to 1, which is included in subsequent Socket.IO queries. AuthSimple is not a full authentication model — it is a placeholder" (wiki, Core-Concepts, Authentication); "`key` (admin password)" (`README.md:111`) | Settled as far as it goes: the token must match the key. An empty key is not discussed. |
| V7 null payload throws | Not mentioned. | Not settled. |
| V8 owner | `physical.md` 11.1, B1: settled, owner changes succeed with no event. `Docs/Core-Concepts.md:183` says it of every class ("`_Owner` records no event"). | Settled for all four classes. |
| V9 / M1 the `/fabric/` text | The service's documented client is "MVMF ... The recommended client interface is the MVRP_Map model (an MVMF model class), which abstracts the Socket.IO action strings" (wiki, Core-Concepts, The Three-Layer Stack). The Sneeze form of a service entry is documented in `start-fabric/02-start.json:2` and in the SDK (`fabric.md`). | Settled as to what it is: `/fabric/` serves the older JavaScript client. No vendor document gives a `/fabric/` text for the Sneeze client. |
| V10 dirty pooled connection, V11 events deleted before sending, V12 `Param` | "Each call returns up to 100 events, oldest first, removes them from `RMEvent`, and returns the number still waiting." (`Docs/Event-System.md:49`) | V11: delete-on-read is documented as the design; loss on a failed send is not discussed. V10, V12: not mentioned. |
| M4 `unsubscribe` acknowledgement | As V1. | Not settled. |
| M5 the client's `on ("*")` | Not a server matter; no document. `Net.cpp` is unchanged at RMAP `c4e7945`. | Unchanged. |
| M6 TLS | "SSL certificate (Let's Encrypt or existing trusted certificate)" is a requirement (`README.md:39`) | The vendor expects TLS on the service. |
| M9 owner not sent | "The owner (`Owner_twRPersonaIx`) is stored but never written." (`Docs/Core-Concepts.md:148`) | Settled: by design. |
| Polling interval | "An event queue polls the database every second for new events (`etl_Events`)" (wiki, Core-Concepts, Real-Time Events) | Agrees with section 5. |
| Reads without login | "`get_<Class>_Update` - for a session (takes `twRPersonaIx`); `get_<Class>` - without a session" (`Docs/Core-Concepts.md:173-174`); `@twRPersonaIx` "must be >= 0" (`Docs/RMPObject-Get.md:43`) | Agrees with section 6. |

### 12.2 Where the documentation and the version-003 code disagree

| # | Documentation | Code | Newer |
|---|---|---|---|
| 1 | Events go "to the clients subscribed to the changed object" (`Docs/Event-System.md:3`, `Core-Concepts.md:12`, `:167`) | Every event goes to room `GLOBALREFRESH`, joined by every socket (`utils.js:143`, `mvsf/server.js:110-111`) | Documentation 2026-12-23; the code line is unchanged since main. The documentation states the intent. |
| 2 | "Result Formatter (MemResult or RawResult) ... MemResult — Parses the JSON Object column from the first recordset into a Parent object, and remaining recordsets into aChild[] arrays. Used by get_*_Update procedures." (wiki, Core-Concepts, Query Pipeline) | Only `RawResult` exists (`utils.js:32-36`); `Object` goes out as text in `aResultSet`. The Sneeze client reads exactly that (`artemis_client.md` 4.5). | The wiki page is undated in the copy; the code and the current client agree with each other, so the wiki describes an earlier or another build. |
| 3 | "RMCObject ... Celestial object endpoints (14 actions)" (wiki, MSF_Map_Svc, API Reference) | 20 Socket.IO actions (section 1.3); main had 15 | The code is newer. |
| 4 | Handler roles: "RMCObject.js # Container objects", "RMPObject.js # Placeholder objects", "RMTObject.js # Transform objects" (`README.md:274-276`) | Celestial, physical, terrestrial (the database documentation, the wiki and the code) | The README labels are wrong; no effect. |
| 5 | "`utils.js` # SQL helpers (RunQuery, RunQuery2, InitSQL, EventQueue)" (`README.md:269`); "adds authentication" (wiki) | As described; authentication is one shared key | Agrees. |
| 6 | The draft format's map-service record: flat `ObjectHead` keys `wClass_Self`, `twObjectIx_Self`, `wClass_Parent`, `twObjectIx_Parent`, `wFlags`, `twEventIz`, and "`wFlags` — What the record is (an insertion, a deletion, an update)" (`SneezeDoc/docs/spec/msf-node-tree.md:531-536`); body keys `sType` (a word), `sName`, `sSubtype`, `dtxPeriod` (`:132-135`, `:95`) | Nested `ObjectHead.Parent` / `.Self`; `wFlags` 32 or 16 says full or partial, and open, close and change are the event's `pControl.wFlags` 1, 2, 16; body keys `bType`, `bSubtype`, `bFiction`, `wsName`, `dttxPeriod` (`physical.md` 3.3-3.5; `Docs/Core-Concepts.md:125-130`) | The draft is from 2026-12-10 or earlier; version-003 and the client change are from 2026-12-23. The code is newer, and the client reads the code's keys. |
| 7 | "`twObjectIx` ... 64-bit integers ... must be written as plain integers, with no decimal point and no exponent" (`msf-node-tree.md:76-79`) | Integers are written plain (`physical.md` 3.1); the service then parses `refresh` text with `JSON.parse`, which cannot hold integers above 2^53 exactly, the hazard the same paragraph warns of | Agrees for text; a hazard in the `refresh` path only. |
| 8 | "`sName` ... At most 47 characters (UTF-16 code units)" (`msf-node-tree.md:135`); "`Resource.sReference` currently has a 127-character limit" (`start-fabric/README.md:20`) | The database holds 48 and 128 (`physical.md` 2.1) | The client's limits are one less than the columns; a 48-character name is stored and then cut by the client. |
| 9 | SneezeDoc: services are an array of `{ name, type, endpoint, modules }` (`docs/systems/msf.md:53`; `docs/api/msf/MSF.md:212`, `:277-285`) | The engine reads `Services` as an object keyed by name with free-form values (`artemis_client.md` 1.1-1.2; `start-fabric/02-start.json:2`) | SneezeDoc is older (2026-12-10); see `fabric.md`. |

### 12.3 Is there a normative specification of the wire protocol

No. There is no versioned protocol specification, no schema (JSON Schema, AsyncAPI, OpenAPI) and no interface description for the Socket.IO protocol of the map service anywhere in these sources: not in the service repository (a README about installation), not in the database repository (descriptive pages), not in SneezeDoc, not in start-fabric.

What exists, nearest first:

1. `SneezeDoc/docs/spec/msf-node-tree.md`, "MSF Node Tree Format", "**Status: DRAFT.**" (line 13), listed under "Specifications ... The exact formats the engine reads" (`docs/spec/index.md:11-21`). Its section 9, "The map-service form" (lines 522-538), is seventeen lines: a record is a node without `aChild`, with an `ObjectHead`, and "An update may send only the keys that changed." It says nothing of Socket.IO, event names, `subscribe`, `recover`, `refresh`, acknowledgements, rooms or login, and its key names are not the ones version-003 and the client use (12.2, row 6).
2. `MSF_Map_Db/Docs/Core-Concepts.md:119-163` and `Event-System.md`: descriptive, same commit as the code, exact about keys and event types, silent about the transport.
3. The wiki pages for the service: descriptive; partly behind the code (12.2, rows 2 and 3).

The vendor's architecture document explains why: "RMAP specifies no wire format at all. The standard is the model contract — the class definition — not the payload." and RMAP "is not yet a formal standard" (`SneezeDoc/docs/architecture/sneeze-architecture.md:770`, `:764`). The wire protocol is whatever the service and the vendor's client adapter (`RMAP_Svc_SocketIO`, `Map`) agree on; the code of those two is the only exact statement of it.
