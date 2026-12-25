#!/usr/bin/env python3
#
# sql_to_lean.py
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
"""Reads the stock MySQL routines and writes each as a value of the Lean syntax in StockSql.lean.

A construct this reader does not know stops it: nothing is skipped or approximated.
"""
import os
import re
import sys

# ---------------------------------------------------------------------------------------------------------------------
# Tokens

TOKEN = re.compile(
    r"""
    (?P<space>\s+)
  | (?P<line_comment>--[^\n]*)
  | (?P<block_comment>/\*.*?\*/)
  | (?P<hex>0x[0-9A-Fa-f]+)
  | (?P<number>\d+\.\d*(?:[eE][-+]?\d+)?|\.\d+(?:[eE][-+]?\d+)?|\d+(?:[eE][-+]?\d+)?)
  | (?P<string>'(?:[^'\\]|''|\\.)*')
  | (?P<quoted>`[^`]*`)
  | (?P<user>@[A-Za-z_][A-Za-z_0-9]*)
  | (?P<word>[A-Za-z_][A-Za-z_0-9]*)
  | (?P<op><=>|<>|!=|<=|>=|\|\||&&|<<|>>|[-+*/%=<>(),;.&|^~!])
    """,
    re.X | re.S,
)


class Token:
    def __init__(self, kind, text, place):
        self.kind = kind
        self.text = text
        self.place = place

    def __repr__(self):
        return f"{self.kind}:{self.text!r}"


def tokens_of(text, origin):
    out = []
    place = 0
    while place < len(text):
        match = TOKEN.match(text, place)
        if not match:
            raise SyntaxError(f"{origin}: cannot read at {text[place:place + 40]!r}")
        kind = match.lastgroup
        if kind not in ("space", "line_comment", "block_comment"):
            out.append(Token(kind, match.group(), place))
        place = match.end()
    return out


def string_value(literal):
    body = literal[1:-1]
    out = []
    index = 0
    while index < len(body):
        character = body[index]
        if character == "'" and body[index + 1 : index + 2] == "'":
            out.append("'")
            index += 2
        elif character == "\\":
            follower = body[index + 1]
            out.append(
                {
                    "n": "\n",
                    "t": "\t",
                    "r": "\r",
                    "0": "\0",
                    "b": "\b",
                    "Z": "\x1a",
                }.get(follower, follower)
            )
            if follower in "%_":
                out[-1] = "\\" + follower
            index += 2
        else:
            out.append(character)
            index += 1
    return "".join(out)


# ---------------------------------------------------------------------------------------------------------------------
# Lean terms, as nested tuples ("call", head, [arguments]) or plain strings, and their layout


def lean_string(value):
    out = ['"']
    for character in value:
        if character == '"':
            out.append('\\"')
        elif character == "\\":
            out.append("\\\\")
        elif character == "\n":
            out.append("\\n")
        elif character == "\t":
            out.append("\\t")
        elif character == "\r":
            out.append("\\r")
        elif ord(character) < 32:
            out.append("\\x%02x" % ord(character))
        else:
            out.append(character)
    out.append('"')
    return "".join(out)


def app(head, *arguments):
    return ("app", head, list(arguments))


def lst(items):
    return ("list", list(items))


def pair(left, right):
    return ("tuple", [left, right])


def named(name, value):
    return ("named", name, value)


def some(value):
    return app("some", value)


def flat(term):
    if isinstance(term, str):
        return term
    kind = term[0]
    if kind == "app":
        if not term[2]:
            return term[1]
        return term[1] + " " + " ".join(atom(argument) for argument in term[2])
    if kind == "list":
        return "[" + ", ".join(flat(item) for item in term[1]) + "]"
    if kind == "tuple":
        return "(" + ", ".join(flat(item) for item in term[1]) + ")"
    if kind == "named":
        return "(" + term[1] + " := " + flat(term[2]) + ")"
    raise ValueError(term)


def atom(term):
    if isinstance(term, str):
        return term
    if term[0] == "app" and term[2]:
        return "(" + flat(term) + ")"
    return flat(term)


WIDTH = 118


def layout(term, indent, room, parenthesised=False):
    """The term as lines. `room` is what is left on the first line."""
    text = atom(term) if parenthesised else flat(term)
    if len(text) <= room or isinstance(term, str):
        return [text]
    kind = term[0]
    pad = " " * (indent + 2)
    if kind == "app":
        lines = [("(" if parenthesised else "") + term[1]]
        for argument in term[2]:
            inner = layout(argument, indent + 2, WIDTH - indent - 2, True)
            lines.append(pad + inner[0])
            lines.extend(inner[1:])
        if parenthesised:
            lines[-1] += ")"
        return lines
    if kind == "named":
        inner = layout(term[2], indent + 4, WIDTH - indent - 4)
        lines = ["(" + term[1] + " :=", " " * (indent + 4) + inner[0]] + inner[1:]
        lines[-1] += ")"
        return lines
    if kind in ("list", "tuple"):
        opener, closer = ("[", "]") if kind == "list" else ("(", ")")
        lines = []
        for position, item in enumerate(term[1]):
            inner = layout(item, indent + 2, WIDTH - indent - 3)
            lead = opener + " " if position == 0 else ", "
            lines.append((" " * indent if lines else "") + lead + inner[0])
            lines.extend(inner[1:])
        lines[-1] += " " + closer if kind == "list" else closer
        return lines
    raise ValueError(term)


# ---------------------------------------------------------------------------------------------------------------------
# The parser

AGGREGATES = {"MAX", "MIN"}
KEYWORDS_ENDING_EXPRESSION = {
    "THEN",
    "ELSE",
    "END",
    "FROM",
    "WHERE",
    "ORDER",
    "LIMIT",
    "INTO",
    "AS",
    "AND",
    "OR",
    "ON",
    "JOIN",
    "DO",
    "ASC",
    "DESC",
    "UNION",
    "WHEN",
    "SET",
    "GROUP",
}


class Parser:
    def __init__(self, tokens, origin):
        self.tokens = tokens
        self.place = 0
        self.origin = origin
        self.called = set()

    # -- helpers
    def peek(self, ahead=0):
        index = self.place + ahead
        return self.tokens[index] if index < len(self.tokens) else Token("end", "", -1)

    def fail(self, message):
        near = " ".join(
            token.text for token in self.tokens[self.place : self.place + 12]
        )
        raise SyntaxError(f"{self.origin}: {message} near: {near}")

    def is_word(self, *words, ahead=0):
        token = self.peek(ahead)
        return token.kind == "word" and token.text.upper() in words

    def is_op(self, *ops, ahead=0):
        token = self.peek(ahead)
        return token.kind == "op" and token.text in ops

    def take(self):
        token = self.peek()
        self.place += 1
        return token

    def word(self, *words):
        if not self.is_word(*words):
            self.fail(f"expected {' or '.join(words)}")
        return self.take().text.upper()

    def op(self, *ops):
        if not self.is_op(*ops):
            self.fail(f"expected {' or '.join(ops)}")
        return self.take().text

    def accept_word(self, *words):
        if self.is_word(*words):
            self.take()
            return True
        return False

    def accept_op(self, *ops):
        if self.is_op(*ops):
            self.take()
            return True
        return False

    def identifier(self):
        token = self.take()
        if token.kind == "quoted":
            return token.text[1:-1]
        if token.kind != "word":
            self.place -= 1
            self.fail("expected a name")
        return token.text

    def natural(self):
        token = self.take()
        if token.kind != "number" or not token.text.isdigit():
            self.place -= 1
            self.fail("expected a whole number")
        return int(token.text)

    # -- types
    def sql_type(self):
        name = self.word(
            "BIGINT",
            "INT",
            "SMALLINT",
            "TINYINT",
            "DOUBLE",
            "FLOAT",
            "VARCHAR",
            "TEXT",
            "BINARY",
            "DECIMAL",
            "DATETIME",
        )
        if name == "TINYINT":
            self.word("UNSIGNED")
            return ".tinyint_unsigned"
        if name in ("VARCHAR", "BINARY"):
            self.op("(")
            size = self.natural()
            self.op(")")
            return app(".varchar" if name == "VARCHAR" else ".binary", str(size))
        if name == "DECIMAL":
            self.op("(")
            precision = self.natural()
            self.op(",")
            scale = self.natural()
            self.op(")")
            return app(".decimal", str(precision), str(scale))
        return "." + name.lower()

    # -- expressions, by MySQL's precedence
    def expression(self):
        return self.disjunction()

    def disjunction(self):
        left = self.conjunction()
        while self.is_word("OR") or self.is_op("||"):
            self.take()
            left = app("or_", left, self.conjunction())
        return left

    def conjunction(self):
        left = self.negation()
        while self.is_word("AND") or self.is_op("&&"):
            self.take()
            left = app("and_", left, self.negation())
        return left

    def negation(self):
        if self.is_word("NOT") and not self.is_word("EXISTS", ahead=1):
            self.take()
            return app("not_", self.negation())
        if self.is_word("NOT") and self.is_word("EXISTS", ahead=1):
            self.take()
            return app("not_", self.negation())
        return self.comparison()

    def comparison(self):
        left = self.bit_or()
        while True:
            if self.is_op("=", "<>", "!=", "<", "<=", ">", ">="):
                operator = self.take().text
                name = {
                    "=": "eq",
                    "<>": "ne",
                    "!=": "ne",
                    "<": "lt",
                    "<=": "le",
                    ">": "gt",
                    ">=": "ge",
                }[operator]
                left = app(name, left, self.bit_or())
            elif self.is_word("IS"):
                self.take()
                negated = self.accept_word("NOT")
                self.word("NULL")
                left = app("is_not_null" if negated else "is_null", left)
            elif self.is_word("NOT") and self.is_word("BETWEEN", "IN", "LIKE", ahead=1):
                self.take()
                left = app("not_", self.comparison_tail(left))
            elif self.is_word("BETWEEN", "IN", "LIKE"):
                left = self.comparison_tail(left)
            else:
                return left

    def comparison_tail(self, left):
        keyword = self.word("BETWEEN", "IN", "LIKE")
        if keyword == "BETWEEN":
            low = self.bit_or()
            self.word("AND")
            return app("between", left, low, self.bit_or())
        if keyword == "IN":
            self.op("(")
            if self.is_word("SELECT", "WITH"):
                self.fail("IN over a query")
            items = [self.expression()]
            while self.accept_op(","):
                items.append(self.expression())
            self.op(")")
            return app("in_list", left, lst(items))
        return app("like", left, self.bit_or())

    def bit_or(self):
        left = self.bit_and()
        while self.is_op("|"):
            self.take()
            left = app("bit_or", left, self.bit_and())
        return left

    def bit_and(self):
        left = self.sum()
        while self.is_op("&"):
            self.take()
            left = app("bit_and", left, self.sum())
        return left

    def sum(self):
        left = self.product()
        while self.is_op("+", "-"):
            operator = self.take().text
            left = app("add" if operator == "+" else "sub", left, self.product())
        return left

    def product(self):
        left = self.unary()
        while self.is_op("*", "/", "%") or self.is_word("DIV", "MOD"):
            operator = self.take().text.upper()
            name = {"*": "mul", "/": "div", "%": "mod", "MOD": "mod", "DIV": "int_div"}[
                operator
            ]
            left = app(name, left, self.unary())
        return left

    def unary(self):
        if self.is_op("-"):
            self.take()
            operand = self.unary()
            return app("neg", operand)
        if self.is_op("+"):
            self.take()
            return self.unary()
        if self.is_op("~", "!"):
            self.fail("an operator this reader does not know")
        return self.primary()

    def arguments(self):
        self.op("(")
        items = []
        if not self.is_op(")"):
            items.append(self.expression())
            while self.accept_op(","):
                items.append(self.expression())
        self.op(")")
        return items

    def primary(self):
        value = self.primary_inner()
        if self.accept_word("COLLATE"):
            return app("collate", value, lean_string(self.identifier()))
        return value

    def primary_inner(self):
        token = self.peek()
        if token.kind == "number":
            self.take()
            if token.text.isdigit():
                return app("int", token.text)
            if "e" in token.text.lower():
                return app("real", lean_string(token.text))
            return app("dec", lean_string(token.text))
        if token.kind == "hex":
            self.take()
            return app("int", str(int(token.text, 16)))
        if token.kind == "string":
            self.take()
            return app("text", lean_string(string_value(token.text)))
        if token.kind == "user":
            self.fail("a user variable")
        if token.kind == "op" and token.text == "(":
            self.take()
            if self.is_word("SELECT", "WITH"):
                query = self.query()
                self.op(")")
                return app("scalar", query)
            inner = self.expression()
            self.op(")")
            return inner
        if token.kind not in ("word", "quoted"):
            self.fail("expected an expression")
        upper = token.text.upper() if token.kind == "word" else None
        if upper == "NULL":
            self.take()
            return "null"
        if upper == "EXISTS":
            self.take()
            self.op("(")
            query = self.query()
            self.op(")")
            return app("exists_", query)
        if upper == "CASE":
            return self.case()
        if upper == "CAST":
            self.take()
            self.op("(")
            operand = self.expression()
            self.word("AS")
            if self.accept_word("SIGNED"):
                target = ".signed"
            elif self.accept_word("CHAR"):
                target = ".char"
            elif self.is_word("DECIMAL"):
                self.take()
                self.op("(")
                precision = self.natural()
                self.op(",")
                scale = self.natural()
                self.op(")")
                target = app(".decimal", str(precision), str(scale))
            else:
                self.fail("a cast this reader does not know")
            self.op(")")
            return app("cast_", operand, target)
        if upper == "TRIM" and self.is_op("(", ahead=1):
            self.take()
            self.op("(")
            if self.is_word("LEADING", "TRAILING", "BOTH"):
                side = self.take().text.lower()
                removed = self.expression()
                self.word("FROM")
                operand = self.expression()
                self.op(")")
                return app("trim", "." + side, some(removed), operand)
            operand = self.expression()
            self.op(")")
            return app("trim", ".both", "none", operand)
        if upper == "COUNT" and self.is_op("(", ahead=1):
            self.take()
            self.op("(")
            self.op("*")
            self.op(")")
            return "count_all"
        if upper in ("INTERVAL", "CONVERT", "SELECT"):
            self.fail("a construct this reader does not know")
        name = self.identifier()
        if self.is_op("("):
            arguments = self.arguments()
            if upper in AGGREGATES:
                if len(arguments) != 1:
                    self.fail("an aggregate of other than one argument")
                return app("aggregate", lean_string(upper), arguments[0])
            self.called.add(name)
            return app("fn", lean_string(name), lst(arguments))
        if self.is_op("."):
            self.take()
            return app("col", lean_string(name), lean_string(self.identifier()))
        return app("v", lean_string(name))

    def case(self):
        self.word("CASE")
        if not self.is_word("WHEN"):
            self.fail("CASE with an operand")
        branches = []
        while self.accept_word("WHEN"):
            condition = self.expression()
            self.word("THEN")
            branches.append(pair(condition, self.expression()))
        otherwise = "none"
        if self.accept_word("ELSE"):
            otherwise = some(self.expression())
        self.word("END")
        return app("case_", lst(branches), otherwise)

    # -- queries
    def source(self):
        table = self.identifier()
        alias = "none"
        if self.accept_word("AS"):
            alias = some(lean_string(self.identifier()))
        return app("table", lean_string(table), alias)

    def select(self, allow_into):
        """One SELECT. Returns (term, targets or None)."""
        self.word("SELECT")
        if self.is_word("DISTINCT"):
            self.fail("DISTINCT")
        items = []
        while True:
            value = self.expression()
            alias = "none"
            if self.accept_word("AS"):
                alias = some(lean_string(self.identifier()))
            items.append(pair(value, alias))
            if not self.accept_op(","):
                break
        targets = None
        if self.is_word("INTO"):
            if not allow_into:
                self.fail("INTO where none may stand")
            self.take()
            targets = [self.identifier()]
            while self.accept_op(","):
                targets.append(self.identifier())
        parts = [lst(items)]
        if self.accept_word("FROM"):
            parts.append(named("source", some(self.source())))
            joins = []
            while self.is_word("JOIN", "INNER", "LEFT", "RIGHT", "CROSS"):
                if not self.is_word("JOIN"):
                    self.fail("a join other than a plain one")
                self.take()
                joined = self.source()
                self.word("ON")
                joins.append(pair(joined, self.expression()))
            if joins:
                parts.append(named("joins", lst(joins)))
            if self.accept_word("WHERE"):
                parts.append(named("condition", some(self.expression())))
        if self.is_word("GROUP", "HAVING"):
            self.fail("GROUP BY")
        if self.accept_word("ORDER"):
            self.word("BY")
            keys = []
            while True:
                key = self.expression()
                descending = False
                if self.accept_word("DESC"):
                    descending = True
                else:
                    self.accept_word("ASC")
                keys.append(pair(key, "true" if descending else "false"))
                if not self.accept_op(","):
                    break
            parts.append(named("order", lst(keys)))
        if self.accept_word("LIMIT"):
            parts.append(named("limit", some(str(self.natural()))))
        return app("select", *parts), targets

    def query(self, allow_into=False):
        """A SELECT with or without WITH RECURSIVE in front. Returns the term, or (term, targets) with allow_into."""
        if self.accept_word("WITH"):
            self.word("RECURSIVE")
            name = self.identifier()
            self.word("AS")
            self.op("(")
            anchor, _ = self.select(False)
            self.word("UNION")
            self.word("ALL")
            step, _ = self.select(False)
            self.op(")")
            body, targets = self.select(allow_into)
            term = app("recursive", lean_string(name), anchor, step, body)
        else:
            body, targets = self.select(allow_into)
            term = app("plain", body)
        if self.is_word("UNION"):
            self.fail("UNION outside WITH RECURSIVE")
        return (term, targets) if allow_into else term

    # -- statements
    def column_definitions(self):
        self.op("(")
        columns = []
        while True:
            name = self.identifier()
            kind = self.sql_type()
            flags = []
            while not self.is_op(",", ")"):
                if self.accept_word("NOT"):
                    self.word("NULL")
                    flags.append(named("not_null", "true"))
                elif self.accept_word("AUTO_INCREMENT"):
                    flags.append(named("auto_increment", "true"))
                elif self.accept_word("PRIMARY"):
                    self.word("KEY")
                    flags.append(named("primary_key", "true"))
                else:
                    self.fail("a column attribute this reader does not know")
            columns.append(app("column", lean_string(name), kind, *flags))
            if not self.accept_op(","):
                break
        self.op(")")
        return columns

    def statements(self, *enders):
        out = []
        while not self.is_word(*enders):
            out.append(self.statement())
        return out

    def statement(self):
        if self.is_word("DECLARE"):
            self.take()
            names = [self.identifier()]
            while self.accept_op(","):
                names.append(self.identifier())
            kind = self.sql_type()
            default = "none"
            if self.accept_word("DEFAULT"):
                default = some(self.expression())
            self.op(";")
            return app(
                ".declare", lst(lean_string(name) for name in names), kind, default
            )
        if self.is_word("SET"):
            self.take()
            name = self.identifier()
            self.op("=")
            value = self.expression()
            self.op(";")
            return app(".set", lean_string(name), value)
        if self.is_word("IF"):
            self.take()
            branches = []
            condition = self.expression()
            self.word("THEN")
            branches.append(
                pair(condition, lst(self.statements("ELSEIF", "ELSE", "END")))
            )
            otherwise = []
            while True:
                if self.accept_word("ELSEIF"):
                    condition = self.expression()
                    self.word("THEN")
                    branches.append(
                        pair(condition, lst(self.statements("ELSEIF", "ELSE", "END")))
                    )
                elif self.accept_word("ELSE"):
                    otherwise = self.statements("END")
                else:
                    break
            self.word("END")
            self.word("IF")
            self.op(";")
            return app(".if_", lst(branches), lst(otherwise))
        if self.is_word("WHILE"):
            self.take()
            condition = self.expression()
            self.word("DO")
            body = self.statements("END")
            self.word("END")
            self.word("WHILE")
            self.op(";")
            return app(".while_", condition, lst(body))
        if self.is_word("CALL"):
            self.take()
            name = self.identifier()
            self.called.add(name)
            arguments = self.arguments()
            self.op(";")
            return app(".call", lean_string(name), lst(arguments))
        if self.is_word("SELECT", "WITH"):
            term, targets = self.query(allow_into=True)
            self.op(";")
            if targets is None:
                return app(".select", term)
            return app(
                ".select_into", term, lst(lean_string(target) for target in targets)
            )
        if self.is_word("INSERT"):
            self.take()
            self.accept_word("INTO")
            table = self.identifier()
            columns = []
            if self.is_op("("):
                self.take()
                columns.append(self.identifier())
                while self.accept_op(","):
                    columns.append(self.identifier())
                self.op(")")
            if self.accept_word("VALUES"):
                rows = [lst(self.arguments())]
                while self.accept_op(","):
                    rows.append(lst(self.arguments()))
                source = app(".rows", lst(rows))
            else:
                source = app(".query", self.query())
            self.op(";")
            return app(
                ".insert",
                lean_string(table),
                lst(lean_string(column) for column in columns),
                source,
            )
        if self.is_word("UPDATE"):
            self.take()
            table = self.identifier()
            alias = None
            if self.accept_word("AS"):
                alias = self.identifier()
            joins = []
            while self.accept_word("JOIN"):
                joined = self.source()
                self.word("ON")
                joins.append(pair(joined, self.expression()))
            self.word("SET")
            assignments = []
            while True:
                column = self.identifier()
                if self.accept_op("."):
                    if column != alias:
                        self.fail("an assignment to another table")
                    column = self.identifier()
                self.op("=")
                assignments.append(pair(lean_string(column), self.expression()))
                if not self.accept_op(","):
                    break
            condition = "none"
            if self.accept_word("WHERE"):
                condition = some(self.expression())
            self.op(";")
            return app(
                ".update",
                app(
                    "table",
                    lean_string(table),
                    some(lean_string(alias)) if alias else "none",
                ),
                lst(joins),
                lst(assignments),
                condition,
            )
        if self.is_word("DELETE"):
            self.take()
            target = None
            if not self.is_word("FROM"):
                target = self.identifier()
            self.word("FROM")
            first = self.source()
            joins = []
            while self.accept_word("JOIN"):
                joined = self.source()
                self.word("ON")
                joins.append(pair(joined, self.expression()))
            condition = "none"
            if self.accept_word("WHERE"):
                condition = some(self.expression())
            self.op(";")
            return app(
                ".delete",
                some(lean_string(target)) if target else "none",
                first,
                lst(joins),
                condition,
            )
        if self.is_word("CREATE"):
            self.take()
            self.word("TEMPORARY")
            self.word("TABLE")
            name = self.identifier()
            columns = self.column_definitions()
            self.op(";")
            return app(".create_temporary", lean_string(name), lst(columns))
        if self.is_word("DROP"):
            self.take()
            self.word("TEMPORARY")
            self.word("TABLE")
            names = [self.identifier()]
            while self.accept_op(","):
                names.append(self.identifier())
            self.op(";")
            if len(names) != 1:
                self.fail("DROP of several tables")
            return app(".drop_temporary", lean_string(names[0]))
        if self.is_word("START"):
            self.take()
            self.word("TRANSACTION")
            self.op(";")
            return ".start_transaction"
        if self.is_word("COMMIT"):
            self.take()
            self.op(";")
            return ".commit"
        if self.is_word("ROLLBACK"):
            self.take()
            self.op(";")
            return ".rollback"
        if self.is_word("RETURN"):
            self.take()
            value = self.expression()
            self.op(";")
            return app(".return_", value)
        self.fail("a statement this reader does not know")

    def routine(self):
        self.word("CREATE")
        kind = self.word("PROCEDURE", "FUNCTION")
        name = self.identifier()
        self.op("(")
        parameters = []
        while not self.is_op(")"):
            mode = "input"
            if kind == "PROCEDURE" and self.is_word("IN", "OUT", "INOUT"):
                mode = {"IN": "input", "OUT": "output", "INOUT": "both"}[
                    self.take().text.upper()
                ]
            parameter = self.identifier()
            parameters.append(app(mode, lean_string(parameter), self.sql_type()))
            if not self.accept_op(","):
                break
        self.op(")")
        returns = "none"
        if kind == "FUNCTION":
            self.word("RETURNS")
            returns = some(self.sql_type())
            while not self.is_word("BEGIN"):
                self.word(
                    "DETERMINISTIC",
                    "READS",
                    "SQL",
                    "DATA",
                    "NO",
                    "MODIFIES",
                    "CONTAINS",
                )
        self.word("BEGIN")
        body = self.statements("END")
        self.word("END")
        return name, kind, parameters, returns, body


def routines_of(path, text=None):
    """Every routine of one file: (name, kind, parameters, returns, body, called)."""
    if text is None:
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
    found = []
    for block in re.finditer(r"DELIMITER \$\$(.*?)END\s*\$\$", text, re.S):
        body = block.group(1) + "END"
        start = re.search(r"CREATE\s+(PROCEDURE|FUNCTION)", body)
        if not start:
            raise SyntaxError(f"{path}: a block with no routine")
        parser = Parser(tokens_of(body[start.start() :], path), path)
        name, kind, parameters, returns, statements = parser.routine()
        if parser.peek().kind != "end":
            parser.fail("text after END")
        found.append((name, kind, parameters, returns, statements, parser.called))
    return found


def render(name, kind, parameters, returns, statements):
    lines = [f"def {name} : Routine :="]
    head = "  { name := " + lean_string(name) + ", kind := ." + kind.lower() + ","
    lines.append(head)
    for label, term in (("parameters", lst(parameters)), ("returns", returns)):
        if len(flat(term)) <= WIDTH - 4 - len(label) - 5:
            lines.append("    " + label + " := " + flat(term) + ",")
        else:
            inner = layout(term, 6, WIDTH - 6)
            lines.append("    " + label + " :=")
            lines.append("      " + inner[0])
            lines.extend(inner[1:])
            lines[-1] += ","
    lines.append("    body :=")
    for position, statement in enumerate(statements):
        inner = layout(statement, 8, WIDTH - 8)
        lines.append("      " + ("[ " if position == 0 else ", ") + inner[0])
        lines.extend(inner[1:])
    if not statements:
        lines.append("      [")
    lines[-1] += " ] }"
    return "\n".join(lines)


if __name__ == "__main__":
    for path in sys.argv[1:]:
        for name, kind, parameters, returns, statements, called in routines_of(path):
            print(render(name, kind, parameters, returns, statements))
            print()
