#!/usr/bin/env python3
"""Validate a glTF file's KHR_interactivity graph against the Khronos schemas.

<schemas> is KhronosGroup/glTF at a pinned commit (the flake's khronos_interactivity_schema): the extension's
schemas under extensions/2.0/Khronos/KHR_interactivity/schema, and the glTF 2.0 schemas they refer to under
specification/2.0/schema. The file as a whole is validated against glTF.schema.json, and its
extensions.KHR_interactivity object against glTF.KHR_interactivity.schema.json.

Planted controls, in the same run, each of which must be refused: the graph with one node's declaration
removed, with the default graph's index made a string, and with the graphs emptied.

Usage: check_interactivity_schema.py <schemas> <file.gltf>
"""

import copy
import json
import sys
from pathlib import Path

from jsonschema import Draft202012Validator
from referencing import Registry, Resource
from referencing.jsonschema import DRAFT202012

SCHEMA_DIRECTORIES = ["specification/2.0/schema", "extensions/2.0/Khronos/KHR_interactivity/schema"]
# The glTF 2.0 schemas name themselves under this address, and the extension's by file name alone; each refers
# to the others by file name. So every schema is registered under both.
KHRONOS_BASE = "https://schema.khronos.org/gltf/2.0/specification/"


def load_schemas(root: Path) -> tuple[Registry, dict[str, dict]]:
    schemas: dict[str, dict] = {}
    for directory in SCHEMA_DIRECTORIES:
        for path in sorted((root / directory).glob("*.schema.json")):
            schemas[path.name] = json.loads(path.read_text(encoding="utf-8"))
    resources = []
    for name, schema in schemas.items():
        resource = Resource.from_contents(schema, default_specification=DRAFT202012)
        resources.append((name, resource))
        resources.append((KHRONOS_BASE + name, resource))
    return Registry().with_resources(resources), schemas


def errors(registry: Registry, schema: dict, instance: object) -> list[str]:
    validator = Draft202012Validator(schema, registry=registry)
    return [
        f"{'/'.join(str(part) for part in error.absolute_path) or '(the object)'}: {error.message[:160]}"
        for error in sorted(validator.iter_errors(instance), key=lambda error: list(map(str, error.absolute_path)))
    ]


def main() -> int:
    if len(sys.argv) != 3:
        sys.exit(__doc__.strip().splitlines()[-1])
    registry, schemas = load_schemas(Path(sys.argv[1]))
    document = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
    extension = document.get("extensions", {}).get("KHR_interactivity")
    if extension is None:
        print(f"{sys.argv[2]} has no extensions.KHR_interactivity")
        return 1
    extension_schema = schemas["glTF.KHR_interactivity.schema.json"]

    found = [f"glTF: {error}" for error in errors(registry, schemas["glTF.schema.json"], document)]
    found += [f"KHR_interactivity: {error}" for error in errors(registry, extension_schema, extension)]
    for error in found:
        print(f"FAIL    {error}")

    no_declaration = copy.deepcopy(extension)
    del no_declaration["graphs"][0]["nodes"][0]["declaration"]
    text_index = copy.deepcopy(extension)
    text_index["graph"] = "0"
    no_graphs = copy.deepcopy(extension)
    no_graphs["graphs"] = []
    planted = {
        "a node without its declaration": no_declaration,
        "the default graph's index as a string": text_index,
        "no graphs": no_graphs,
    }
    caught = 0
    for name, changed in planted.items():
        if errors(registry, extension_schema, changed):
            caught += 1
        else:
            print(f"CONTROL PASSED (it must not): the schemas accept {name}")

    nodes = len(extension["graphs"][0].get("nodes", []))
    print(
        f"interactivity_schema: {len(schemas)} schemas, a graph of {nodes} nodes, {len(found)} errors; "
        f"{len(planted)} planted graphs, {caught} refused"
    )
    return 0 if not found and caught == len(planted) else 1


if __name__ == "__main__":
    sys.exit(main())
