# fdbserver/netphys/CMakeLists.txt — Plan I Stage 1: the libnetphys layer + the netphysd sidecar.
#
# ADDITIVE ONLY. Added to the build via a single `add_subdirectory(fdbserver/netphys)` line in the
# root CMakeLists.txt. fdbserver.cpp is NEVER edited; neither is any existing target's link list here.
# The gate (Stage 2) adds `netphys` to fdbserver_workloads' link list in workloads/CMakeLists.txt --
# the ONE sanctioned place libnetphys and fdbserver internals meet.

# ---- libnetphys: the runtime-neutral layer ------------------------------------------------------
# The core (NetphysCore.h) is templated over the NetphysTxn concept (seam A) + IIoDriver (seam B), so
# most of it is header-only and instantiated by whoever links it. The concrete, flow-free TUs are the
# wire codecs (now) and the carved RelEngine evaluator (once FENCE lands + the box frees).
add_library(netphys STATIC
  NetphysWire.cpp
  NetphysFeed.cpp
  TranslatedGuest.cpp
  # The carved COMPUTE layer is header-only, by necessity: the interpreter (FlowRV.h), the relational
  # evaluator (RelEngine.h) and the core (NetphysCore.h: rebacApply / doGuardedCommit / query / the ELF
  # asset fold / the 64 Hz tick / the fz edge pump) are all TEMPLATED over the NetphysTxn concept (seam
  # A), so they are instantiated in each consumer TU -- the gate over the Flow Transaction adapter, and
  # netphysd over the libfdb_c CTask adapter. That is exactly what keeps libnetphys.a flow-free: Flow is
  # named only where the gate instantiates the templates, never in this archive.
)
target_include_directories(netphys PUBLIC
  ${CMAKE_SOURCE_DIR})                 # so #include "fdbserver/netphys/*.h" resolves

# The CRUX of the seal: libnetphys links fz (the sans-io transport) and, later, the physics guest ELF
# data output -- but NOTHING from flow / fdbclient / fdbserver internals. Do not add fdbserver_* or
# flow targets here; the Nix why-depends check (Stage 7) asserts this closure is flow-free.
target_link_libraries(netphys PUBLIC
  fz_ca
  fz_quic)

# NETPHYS_TRANSLATED_GUEST is what tools/guest_translator.cpp wrote from the physics guest's ELF. No output of
# the flake makes it yet. Left empty, every guest is interpreted, and the role says so.
set(NETPHYS_TRANSLATED_GUEST "" CACHE FILEPATH "The physics guest as C++")
if(NETPHYS_TRANSLATED_GUEST)
  target_sources(netphys PRIVATE ${NETPHYS_TRANSLATED_GUEST})
  # FlowRV fuses once and rounds without a flag, and nothing is fused that the guest does not fuse.
  set_source_files_properties(${NETPHYS_TRANSLATED_GUEST} PROPERTIES
    COMPILE_OPTIONS "-mfma;-msse4.1;-ffp-contract=off;-fno-math-errno")
  target_compile_definitions(netphys PRIVATE NETPHYS_HAS_TRANSLATED_GUEST)
endif()

# What NetphysHost.h calls that is not in the C library: nothing on POSIX, the system DLLs' import libraries on Windows.
find_package(Threads REQUIRED)
add_library(netphys_host INTERFACE)
if(WIN32)
  target_link_libraries(netphys_host INTERFACE ws2_32 winmm bcrypt Threads::Threads)
endif()
# target_link_libraries(netphys PUBLIC physics_guest_elf)   # TODO Stage 3/7: the rv64gc ELF data dep

# ---- netphysd: the sealed sidecar binary (its OWN main; NOT add_flow_target) --------------------
# Plain add_executable so no flow/Net2 is dragged in -- the binary links ONLY libnetphys + libfdb_c +
# fz. This is the deploy artifact; under Nix it becomes the .#netphysd output whose closure excludes
# fdbserver internals.
#
# NETPHYS_LIBFDB_C_PREFIX names an installed libfdb_c (lib/libfdb_c.so, include/foundationdb/). The Nix
# build sets it so netphysd links the prebuilt library, and a change here does not recompile libfdb_c.
# Left empty, netphysd links the in-tree fdb_c target.
# Everything below is netphysd's or a tool's. .#fdbserver builds from a source without netphysd_main.cpp.
if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/netphysd_main.cpp")
  return()
endif()
set(NETPHYS_LIBFDB_C_PREFIX "" CACHE PATH "Prefix of a prebuilt libfdb_c for netphysd to link")
if(NETPHYS_LIBFDB_C_PREFIX)
  add_library(netphys_fdb_c SHARED IMPORTED)
  set_target_properties(netphys_fdb_c PROPERTIES
    IMPORTED_LOCATION "${NETPHYS_LIBFDB_C_PREFIX}/lib/libfdb_c.so"
    IMPORTED_NO_SONAME TRUE            # NEEDED records libfdb_c.so, not a store path
    INTERFACE_INCLUDE_DIRECTORIES "${NETPHYS_LIBFDB_C_PREFIX}/include")
  set(netphys_fdb_c_target netphys_fdb_c)
  set(netphys_fdb_c_include_dirs "")
else()
  set(netphys_fdb_c_target fdb_c)
  set(netphys_fdb_c_include_dirs ${CMAKE_SOURCE_DIR}/bindings/c)  # foundationdb/fdb_c.h
endif()
add_executable(netphysd netphysd_main.cpp)
target_include_directories(netphysd PRIVATE
  ${CMAKE_SOURCE_DIR}
  ${netphys_fdb_c_include_dirs})
target_link_libraries(netphysd PRIVATE
  netphys
  netphys_host
  ${netphys_fdb_c_target})             # the official client lib == the sealed seam to FDB
# atelierd: the generic document and blob store. atelier_http.cpp includes
# atelier_store.h only; atelier_fdb.cpp is the only TU that includes fdb_c.h.
add_executable(atelierd atelierd_main.cpp atelier_fdb.cpp)
target_include_directories(atelierd PRIVATE
  ${CMAKE_SOURCE_DIR}
  ${netphys_fdb_c_include_dirs})
target_link_libraries(atelierd PRIVATE ${netphys_fdb_c_target})
set_target_properties(atelierd PROPERTIES EXCLUDE_FROM_ALL TRUE)
# HTTP/store tests against MemoryStore only: no fdb_c.h, no cluster.
add_executable(atelier_store_test atelier_store_test.cpp atelier_http.cpp)
target_include_directories(atelier_store_test PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
set_target_properties(atelier_store_test PROPERTIES EXCLUDE_FROM_ALL TRUE)
# String-tuple encoding tests: keys must be 0x02 string tuples, not 0x01 bytes.
add_executable(tuple_string_test tuple_string_test.cpp)
target_include_directories(tuple_string_test PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(tuple_string_test PROPERTIES EXCLUDE_FROM_ALL TRUE)
# netphysd is excluded from the default `all`: it is built explicitly (ninja netphysd) / via its Nix
# output, so it never perturbs the fdbserver gate build.
set_target_properties(netphysd PROPERTIES EXCLUDE_FROM_ALL TRUE)

# netphysd with defects planted by NETPHYSD_PLANT, which the live gate of people must fail. Never deployed.
add_executable(netphysd_planted EXCLUDE_FROM_ALL netphysd_main.cpp)
target_compile_definitions(netphysd_planted PRIVATE NETPHYSD_PLANTED)
target_include_directories(netphysd_planted PRIVATE ${CMAKE_SOURCE_DIR} ${netphys_fdb_c_include_dirs})
target_link_libraries(netphysd_planted PRIVATE netphys netphys_host ${netphys_fdb_c_target})

# ---- netphys_wtclient: the headless two-session WebTransport client (a test driver, NOT deployed) ----
# Links libnetphys (== fz_quic + fz_ca + the wire codecs) only -- NO fdb_c. It opens two real UDP
# sockets and drives the grab/throw/release/reset scenario against a running netphysd, standing in for
# two browser tabs (it presents the mTLS client leaf a browser cannot).
add_executable(netphys_wtclient netphys_wtclient.cpp)
target_include_directories(netphys_wtclient PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(netphys_wtclient PRIVATE netphys)
set_target_properties(netphys_wtclient PROPERTIES EXCLUDE_FROM_ALL TRUE)

# Everything below is a tool or a proof. .#netphysd builds from a source without tools/.
if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/tools")
  return()
endif()

# ---- netphys_loadclient: N bot sessions that grab cubes and stream STATE at a set rate (a load driver) ----
# Links libnetphys only, like netphys_wtclient. `netphys_loadclient self-test` checks its session count and
# pacing against a loopback stub of netphysd's edge, so it needs no FDB and no netphysd.
add_executable(netphys_loadclient tools/netphys_loadclient.cpp)
target_include_directories(netphys_loadclient PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(netphys_loadclient PRIVATE netphys)
set_target_properties(netphys_loadclient PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- resident_proof: the standalone determinism/physics proof harness (a test driver, NOT deployed) ----
# It drives the real content-addressed guest ELF through the real carved FlowRV interpreter over the per-
# tick NETPHYS_TICK protocol -- no FDB, no network -- so a double-run with a different entropy/clock seed
# must produce a bit-identical per-tick digest sequence (the BUGGIFY determinism bar, isolated to the
# compute path). It links libnetphys for the frame builder and the hold bookkeeping (NetphysSnapshot.h and
# NetphysHold.h include NetphysCore.h, which names fz). Built explicitly, never in all.
add_executable(resident_proof tools/resident_proof.cpp)
target_include_directories(resident_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(resident_proof PRIVATE netphys)
set_target_properties(resident_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- lease_differential: the Stage C island-lease differential check (a test driver, NOT deployed) ----
# Runs the REAL C++ lease transactions (NetphysLease.h) over an in-memory Txn on the exact #guard
# scenarios of domain/spec/Hidama/IslandLease.lean (PR #74) and asserts they match the Lean `apply`
# oracle -- including the split-brain crux (a superseded owner's commit fenced out) and the monotone
# release. Header-only deps (NetphysLease.h + NetphysKeys.h + INetphysTxn.h + tools/IslandLeaseReference.h,
# the one oracle it shares with ghost_differential); links nothing. Built explicitly, never in `all`.
add_executable(lease_differential tools/lease_differential.cpp)
target_include_directories(lease_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(lease_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- rebac_differential: the rebacApply commit-retry idempotency gate (a test driver, NOT deployed) ----
# Runs the REAL netphys::rebacApply (NetphysCore.h) over the in-memory Txn and asserts that a commit which
# LANDED its writes but reported commit_unknown_result (1021) replays idempotently: a GRAB/STATE must not
# double-bump the clock and a RELEASE must not report OUT_DENIED on the replay that re-reads its own cleared
# hold. It links libnetphys because NetphysCore.h names fz (the same reason resident_proof does), unlike the
# lease gate's header-only deps. Built explicitly, never in `all`.
add_executable(rebac_differential tools/rebac_differential.cpp)
target_include_directories(rebac_differential PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(rebac_differential PRIVATE netphys)
set_target_properties(rebac_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- hold_differential: the releaseLapsedHold commit-retry idempotency gate (a test driver, NOT deployed) ----
# Runs the REAL netphys::releaseLapsedHold (NetphysHold.h) over the in-memory Txn and asserts that a commit
# which LANDED its writes but reported commit_unknown_result (1021) replays to OUT_COMMITTED with the
# committed authority -- so the live caller refreshes island.authority instead of, next tick, re-reading the
# cleared hold and reporting OUT_DENIED (the stale-clock broadcast). Links libnetphys because NetphysHold.h
# includes NetphysCore.h, which names fz (the same reason rebac_differential does). Built explicitly.
add_executable(hold_differential tools/hold_differential.cpp)
target_include_directories(hold_differential PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(hold_differential PRIVATE netphys)
set_target_properties(hold_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- rebac_property: the PROPERTY-BASED generalization of rebac_differential (a test driver, NOT deployed)
# Same real netphys::rebacApply over the in-memory Txn, but the pre-state x action x player x commit-fault
# matrix is GENERATED by the vendored witness-cpp ladder (tools/third_party/witness, header-only, with its
# bundled doctest) and checked against a model written from the hidama authority spec. doctest provides the
# main(). Links netphys for the same reason rebac_differential does (NetphysCore.h names fz). EXCLUDE_FROM_ALL.
set(NETPHYS_WITNESS_INCLUDE ${CMAKE_CURRENT_SOURCE_DIR}/tools/third_party)
add_executable(rebac_property tools/rebac_property.cpp)
target_include_directories(rebac_property PRIVATE ${CMAKE_SOURCE_DIR} ${NETPHYS_WITNESS_INCLUDE})
target_link_libraries(rebac_property PRIVATE netphys)
set_target_properties(rebac_property PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- build_differential: the build commit (NetphysBuild.h) over the in-memory Txn (test driver) ----
add_executable(build_differential tools/build_differential.cpp)
target_include_directories(build_differential PRIVATE ${CMAKE_SOURCE_DIR} ${NETPHYS_WITNESS_INCLUDE})
target_link_libraries(build_differential PRIVATE netphys)
set_target_properties(build_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- planted builds (the witness-cpp discipline): a defect is planted at CONFIGURE time, never in the
# source. The function reads NetphysCore.h, string(REPLACE)s one defect in, aborts with FATAL_ERROR if the
# pattern did not match (the alarm when the header is reformatted), writes the mutated copy under the build
# tree, and builds rebac_property against it with that copy shadowing the real header (BEFORE, because
# `netphys` exports ${CMAKE_SOURCE_DIR} PUBLIC). Each planted build is marked WILL_FAIL, so a passing suite
# means every mutation was caught by a real property -- confirm WHICH property by running the binary (see
# the file header); WILL_FAIL alone also passes on a crash. CONFIGURE_DEPENDS re-plants when the header moves.
#
# The FATAL_ERROR alarm reads and pattern-matches NetphysCore.h at configure time, so it must not run during
# an ordinary `ninja fdbserver` configure: a later reformat of the resolve line would then abort the whole
# tree's configure, not just this test. Gate it behind an option that only the netphys-tools CI build (and a
# developer exercising the mutants) turns on; the green rebac_property target above is always available.
option(NETPHYS_PLANT_REBAC "Build the rebacApply mutant binaries for the property test's planted-build gate" OFF)
if(NETPHYS_PLANT_REBAC)
function(netphys_plant_rebac plant_name pattern_from pattern_to)
  set(core_header ${CMAKE_SOURCE_DIR}/fdbserver/netphys/NetphysCore.h)
  file(READ ${core_header} core_text)
  string(REPLACE "${pattern_from}" "${pattern_to}" mutated_text "${core_text}")
  if(mutated_text STREQUAL core_text)
    message(FATAL_ERROR
      "netphys_plant_rebac(${plant_name}): pattern not found in NetphysCore.h; it was reformatted -- update the plant")
  endif()
  set(plant_root ${CMAKE_CURRENT_BINARY_DIR}/planted/${plant_name})
  file(MAKE_DIRECTORY ${plant_root}/fdbserver/netphys)
  file(WRITE ${plant_root}/fdbserver/netphys/NetphysCore.h "${mutated_text}")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${core_header})
  add_executable(${plant_name} tools/rebac_property.cpp)
  target_include_directories(${plant_name} BEFORE PRIVATE ${plant_root})
  target_include_directories(${plant_name} PRIVATE ${CMAKE_SOURCE_DIR} ${NETPHYS_WITNESS_INCLUDE})
  target_link_libraries(${plant_name} PRIVATE netphys)
  set_target_properties(${plant_name} PROPERTIES EXCLUDE_FROM_ALL TRUE)
  add_test(NAME ${plant_name} COMMAND ${plant_name})
  set_tests_properties(${plant_name} PROPERTIES WILL_FAIL TRUE)
endfunction()

# (a) Drop the clock guard from the 1021 resolve: it then fires on a NOT-landed 1021 whenever rebacLanded is
# already true in the pre-state (STATE/TAKE with controller==P), dropping the write at clock c. Caught by the
# full-model property and by fault-independence; NOT by clock-bump (c is a legal value).
netphys_plant_rebac(rebac_property_plant_noguard
  "unknownResult && clockValue == committedClock &&"
  "unknownResult &&")

# (b) Disable the resolve entirely (the naive blind retry): a landed 1021 re-applies, double-bumping the clock
# to c+2 on GRAB/STATE/TAKE and re-reading the cleared hold as DENIED on RELEASE. Caught by the full-model,
# clock-bump and fault-independence properties.
netphys_plant_rebac(rebac_property_plant_blind
  "if (unknownResult && clockValue == committedClock &&"
  "if (false && unknownResult && clockValue == committedClock &&")
endif()

# ---- merge_differential / throw_across_proof: the Stage D merge/split checks (test drivers) ----------
# merge_differential checks the C++ merge determinism against IslandLease.lean's merge_bit_identical
# (#74). throw_across_proof drives NetphysMerge.h's 12-tick swept-AABB and shows a thrown body triggers
# the merge with lead time before interpenetration, the merged set is order-independent, and separation
# splits components. Header-only (NetphysMerge.h), link nothing; explicit targets, never in `all`.
add_executable(merge_differential tools/merge_differential.cpp)
target_include_directories(merge_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(merge_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

add_executable(throw_across_proof tools/throw_across_proof.cpp)
target_include_directories(throw_across_proof PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(throw_across_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- ghost_differential: the Stage E warm-standby failover differential check (a test driver, NOT deployed)
# Runs the REAL C++ failover transactions (leaseClaim / leaseCommitTick / leaseAdoptCheckpoint, NetphysLease.h)
# over an in-memory Txn on the fence scenarios of IslandLease.lean (slow_owner_fenced, returning_owner_fenced)
# plus the ghost adopt_checkpoint, and asserts the fence matches the Lean oracle -- no double-write on failover.
# Header-only deps (NetphysLease.h + NetphysKeys.h + INetphysTxn.h + tools/IslandLeaseReference.h); links
# nothing. Built explicitly.
add_executable(ghost_differential tools/ghost_differential.cpp)
target_include_directories(ghost_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(ghost_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- ghost_replay_proof: the Stage E hot-shadow determinism proof (a test driver, NOT deployed) --------
# A deterministic fixed-point sim (transcribed from IslandLease.lean's abstract sim) proving that op-log
# replay keeps a hot shadow bit-identical to the owner, and that a one-shot adopt_checkpoint reproduces the
# un-killed baseline with zero gap-tick replay and no freeze. Header-only; links nothing. Built explicitly.
add_executable(ghost_replay_proof tools/ghost_replay_proof.cpp)
target_include_directories(ghost_replay_proof PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(ghost_replay_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- predict_differential: the integer position predictor against its Lean spec (a test driver) ---------
# Reads Predict.lean's emitted vectors (tools/predict_golden.csv, vendored from contract-entity-packet) and
# requires netphys_motion_sample.h to match every displacement, and a planted rounding to miss some.
# Header-only; links nothing. Built explicitly, never in `all`.
add_executable(predict_differential tools/predict_differential.cpp)
target_include_directories(predict_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(predict_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- store_tuple_differential: the store v1 tuple codec against the Lean spec's corpus (a test driver) ----
# Reads the codec corpus (tools/store-tuple-v1.txt, generated from domain/spec/Hidama/Tuple.lean in
# hidama-fdb) and requires StoreTuple.h to pack, unpack and order every case, reject every non-canonical
# form, and a planted 0x02->0x01 control to then unpack. Header-only; links nothing. Built explicitly.
add_executable(store_tuple_differential tools/store_tuple_differential.cpp)
target_include_directories(store_tuple_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(store_tuple_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- store_catalog_differential: the store v1 catalog against the Lean spec's rows corpus (a test driver) ----
# Replays the rows corpus (tools/store-rows-v1.txt, generated from domain/spec/Hidama/StoreRowCases.lean in
# hidama-fdb) through StoreCatalog.h: each `schema` row joins or is refused and each row decodes or is
# rejected as the spec answers, and a planted row read before its `schema` row is rejected, then decodes.
add_executable(store_catalog_differential tools/store_catalog_differential.cpp)
target_include_directories(store_catalog_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(store_catalog_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- casync_programs_differential: the casync chunker and caibx writer against the spec's programs corpus ----
# Replays tools/store-programs-v1.txt (generated from hidama-fdb/domain/spec/Hidama/ProgramStore.lean in
# hidama-netphysd): every loaded program's blob, chunked again by contrib/fz/src/casync/casync_index.h, must
# hash to the address desync writes, and a planted zeroed-window chunker must miss. Links OpenSSL (SHA-512/256).
add_executable(casync_programs_differential tools/casync_programs_differential.cpp)
target_include_directories(casync_programs_differential PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(casync_programs_differential PRIVATE OpenSSL::Crypto)
set_target_properties(casync_programs_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- flowrv_differential: FlowRV.h against the frozen reference interpreter (a test driver) ----
# A random FP corpus with fflags/frm/fcsr reads and writes under every rounding mode, the resident guest
# through a scripted session, a planted control, and the host fenv-call budget. Header-only; links libdl
# for the fenv interposition. Built explicitly, never in `all`.
add_executable(flowrv_differential tools/flowrv_differential.cpp)
target_include_directories(flowrv_differential PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(flowrv_differential PRIVATE ${CMAKE_DL_LIBS})
set_target_properties(flowrv_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- flowrv_kanren_differential: a guest ELF as its ahead-of-time microKanren rules against FlowRV ----
# FlowRVKanren.h translates the ELF into RelEngine rules, one per basic block; every tick must match FlowRV
# bit for bit, and planted translator defects must diverge. Header-only; links nothing. Built explicitly.
add_executable(flowrv_kanren_differential tools/flowrv_kanren_differential.cpp)
target_include_directories(flowrv_kanren_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(flowrv_kanren_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- drive_spin_proof: a drive sleeps while its transaction is in flight, datagrams queued (a test driver) ----
# Opens netphysd's loop (NetphysDrive.h), queues a datagram on its UDP socket and counts the drive's wakeups
# against a budget, with a planted control that waits on the main loop's set. Header-only; needs threads.
find_package(Threads REQUIRED)
add_executable(drive_spin_proof tools/drive_spin_proof.cpp)
target_include_directories(drive_spin_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(drive_spin_proof PRIVATE Threads::Threads netphys_host)
set_target_properties(drive_spin_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- server_gauges_proof: a minute of known ticks gives the expected gauges, posted through REBAC ----
# A fixed clock, a strict ScopeMetrics decoder, a loopback stub collector, a planted dropped max and a node
# with no grant. Links libnetphys for picotls (the post) and needs threads for the stub.
add_executable(server_gauges_proof tools/server_gauges_proof.cpp)
target_include_directories(server_gauges_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(server_gauges_proof PRIVATE netphys Threads::Threads)
set_target_properties(server_gauges_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- space_feed_proof: netphysd's session table over real fz engines (a test driver, NOT deployed) ----
# An in-memory network and a virtual clock: no FDB, no sockets. Links libnetphys. Built explicitly.
add_executable(space_feed_proof tools/space_feed_proof.cpp)
target_include_directories(space_feed_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(space_feed_proof PRIVATE netphys)
set_target_properties(space_feed_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- route_differential: the Stage F Morton-placement + lease-routing gate (a test driver) -----------
# Runs the REAL Morton encoder (NetphysMorton.h) and the routing reads (NetphysRoute.h) over the same
# in-memory Txn as lease_differential: it asserts the encoder matches PositionalKey.lean on fixed
# vectors, that spatially-adjacent islands co-locate on one node while a far island is placed on
# another, and that a non-owner resolves the owner + endpoint and so redirects. Header-only; links
# nothing. Built explicitly, never in `all`.
add_executable(route_differential tools/route_differential.cpp)
target_include_directories(route_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(route_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- proximity_differential: the proximity-ownership rule (NetphysProximity.h) -----------------------
# Named cases plus seeded vectors whose picks hash to the constant the page mirror asserts. Header-only.
add_executable(proximity_differential tools/proximity_differential.cpp)
target_include_directories(proximity_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(proximity_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- interest_differential: which cubes netphysd feeds each session (NetphysInterest.h) ---------------
# Players walk a seeded world; what each session is fed must be the vis-check's halo 0, resting cubes included.
# A node that feeds everyone everything, and one that forgets a resting cube on entry, must fail. Header-only.
add_executable(interest_differential tools/interest_differential.cpp)
target_include_directories(interest_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(interest_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- people_on_tick_proof: people on the tick (people_on_tick.h) --------------------------------------
# The known answers of player_vectors.json, and what each viewer finds in its outbox; four planted controls must fail.
add_executable(people_on_tick_proof tools/people_on_tick_proof.cpp)
target_include_directories(people_on_tick_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(people_on_tick_proof PRIVATE Threads::Threads netphys netphys_host)
set_target_properties(people_on_tick_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- people_delivery_proof: everybody arrives, from a host that is busy (a test driver) ------------------
# Real fz engines, a virtual clock and a counted socket buffer; two planted controls must lose people.
add_executable(people_delivery_proof tools/people_delivery_proof.cpp)
target_include_directories(people_delivery_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(people_delivery_proof PRIVATE netphys)
set_target_properties(people_delivery_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- sight_rings_proof: how often a viewer is sent each thing there is (sight_rings.h) ----------------
# A seeded world judged by presence.md's words; six planted controls must fail. Header-only.
add_executable(sight_rings_proof tools/sight_rings_proof.cpp)
target_include_directories(sight_rings_proof PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(sight_rings_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- vischeck_differential: the halo-0 vis-check (NetphysVisCheck.h) ---------------------------------
# Named cases plus seeded vectors whose seen-sets hash to one constant, and the no-hysteresis / per-layer
# controls that must diverge (PRD.md section 6). Header-only.
add_executable(vischeck_differential tools/vischeck_differential.cpp)
target_include_directories(vischeck_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(vischeck_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- scaling_differential: the order of growth of halo-0 one-way messages (FLOW_LANES.md) ------------
# Steps a seeded world and counts cold = |halo0| and steady = |halo0 XOR halo0_prev| per viewer; at fixed
# density both are flat in N, and the crowding (density climbs) and quiet (no motion) controls must diverge
# and go to zero respectively. A reproducible count, not a wall time. Header-only.
add_executable(scaling_differential tools/scaling_differential.cpp)
target_include_directories(scaling_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(scaling_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- visgate_differential: the live visibility gate's judge (NetphysVisGate.h) ----------------------
# A known roster with a known halo-0 answer: correct observed-sets pass, and each planted defect (a missed
# required peer, a leaked far peer, a per-layer oracle, and the capacity blowouts) must fail. Header-only.
add_executable(visgate_differential tools/visgate_differential.cpp)
target_include_directories(visgate_differential PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(visgate_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- scene_rows_proof: an island's scene_place rows read back (NetphysScene.h) ------------------------
add_executable(scene_rows_proof tools/scene_rows_proof.cpp)
target_include_directories(scene_rows_proof PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(scene_rows_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- silent_island_proof: when a sleeping island goes silent (NetphysSilent.h) -------------------------
add_executable(silent_island_proof tools/silent_island_proof.cpp)
target_include_directories(silent_island_proof PRIVATE ${CMAKE_SOURCE_DIR})
set_target_properties(silent_island_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- seed: the local-cluster seeder (a bring-up helper, NOT deployed) ---------------------------
# Writes the content-addressed guest ELF asset relation + the initial cube world + the REBAC facts into
# a fresh local cluster over libfdb_c (the sealed seam), so run_local.sh can bring the world up without
# a hand-built binary. Links ONLY libfdb_c (the same seal and prebuilt prefix as netphysd). Built explicitly, never in `all`.
add_executable(seed tools/seed.cpp)
target_include_directories(seed PRIVATE ${CMAKE_SOURCE_DIR} ${netphys_fdb_c_include_dirs})
target_link_libraries(seed PRIVATE ${netphys_fdb_c_target})
set_target_properties(seed PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- conflict_probe: the zero-forks authority proof at the serializable-transaction level (NOT deployed)
# Two concurrent GRAB transactions on the same cube; exactly one commits, the other gets 1020 -> CONFLICT.
# libfdb_c only. A target so it builds on demand AND lands in the compile DB for clang-tidy.
add_executable(conflict_probe tools/conflict_probe.cpp)
target_include_directories(conflict_probe PRIVATE ${CMAKE_SOURCE_DIR} ${CMAKE_SOURCE_DIR}/bindings/c)
target_link_libraries(conflict_probe PRIVATE fdb_c)
set_target_properties(conflict_probe PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- tick_catch_up_proof: a tick steps the world for the time that has passed, and a ghost with it ---------
add_executable(tick_catch_up_proof tools/tick_catch_up_proof.cpp)
target_include_directories(tick_catch_up_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(tick_catch_up_proof PRIVATE netphys)
set_target_properties(tick_catch_up_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- netphysd_steps_differential: netphysd's step is what it was at f734a880 ----------------------------
# The same scripted run as netphysd_steps_f734a880.txt, whose lines the headers of that commit wrote.
add_executable(netphysd_steps_differential tools/netphysd_steps_differential.cpp)
target_include_directories(netphysd_steps_differential PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(netphysd_steps_differential PRIVATE netphys)
set_target_properties(netphysd_steps_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- role_step_differential: the recruited island authority steps the guest as netphysd does --------------
add_executable(role_step_differential tools/role_step_differential.cpp)
target_include_directories(role_step_differential PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(role_step_differential PRIVATE netphys)
set_target_properties(role_step_differential PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- carried_cube_proof: a carried cube is at its hand, in the island authority's steps, for a minute ------
add_executable(carried_cube_proof tools/carried_cube_proof.cpp)
target_include_directories(carried_cube_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(carried_cube_proof PRIVATE netphys)
set_target_properties(carried_cube_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)

# ---- island_machine_proof: what the island refuses, and what it asks of a world that is late ---------------
add_executable(island_machine_proof tools/island_machine_proof.cpp)
target_include_directories(island_machine_proof PRIVATE ${CMAKE_SOURCE_DIR})
target_link_libraries(island_machine_proof PRIVATE netphys flow)
set_target_properties(island_machine_proof PROPERTIES EXCLUDE_FROM_ALL TRUE)
