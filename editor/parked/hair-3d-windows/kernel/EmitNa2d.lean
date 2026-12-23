import LeanSlang
import Na2d

/-- `lake exe emit_na2d <outDir>` writes `na2d.slang` and its planted control `na2d_control.slang`. -/
def main (args : List String) : IO UInt32 := do
  let outDir := args.headD "."
  IO.FS.createDirAll outDir
  for (name, m) in Na2d.kernels do
    IO.FS.writeFile (outDir ++ "/" ++ name ++ ".slang") (LeanSlang.emit m ++ "\n")
    IO.println s!"wrote {outDir}/{name}.slang"
  return 0
