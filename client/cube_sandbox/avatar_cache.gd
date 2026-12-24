# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Where avatars that are too large for the tree are kept: outside it, in the user's data directory. The client's
## default avatar is Mire's own VRM there when tools/fetch_mire_avatar.gd has fetched it, and none otherwise.

const MIRE_FILE := "VRM_mire.vrm"
const MIRE_URL := "https://raw.githubusercontent.com/chibifire-stages/character-mire/cc9e4fb76fc523aaa5d26a09facb485f4833c24f/vsk_default/scenes/test/mire/VRM_mire.vrm"
const MIRE_SHA256 := "f55383a06b98bdd5f9858fd5eaf562d0e393badfe50744c7be991e2b911dd485"
## A standard VRM 1.0 file, for the check that one is read: the VRM consortium's own sample, by commit.
const SEED_SAN_FILE := "Seed-san.vrm"
const SEED_SAN_URL := "https://raw.githubusercontent.com/vrm-c/vrm-specification/94e82dd346fa6cf0337c4421728640e5252dd38e/samples/Seed-san/vrm/Seed-san.vrm"
const SEED_SAN_SHA256 := "624d0d554bc205bbdc33e22a68a2c3c20edebb3e573011ead8878a65e5329b23"


static func directory() -> String:
	return OS.get_data_dir().path_join("atelier-client").path_join("avatars")


static func mire_path() -> String:
	return directory().path_join(MIRE_FILE)


static func seed_san_path() -> String:
	return directory().path_join(SEED_SAN_FILE)


## The avatar a tracked person wears when none is named: Mire, or "none" when the file has not been fetched.
static func default_avatar() -> String:
	return mire_path() if FileAccess.file_exists(mire_path()) else "none"
