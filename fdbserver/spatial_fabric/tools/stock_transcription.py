#!/usr/bin/env python3
#
# stock_transcription.py
#
# This source file is part of the V-Sekai fork of FoundationDB.
#
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Writes the transcription: one Lean file for each group of stock SQL files. Arguments: the stock MySQL directory,
the Lean directory to write into."""
import glob
import os
import re
import sys
import textwrap

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sql_to_lean
from sql_to_lean import app, lst, named, lean_string, layout, WIDTH

COMMIT = "8fd13614cf66a068da11f2593d7a855050b74df7"

SERVICE = """get_RMRoot_Update set_RMRoot_Name set_RMRoot_Owner set_RMRoot_RMCObject_Close set_RMRoot_RMCObject_Open
set_RMRoot_RMPObject_Close set_RMRoot_RMPObject_Open set_RMRoot_RMTObject_Close set_RMRoot_RMTObject_Open
get_RMCObject_Update search_RMCObject set_RMCObject_Bound set_RMCObject_Name set_RMCObject_Orbit set_RMCObject_Owner
set_RMCObject_Properties set_RMCObject_Resource set_RMCObject_RMCObject_Close set_RMCObject_RMCObject_Open
set_RMCObject_RMTObject_Close set_RMCObject_RMTObject_Open set_RMCObject_Position set_RMCObject_Precession
set_RMCObject_Ring set_RMCObject_Rotation set_RMCObject_Scale set_RMCObject_Spin set_RMCObject_Type
get_RMTObject_Update search_RMTObject set_RMTObject_Bound set_RMTObject_Name set_RMTObject_Owner
set_RMTObject_Properties set_RMTObject_Resource set_RMTObject_RMPObject_Close set_RMTObject_RMPObject_Open
set_RMTObject_RMTObject_Close set_RMTObject_RMTObject_Open set_RMTObject_Transform set_RMTObject_Type
get_RMPObject_Update set_RMPObject_Bound set_RMPObject_Name set_RMPObject_Owner set_RMPObject_Resource
set_RMPObject_RMPObject_Close set_RMPObject_RMPObject_Open set_RMPObject_Parent set_RMPObject_Transform
set_RMPObject_Type etl_Events""".split()

GROUPS = [
    (
        "StockFunctions",
        "functions",
        ["Functions/", "Procedures/call_Error.sql", "Procedures/ETL/"],
        "The stock functions, `call_Error` and the two procedures of the event queue.",
    ),
    ("StockRoot", "root", ["Procedures/RMRoot/"], "The stock procedures of `RMRoot`."),
    (
        "StockCelestial",
        "celestial",
        ["Procedures/RMCObject/"],
        "The stock procedures of `RMCObject`.",
    ),
    (
        "StockMatrix",
        "matrix",
        ["Procedures/RMTMatrix/"],
        "The stock procedures of `RMTMatrix`.",
    ),
    (
        "StockTerrestrial",
        "terrestrial",
        ["Procedures/RMTObject/"],
        "The stock procedures of `RMTObject`.",
    ),
    (
        "StockPhysical",
        "physical",
        ["Procedures/RMPObject/"],
        "The stock procedures of `RMPObject`.",
    ),
]

LICENSE = """ * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License."""


def header(module, files):
    listed = textwrap.wrap(", ".join("MySQL/" + name for name in files) + ".", 112)
    return "\n".join(
        [
            "/-",
            f" * {module}.lean",
            " *",
            " * This source file is part of the V-Sekai fork of FoundationDB.",
            " *",
            " * Copyright (c) 2026 K. S. Ernest (iFire) Lee",
            " *",
            f" * Transcribed from MetaversalCorp/MSF_Map_Db at commit {COMMIT},",
            " * Copyright 2025 Metaversal Corporation, licensed under the Apache License, Version 2.0. The SQL files",
            " * transcribed:",
        ]
        + [" * " + line for line in listed]
        + [" *", LICENSE, "-/"]
    )


def read_all(root):
    routines = {}
    order = []
    unread = {}
    paths = sorted(
        glob.glob(root + "/Functions/*.sql")
        + glob.glob(root + "/Procedures/**/*.sql", recursive=True)
    )
    for path in paths:
        relative = os.path.relpath(path, root).replace("\\", "/")
        try:
            for entry in sql_to_lean.routines_of(path):
                routines[entry[0]] = (entry, relative)
                order.append(entry[0])
        except SyntaxError as error:
            unread[relative] = str(error)
    return routines, order, unread


def reached_from(routines, also=()):
    seen = []
    builtin = set()

    def walk(name):
        if name in seen:
            return
        if name not in routines:
            builtin.add(name)
            return
        seen.append(name)
        for callee in sorted(routines[name][0][5]):
            walk(callee)

    for name in SERVICE:
        if name not in routines:
            raise SystemExit(f"the service calls {name}, which was not read")
        walk(name)
    for name in also:
        walk(name)
    return seen, builtin


# -- the repairs: the text changes of stock_repairs.py, by the groups the comparison leaves out in turn

REPAIR_GROUPS = [
    ("owner", ["root_owner_test", "push_nothing"]),
    ("close_event_type", ["close_event_type"]),
    ("relative_cells", ["relative_cells"]),
    ("physical_close", ["physical_close_count", "physical_close_message"]),
    (
        "search",
        [
            "search_c_out",
            "search_c_start",
            "search_c_exponent",
            "search_c_subtree",
            "search_c_result",
            "search_t_out",
            "search_t_start",
            "search_t_exponent",
            "search_t_distance",
            "search_t_order",
            "search_t_filter",
            "search_t_result",
            "search_c_collation",
            "search_t_collation",
            "search_t_order_base",
            "search_t_ancestor_base",
            "search_t_not_itself",
        ],
    ),
    ("search_collation", ["search_c_collation", "search_t_collation"]),
    ("search_order_base", ["search_t_order_base", "search_t_ancestor_base"]),
    ("search_not_itself", ["search_t_not_itself"]),
    ("format_double_largest", ["format_double_largest"]),
]


def repair_list():
    """(name, relative path, old, new, count) for each repair, read from stock_repairs.py."""
    source = open(
        os.path.join(os.path.dirname(os.path.abspath(__file__)), "stock_repairs.py"),
        encoding="utf-8",
    ).read()
    start = source.index("# root.md 9 B1")
    end = source.index('print("repairs applied:"')
    found = []

    def repair(name, relative, old, new, count=1):
        found.append((name, relative, old, new, count))

    exec(source[start:end], {"repair": repair})
    return found


def repaired_texts(root, skip):
    """The text of each file the repairs change, with every repair but the skipped ones applied."""
    texts = {}
    for name, relative, old, new, count in repair_list():
        if relative.startswith("Version/"):
            continue
        if relative not in texts:
            texts[relative] = (
                open(os.path.join(root, relative), encoding="utf-8")
                .read()
                .replace("\r\n", "\n")
            )
        if name in skip:
            continue
        if texts[relative].count(old) != count:
            raise SystemExit(
                f"{name}: expected {count} of the old text in {relative}, found {texts[relative].count(old)}"
            )
        texts[relative] = texts[relative].replace(old, new)
    return texts


# -- the tables

RENAMED = {
    ("RMCObject", "Orbit_Spin_tmPeriod"): "Orbit_Spin_dttxPeriod",
    ("RMCObject", "Orbit_Spin_tmStart"): "Orbit_Spin_dttxOrigin",
}


def tables_of(path):
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    found = []
    for block in re.finditer(
        r"CREATE TABLE IF NOT EXISTS (\w+)\s*\((.*?)\)\s*ENGINE", text, re.S
    ):
        name = block.group(1)
        parser = sql_to_lean.Parser(sql_to_lean.tokens_of(block.group(2), path), path)
        columns = []
        keys = []
        while parser.peek().kind != "end":
            if parser.accept_word("CONSTRAINT"):
                parser.identifier()
            if parser.accept_word("PRIMARY"):
                parser.word("KEY")
                parser.op("(")
                while not parser.accept_op(")"):
                    keys.append(parser.identifier())
                    parser.accept_word("ASC")
                    parser.accept_op(",")
            elif parser.accept_word("INDEX"):
                parser.identifier()
                parser.op("(")
                while not parser.accept_op(")"):
                    parser.take()
            else:
                column = parser.identifier()
                kind = parser.sql_type()
                flags = {}
                while not parser.is_op(",") and parser.peek().kind != "end":
                    if parser.accept_word("NOT"):
                        parser.word("NULL")
                        flags["not_null"] = "true"
                    elif parser.accept_word("AUTO_INCREMENT"):
                        flags["auto_increment"] = "true"
                    elif parser.accept_word("DEFAULT"):
                        token = parser.take()
                        if token.kind == "string":
                            flags["default"] = sql_to_lean.some(
                                lean_string(sql_to_lean.string_value(token.text))
                            )
                        elif token.kind in ("number", "word"):
                            flags["default"] = sql_to_lean.some(lean_string(token.text))
                        else:
                            parser.fail("a default this reader does not know")
                    else:
                        parser.fail("a column attribute this reader does not know")
                columns.append([RENAMED.get((name, column), column), kind, flags])
            parser.accept_op(",")
        for column in columns:
            if column[0] in keys:
                column[2]["primary_key"] = "true"
        found.append((name, columns))
    return found


def render_table(name, columns):
    lines = [
        f"def {name}_table : String × Table :=",
        f"  ( {lean_string(name)}",
        "  , { columns :=",
    ]
    for position, (column, kind, flags) in enumerate(columns):
        order = ["not_null", "auto_increment", "primary_key", "default"]
        term = app(
            "column",
            lean_string(column),
            kind,
            *[named(key, flags[key]) for key in order if key in flags],
        )
        lines.append(
            "        " + ("[ " if position == 0 else ", ") + sql_to_lean.flat(term)
        )
    lines[-1] += " ] } )"
    return "\n".join(lines)


def statements_in(term, out):
    """Every statement term within a routine body, each with the one before it in its list."""
    if isinstance(term, tuple) and term[0] == "list":
        previous = None
        for item in term[1]:
            if isinstance(item, tuple) and item[0] == "app" and item[1].startswith("."):
                out.append((item, previous))
                previous = item
            statements_in(item, out)
    elif isinstance(term, tuple):
        for item in (
            term[2]
            if term[0] in ("app",)
            else term[1]
            if term[0] == "tuple"
            else [term[2]]
        ):
            statements_in(item, out)


def lint(name, body, notes):
    found = []
    statements_in(lst(body), found)
    top = [
        (statement, previous) for statement, previous in zip(body, [None] + body[:-1])
    ]
    for statement, previous in found + top:
        text = sql_to_lean.flat(statement)
        head = statement[1] if isinstance(statement, tuple) else statement
        if head in (".set", ".declare") and 'fn "ROW_COUNT"' in text:
            before = previous[1] if isinstance(previous, tuple) else previous
            if before not in (".insert", ".update", ".delete", ".select_into"):
                notes.add(f"{name}: ROW_COUNT is read after {before}")
        if head == ".if_" and 'fn "ROW_COUNT"' in sql_to_lean.flat(
            statement[2][0][1][0][1][0]
        ):
            notes.add(f"{name}: ROW_COUNT is read in the condition of an IF")


def main():
    root, target = sys.argv[1], sys.argv[2]
    routines, order, unread = read_all(root)
    shipped, _ = reached_from(routines)
    # The repaired searches call two stock functions that nothing else reaches.
    full = {}
    for relative, text in repaired_texts(root, set()).items():
        for entry in sql_to_lean.routines_of(relative, text):
            full[entry[0]] = entry
    extra = sorted(
        {callee for entry in full.values() for callee in entry[5] if callee in routines}
    )
    reached, builtin = reached_from(routines, extra)
    print(
        "reached by the actions as shipped:",
        len(shipped),
        "and by the repaired searches besides:",
        sorted(set(reached) - set(shipped)),
    )
    notes = set()
    summary = []
    for module, short, prefixes, purpose in GROUPS:
        names = [
            name
            for name in order
            if name in reached and routines[name][1].startswith(tuple(prefixes))
        ]
        files = sorted({routines[name][1] for name in names})
        parts = [
            header(module, files),
            "import StockSql",
            "",
            "/-!\n# " + purpose + "\n\n"
            "Each stock routine the service's actions reach, as a value of the syntax of `StockSql`: the same name,\n"
            "the same parameters, and the same statements in the same order. Nothing is repaired: a call with too few\n"
            "arguments, two cells read in exchanged order, a variable left NULL and then tested, are all here as the\n"
            "stock text has them. Comments and layout are not carried over.\n\n"
            "The text below was written by a reader of the SQL, kept outside this tree, that stops at any construct it\n"
            "does not know. It is not to be edited by hand: a change here is a change to what stock is said to do.\n-/",
            "namespace SpatialFabric.Stock",
            "",
            "set_option maxRecDepth 4096",
            "",
        ]
        for name in names:
            entry = routines[name][0]
            lint(name, entry[4], notes)
            parts.append(sql_to_lean.render(*entry[:5]))
            parts.append("")
        parts.append(f"def {short}_routines : List Routine :=")
        listed = layout(lst(names), 2, WIDTH - 2)
        parts.append("  " + listed[0])
        parts.extend(listed[1:])
        parts.append("")
        parts.append("end SpatialFabric.Stock")
        with open(
            os.path.join(target, module + ".lean"), "w", encoding="utf-8", newline="\n"
        ) as handle:
            handle.write("\n".join(parts) + "\n")
        summary.append((module, len(names), len(files)))
    # the repairs
    parts = [
        header(
            "StockRepairs",
            sorted(
                {
                    relative
                    for _, relative, _, _, _ in repair_list()
                    if not relative.startswith("Version/")
                }
            ),
        ),
        "import StockSql",
        "import StockFunctions",
        "import StockRoot",
        "import StockCelestial",
        "import StockMatrix",
        "import StockTerrestrial",
        "import StockPhysical",
        "",
        "/-!\n# The stock routines, repaired\n\n"
        "Where the stock text plainly cannot do what it means to, `design/stock/README.md` has the model do what was\n"
        "meant. Each such decision is a small change to the stock SQL, and `design/stock/measured.md` lists them. This\n"
        "file holds the routines those changes touch, read from the changed SQL by the same reader as the rest:\n"
        "`repaired_routines` has every change made, and `without` gives, for each group of changes, the routines as\n"
        "they are with that one group left out. A routine a group returns to the stock text is the stock value itself.\n\n"
        "The changes are the fork's own. They are not part of what stock is said to do; they are what the comparison\n"
        "uses to lay each difference between stock and the model to the decision that made it.\n-/",
        "namespace SpatialFabric.Stock",
        "",
        "set_option maxRecDepth 4096",
        "",
    ]
    stock_flat = {name: sql_to_lean.render(*routines[name][0][:5]) for name in routines}
    full_flat = {name: sql_to_lean.render(*entry[:5]) for name, entry in full.items()}
    full_names = []
    for name, entry in full.items():
        if full_flat[name] != stock_flat.get(name):
            parts.append(
                sql_to_lean.render(name + "_repaired", *entry[1:5]).replace(
                    'name := "' + name + '_repaired"', 'name := "' + name + '"', 1
                )
            )
            parts.append("")
            full_names.append(name + "_repaired")
    parts.append(
        "/-- The routines that differ from stock with every decided change made. -/"
    )
    parts.append("def repaired_routines : List Routine :=")
    listed = layout(lst(full_names), 2, WIDTH - 2)
    parts.append("  " + listed[0])
    parts.extend(listed[1:])
    parts.append("")
    without = []
    for group, names in REPAIR_GROUPS:
        listed = []
        for relative, text in repaired_texts(root, set(names)).items():
            for entry in sql_to_lean.routines_of(relative, text):
                name = entry[0]
                flat = sql_to_lean.render(*entry[:5])
                if flat == full_flat.get(name):
                    continue
                if flat == stock_flat.get(name):
                    listed.append(name)
                else:
                    label = name + "_without_" + group
                    parts.append(
                        sql_to_lean.render(label, *entry[1:5]).replace(
                            'name := "' + label + '"', 'name := "' + name + '"', 1
                        )
                    )
                    parts.append("")
                    listed.append(label)
        without.append(sql_to_lean.pair(lean_string(group), lst(listed)))
    parts.append(
        "/-- For each group of changes, the routines that differ from `repaired_routines` when it is left out. -/"
    )
    parts.append("def without : List (String × List Routine) :=")
    listed = layout(lst(without), 2, WIDTH - 2)
    parts.append("  " + listed[0])
    parts.extend(listed[1:])
    parts.append("")
    parts.append("end SpatialFabric.Stock")
    with open(
        os.path.join(target, "StockRepairs.lean"), "w", encoding="utf-8", newline="\n"
    ) as handle:
        handle.write("\n".join(parts) + "\n")
    # the tables
    table_files = sorted(glob.glob(root + "/Tables/*.sql"))
    tables = []
    for path in table_files:
        tables.extend(tables_of(path))
    used = set()
    for name in reached:
        text = sql_to_lean.flat(lst(routines[name][0][4]))
        used.update(re.findall(r'table "(\w+)"', text))
        used.update(re.findall(r'\.insert "(\w+)"', text))
    temporary = set()
    for name in reached:
        temporary.update(
            re.findall(
                r'\.create_temporary "(\w+)"',
                sql_to_lean.flat(lst(routines[name][0][4])),
            )
        )
    kept = [(name, columns) for name, columns in tables if name in used]
    files = ["Tables/" + os.path.basename(path) for path in table_files] + [
        "Version/000-Initialize_database.sql",
        "Version/002-Rename_tmStart_to_tmOrigin.sql",
        "Version/003-Convert_to_Z_up.sql",
    ]
    parts = [
        header("StockTables", files),
        "import StockSql",
        "",
        "/-!\n# The stock tables\n\n"
        "The tables the reached routines read and write, as `Tables/` declares them and the three version scripts\n"
        "leave them: `RMCObject`'s `Orbit_Spin_tmPeriod` and `Orbit_Spin_tmStart` are `Orbit_Spin_dttxPeriod` and\n"
        "`Orbit_Spin_dttxOrigin` after versions 2 and 3. Secondary indexes are left out: nothing here reads through\n"
        "one. A `DATETIME` column that defaults to the time of the insert holds the text of its default instead.\n\n"
        "`seed` is what the version scripts put in an empty database, as far as these tables go: persona 1 in\n"
        "`Admin`, and root 1.\n-/",
        "namespace SpatialFabric.Stock",
        "",
    ]
    for name, columns in kept:
        parts.append(render_table(name, columns))
        parts.append("")
    parts.append("def stock_tables : List (String × Table) :=")
    parts.append("  [" + ", ".join(name + "_table" for name, _ in kept) + "]")
    parts.append("")
    parts.append(
        """/-- What `Version/000-Initialize_database.sql` puts in these tables: persona 1 is an administrator, and root 1 is
named `Root`, owned by persona 1, under parent class 52, index 1, with its counter at 0 and its flags 32. -/
def seed : Database :=
  { tables := stock_tables.map fun (name, held) =>
      if name == "Admin" then (name, { held with rows := [[.int 1]] })
      else if name == "RMRoot" then
        (name, { held with
          rows := [[.int 52, .int 1, .int 70, .int 1, .int 0, .int 32, .str "Root", .int 1]], next := 2 })
      else (name, held) }"""
    )
    parts.append("")
    parts.append("end SpatialFabric.Stock")
    with open(
        os.path.join(target, "StockTables.lean"), "w", encoding="utf-8", newline="\n"
    ) as handle:
        handle.write("\n".join(parts) + "\n")
    print("routines read:", len(routines), "reached:", len(reached))
    for module, count, files in summary:
        print(f"  {module}: {count} routines from {files} files")
    print("tables kept:", [name for name, _ in kept])
    print(
        "tables named and not declared:",
        sorted(used - {name for name, _ in tables} - temporary),
    )
    print("temporary tables:", sorted(temporary))
    print("MySQL's own functions used:", sorted(builtin))
    print("files not read (none is reached):", sorted(unread))
    for note in sorted(notes):
        print("note:", note)


if __name__ == "__main__":
    main()
