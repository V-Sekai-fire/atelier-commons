# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Where avatars that are too large for the tree are kept: outside it, in the user's data directory. The client's
## default avatar is Mire's own VRM there when tools/fetch_mire_avatar.gd has fetched it, and none otherwise.

const MIRE_FILE := "VRM_mire.vrm"
const MIRE_URL := "https://raw.githubusercontent.com/chibifire-stages/character-mire/cc9e4fb76fc523aaa5d26a09facb485f4833c24f/vsk_default/scenes/test/mire/VRM_mire.vrm"
const MIRE_SHA256 := "f55383a06b98bdd5f9858fd5eaf562d0e393badfe50744c7be991e2b911dd485"


static func directory() -> String:
	return OS.get_data_dir().path_join("atelier-client").path_join("avatars")


static func mire_path() -> String:
	return directory().path_join(MIRE_FILE)


## The avatar a tracked person wears when none is named: Mire, or "none" when the file has not been fetched.
static func default_avatar() -> String:
	return mire_path() if FileAccess.file_exists(mire_path()) else "none"
