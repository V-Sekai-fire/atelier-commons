# fdbserver/spatial_fabric/CMakeLists.txt -- the spatial fabric codecs, the map's rules and their tests.
#
# Part of the one tree: added from fdbserver/CMakeLists.txt, built with the tree's compiler, OpenSSL and
# rapidjson. The codecs are headers over the standard library, OpenSSL and rapidjson, with no Flow and no
# fdbclient in them, so `spatial_fabric` is an INTERFACE library and the tools below link nothing else.

# rapidjson is included as a system directory: its headers use std::iterator, which newer compilers
# deprecate, and a warning there is not one to fix here.
add_library(spatial_fabric INTERFACE)
target_include_directories(spatial_fabric INTERFACE ${CMAKE_SOURCE_DIR})
target_include_directories(spatial_fabric SYSTEM INTERFACE ${CMAKE_SOURCE_DIR}/contrib/rapidjson)
# The number printer the Godot engine uses, copied from the Godot source the flake pins. A gate compares the copy.
target_include_directories(spatial_fabric SYSTEM INTERFACE ${CMAKE_SOURCE_DIR}/contrib/grisu2)
target_link_libraries(spatial_fabric INTERFACE OpenSSL::Crypto)

# The gate workload (fdbserver/workloads/spatial_fabric_gate.cpp) runs these headers, so the workload
# library takes their include roots, rapidjson and OpenSSL from here. Done from this directory, and not in
# workloads/CMakeLists.txt, so that the library builds, which leave this directory out, see no change.
if(TARGET fdbserver_workloads)
  target_link_libraries(fdbserver_workloads PRIVATE spatial_fabric)
endif()

# .#fdbserver builds from a source without tools/, so that an edit to a tool leaves it alone.
if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/tools")
  return()
endif()

# ---- spatial_fabric_codec_test: every codec against bytes fixed outside it (a test driver) ----
# Standards' vectors, the stock engine's own signed file (corpus/), a stock deployment's fabric and module,
# results worked by hand, and a planted control beside each group. No FoundationDB, no socket, no clock.
add_executable(spatial_fabric_codec_test tools/spatial_fabric_codec_test.cpp)
target_link_libraries(spatial_fabric_codec_test PRIVATE spatial_fabric)
target_compile_options(spatial_fabric_codec_test PRIVATE -Wall -Wextra -Werror)
set_target_properties(spatial_fabric_codec_test PROPERTIES EXCLUDE_FROM_ALL TRUE)

