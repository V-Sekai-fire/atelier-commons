#!/usr/bin/env python3
"""Fail when first-party code hashes with FNV, beyond the sites the allowlist still carries.

FNV is not used here: a digest is BLAKE3 (contrib/blake3), or the digest another format's specification fixes.
The scan reads every tracked file that is ours and counts the lines that name FNV or carry one of its
constants: the 32- and 64-bit offset bases and primes in decimal and in hexadecimal, and the 64-bit basis
with its last digit missing, which four sites here use and a scan for the standard constants would miss.

gates/no_fnv_allowlist.tsv lists the sites that are left, one file a line with its count of lines. It only
shrinks. The check fails when a file is not listed, when a file has more lines than listed, and when it has
fewer, so that a site replaced leaves the list in the same change and cannot grow back.

Usage:
  check_no_fnv.py              scan the tree against the allowlist
  check_no_fnv.py --self-test  prove the scan catches planted uses and passes a third-party one first
  check_no_fnv.py --list       print every line the scan counts
"""

import argparse
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ALLOWLIST = "gates/no_fnv_allowlist.tsv"

# Not ours, or not code: each is left out of the scan, and the run prints the list.
NOT_SCANNED = {
    "**/thirdparty/**": "third-party code, kept as its upstream has it",
    "**/third_party/**": "third-party code, kept as its upstream has it",
    "**/*.lock": "lock files: the hashes of pinned inputs",
    "**/package-lock.json": "lock file: the hashes of pinned inputs",
    "fdbserver/spatial_fabric/corpus/**": "recorded answers of a stock deployment, kept byte for byte",
    "contrib/blake3/test/test_vectors.json": "the BLAKE3 reference repository's known answers, kept byte for byte",
    "layers/vsekaiCommons/design/**": "the design pages, which state this rule and name what it bans",
    "layers/vsekaiCommons/documentation/glossary/terms.json": "the glossary's cards: one says what this scan is",
    "layers/vsekaiCommons/documentation/glossary/CITATION.cff": "the glossary's references: one is the RFC of FNV",
    "layers/vsekaiCommons/documentation/glossary/references.json": "the same references, as a card shows them",
    "gates/scripts/glossary_references.tsv": "the record that each of those references was checked",
    "gates/scripts/check_no_fnv.py": "this scan",
    "gates/no_fnv.sh": "this scan's gate",
    ALLOWLIST: "this scan's allowlist",
}

# The name at the start of a word or after a lower-case letter (fnv1a, FNV_PRIME, cube_fnv, hashFnv). The
# three spellings are matched as written, so a run of letters in base64 text such as "tFNvKW" is not a name.
# "no_fnv" is this gate's own name, which a file may use to point at it.
NAME = r"(?<![A-Za-z0-9+/])(?<!no_)(?:fnv|FNV|Fnv)|(?<=[a-z0-9])Fnv"
# 1469598103934665603 is the 64-bit basis 14695981039346656037 without its last digit, so it matches both.
DECIMAL = r"(?<![0-9])(?:1469598103934665603|1099511628211|2166136261|16777619)"
HEXADECIMAL = r"(?i:cbf29ce484222325|811c9dc5|0x0*100000001b3(?![0-9a-f])|0x0*1000193(?![0-9a-f]))"
FNV_PATTERN = re.compile(f"{NAME}|{DECIMAL}|{HEXADECIMAL}")

# What the self-test plants. Each caught line is a use the scan must count; each passed line must not count.
PLANTED_CAUGHT = {
    "planted/constant_only.c": "hash = (hash ^ byte) * 1099511628211ull;",
    "planted/constant_only_32.js": "h = Math.imul(h ^ value, 16777619)",
    "planted/hexadecimal_only.cpp": "uint64_t hash = 0xCBF29CE484222325ull;",
    "planted/hexadecimal_prime.py": "h = (h * 0x00000100000001B3) & mask",
    "planted/name_only.cpp": "uint64_t fingerprint = fnv1a(words, count);",
    "planted/name_after_underscore.c": "uint64_t fingerprint = cube_fnv(words, count);",
    "planted/name_in_camel_case.cpp": "uint64_t fingerprint = hashFnv(words, count);",
    "planted/mistyped_basis.c": "uint64_t h = 1469598103934665603ull;",
    "planted/basis_32.ts": "let h = 0x811c9dc5;",
    "layers/vsekaiCommons/documentation/glossary/beside_the_cards.lua": "local digest = fnv1a(words)",
}
PLANTED_PASSED = {
    "planted/base64.nix": 'npmDepsHash = "sha256-4DMLFPhPg60904QdVtFNvKWh/3BBeHHEJ9G14HUrW7A=";',
    "planted/longer_number.c": "uint64_t count = 116777619000ull + 0x100000001b30;",
    "planted/other_hash.cpp": "uint64_t fingerprint = blake3::digest_u64(bytes, count);",
    "planted/names_the_gate.sh": "nix run .#gates -- no_fnv  # gates/no_fnv.sh",
    "contrib/fz/thirdparty/planted/hash.c": "uint64_t h = 14695981039346656037ull; /* FNV-1a */ h *= 1099511628211ull;",
    "planted/third_party/hash.h": "#define FNV_PRIME 16777619",
}


def git(root: Path, *arguments: str) -> str:
    return subprocess.run(
        ["git", "-C", str(root), *arguments], check=True, capture_output=True
    ).stdout.decode()


def scanned_files(root: Path) -> list[str]:
    excluded = [f":(exclude,glob){pattern}" for pattern in NOT_SCANNED]
    return [
        name
        for name in git(root, "ls-files", "-z", "--", ".", *excluded).split("\0")
        if name
    ]


def counted_lines(root: Path) -> dict[str, list[tuple[int, str]]]:
    """Each scanned file that has a counted line, with those lines."""
    found: dict[str, list[tuple[int, str]]] = {}
    for name in scanned_files(root):
        try:
            lines = (root / name).read_text(encoding="utf-8").splitlines()
        except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError):
            continue
        hits = [
            (number, line)
            for number, line in enumerate(lines, 1)
            if FNV_PATTERN.search(line)
        ]
        if hits:
            found[name] = hits
    return found


def read_allowlist(root: Path) -> dict[str, int]:
    allowed: dict[str, int] = {}
    path = root / ALLOWLIST
    if not path.exists():
        return allowed
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        count, name = line.split("\t")[:2]
        allowed[name] = int(count)
    return allowed


def check(root: Path, show_lines: bool) -> int:
    found = counted_lines(root)
    allowed = read_allowlist(root)
    failures = []
    for name, hits in sorted(found.items()):
        listed = allowed.get(name, 0)
        if show_lines or len(hits) > listed:
            for number, line in hits:
                print(f"{name}:{number}: {line.strip()[:150]}")
        if listed == 0:
            failures.append(
                f"{name}: {len(hits)} lines of FNV in a file the allowlist does not carry"
            )
        elif len(hits) > listed:
            failures.append(
                f"{name}: {len(hits)} lines of FNV, and the allowlist carries {listed}"
            )
    for name, listed in sorted(allowed.items()):
        have = len(found.get(name, []))
        if have < listed:
            failures.append(
                f"{name}: {have} lines of FNV, fewer than the {listed} listed: lower its line in {ALLOWLIST}"
            )
    for pattern, reason in NOT_SCANNED.items():
        print(f"not scanned: {pattern} ({reason})")
    for failure in failures:
        print(f"FAIL    {failure}")
    remaining = sum(len(hits) for hits in found.values())
    print(
        f"no_fnv: {remaining} lines of FNV remain in {len(found)} files; the allowlist carries {sum(allowed.values())}"
    )
    if failures:
        print(
            "Hash with BLAKE3 (contrib/blake3/blake3.h). The allowlist only shrinks: do not add to it."
        )
        return 1
    return 0


def self_test() -> int:
    """Plants uses in a scratch repository and runs the same check on it."""
    failures = []
    with tempfile.TemporaryDirectory() as scratch:
        root = Path(scratch)
        git(root, "init", "--quiet")
        for name, line in {**PLANTED_CAUGHT, **PLANTED_PASSED}.items():
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            (root / name).write_text(line + "\n", encoding="utf-8")
        git(root, "add", "--all")
        found = counted_lines(root)
        for name in PLANTED_CAUGHT:
            if name not in found:
                failures.append(f"a planted use was not caught: {name}")
        for name in PLANTED_PASSED:
            if name in found:
                failures.append(
                    f"a line that is not ours or not FNV was counted: {name}"
                )

        def result(allowlist: dict[str, int]) -> int:
            (root / ALLOWLIST).parent.mkdir(parents=True, exist_ok=True)
            (root / ALLOWLIST).write_text(
                "".join(f"{count}\t{name}\n" for name, count in allowlist.items())
            )
            with open(root / "check.log", "w") as log:
                saved = sys.stdout
                sys.stdout = log
                try:
                    return check(root, False)
                finally:
                    sys.stdout = saved

        exact = {name: 1 for name in PLANTED_CAUGHT}
        first = next(iter(PLANTED_CAUGHT))
        if result(exact) != 0:
            failures.append("the check fails when every counted line is listed")
        if result({}) == 0:
            failures.append("the check passes with planted uses and an empty allowlist")
        if result({name: count for name, count in exact.items() if name != first}) == 0:
            failures.append("the check passes with a file the allowlist does not carry")
        (root / first).write_text((PLANTED_CAUGHT[first] + "\n") * 2, encoding="utf-8")
        if result(exact) == 0:
            failures.append("the check passes when a listed file's count rises")
        (root / first).write_text("int nothing;\n", encoding="utf-8")
        if result(exact) == 0:
            failures.append(
                "the check passes when a site is gone and its line is still listed"
            )
    for failure in failures:
        print(f"self-test: {failure}")
    if failures:
        return 1
    print(
        f"self-test: {len(PLANTED_CAUGHT)} planted uses caught (constant only, name only, the mistyped basis), "
        f"{len(PLANTED_PASSED)} other lines passed (two of them FNV in third-party directories), "
        "and a new file, a risen count and a stale line each fail"
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--self-test", action="store_true", help="check the scan on planted uses"
    )
    parser.add_argument("--list", action="store_true", help="print every counted line")
    arguments = parser.parse_args()
    if arguments.self_test:
        return self_test()
    root = Path(git(Path.cwd(), "rev-parse", "--show-toplevel").strip())
    return check(root, arguments.list)


if __name__ == "__main__":
    sys.exit(main())
