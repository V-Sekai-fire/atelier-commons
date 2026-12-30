import Lake
open Lake DSL

package Na2d where

-- The same pin as contract-ggml-rd.
require LeanSlang from git
  "https://github.com/V-Sekai-fire/contract-lean-slang.git" @ "60532aef8ed70cc669ecab481182d0636c9e1ac3"

lean_lib Na2d

lean_exe emit_na2d where
  root := `EmitNa2d
