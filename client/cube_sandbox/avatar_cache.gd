# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Where avatars that are too large for the tree are kept: outside it, in the user's data directory. The client's
## default avatar is there when tools/fetch_vrm1_samples.gd has fetched it (default_avatar).

const MIRE_FILE := "VRM_mire.vrm"
const MIRE_URL := "https://raw.githubusercontent.com/chibifire-stages/character-mire/cc9e4fb76fc523aaa5d26a09facb485f4833c24f/vsk_default/scenes/test/mire/VRM_mire.vrm"
const MIRE_SHA256 := "f55383a06b98bdd5f9858fd5eaf562d0e393badfe50744c7be991e2b911dd485"
## Two of the VRM consortium's own samples of VRM 1.0, by commit: for the checks that such a file is read, and the second
## is what the client wears.
const SEED_SAN_FILE := "Seed-san.vrm"
const SEED_SAN_URL := "https://raw.githubusercontent.com/vrm-c/vrm-specification/94e82dd346fa6cf0337c4421728640e5252dd38e/samples/Seed-san/vrm/Seed-san.vrm"
const SEED_SAN_SHA256 := "624d0d554bc205bbdc33e22a68a2c3c20edebb3e573011ead8878a65e5329b23"
const TWIST_SAMPLE_FILE := "VRM1_Constraint_Twist_Sample.vrm"
const TWIST_SAMPLE_URL := "https://raw.githubusercontent.com/vrm-c/vrm-specification/94e82dd346fa6cf0337c4421728640e5252dd38e/samples/VRM1_Constraint_Twist_Sample/vrm/VRM1_Constraint_Twist_Sample.vrm"
const TWIST_SAMPLE_SHA256 := "12c2b97e95e700783a6a550dc0eee2d7880aeedccef9ae67bc4c5a2f0f2631a2"
## The standard VRM 1.0 files the checks read: [file, address, sha256].
const VRM1_SAMPLES: Array = [[SEED_SAN_FILE, SEED_SAN_URL, SEED_SAN_SHA256], [TWIST_SAMPLE_FILE, TWIST_SAMPLE_URL, TWIST_SAMPLE_SHA256]]


static func directory() -> String:
	return OS.get_data_dir().path_join("atelier-client").path_join("avatars")


static func mire_path() -> String:
	return directory().path_join(MIRE_FILE)


static func seed_san_path() -> String:
	return directory().path_join(SEED_SAN_FILE)


static func twist_sample_path() -> String:
	return directory().path_join(TWIST_SAMPLE_FILE)


## The avatar a tracked person wears when none is named: the VRM consortium's twist sample, whose file has springs and
## colliders of its own; Mire where only she has been fetched; or "none".
static func default_avatar() -> String:
	for path: String in [twist_sample_path(), mire_path()]:
		if FileAccess.file_exists(path):
			return path
	return "none"
