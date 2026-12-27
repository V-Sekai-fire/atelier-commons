// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// atelierd: the generic document and blob store behind the editor's
// node graph. It holds no editor rules; the client enforces them.
//   atelierd [--port 5868] [--cluster <cluster file>] [--seed <file>] [--memory]
#include "atelier_store.h"
#include "atelier_fdb.h"
#include "atelier_http.cpp"

#include <cstdio>
#include <fstream>
#include <memory>
#include <sstream>
#include <string>

int main(int argc, char** argv) {
  int port = 5868;
  const char* cluster = nullptr;
  const char* seed = nullptr;
  bool memory = false;
  for (int i = 1; i < argc; ++i) {
    std::string arg = argv[i];
    if (arg == "--port" && i + 1 < argc) port = std::atoi(argv[++i]);
    else if (arg == "--cluster" && i + 1 < argc) cluster = argv[++i];
    else if (arg == "--seed" && i + 1 < argc) seed = argv[++i];
    else if (arg == "--memory") memory = true;
  }
  std::unique_ptr<atelier::IAtelierStore> store;
  if (memory || !cluster) {
    store = std::make_unique<atelier::MemoryStore>();
  } else {
    store = std::make_unique<atelier::FdbStore>(cluster);
  }
  if (seed) {
    std::ifstream in(seed);
    std::stringstream buffer;
    buffer << in.rdbuf();
    std::string doc;
    if (!store->getDoc("intern:root", doc)) store->setDoc("intern:root", buffer.str());
  }
  atelier::AtelierHttp http(*store);
  http.serve(port);
  return 0;
}
