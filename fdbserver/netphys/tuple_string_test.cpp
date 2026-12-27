// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Tests that releng::encodeTuple emits the string tuple (0x02), never
// the bytes tuple (0x01), and that a string round-trips through it.
#include "fdbserver/netphys/RelEngine.h"

#include <cstdio>
#include <string>

namespace {

int failures = 0;
void expect(bool condition, const char* name) {
  if (!condition) {
    ++failures;
    std::fprintf(stderr, "FAIL: %s\n", name);
  }
}

}  // namespace

int main() {
  using netphys::releng::encodeTuple;
  using netphys::releng::decodeTrailingElement;
  using netphys::ByteView;

  std::string key = encodeTuple({ByteView("doc"), ByteView("space-1"), ByteView("body:icp")});
  expect(static_cast<unsigned char>(key[0]) == 0x02, "string tuple uses STRING_CODE 0x02");
  expect(static_cast<unsigned char>(key[0]) != 0x01, "string tuple is not the bytes tuple 0x01");

  std::string prefix = encodeTuple({ByteView("doc"), ByteView("space-1")});
  expect(decodeTrailingElement(key, prefix) == "body:icp", "trailing string element decodes");

  // A NUL inside a string is escaped as 0x00 0xff and decodes back.
  std::string withNul = encodeTuple({ByteView("doc"), ByteView("a\x00b")});
  expect(decodeTrailingElement(withNul, encodeTuple({ByteView("doc")})) == "a\x00b", "embedded NUL round-trips");

  // UTF-8 text round-trips byte for byte.
  std::string utf8Key = encodeTuple({ByteView("doc"), ByteView("café")});
  expect(decodeTrailingElement(utf8Key, encodeTuple({ByteView("doc")})) == "café", "UTF-8 string round-trips");

  if (failures) {
    std::fprintf(stderr, "%d failures\n", failures);
    return 1;
  }
  std::fprintf(stderr, "tuple_string_test: all checks passed\n");
  return 0;
}
