import Cube.Engine

@[extern "netphys_tick"] opaque netphysTick (out : @& ByteArray) (cap : USize) : IO ByteArray

def INPUT_HEADER : Nat := 8
/-- An input holds this many ops. A tick with more comes in parts. -/
def INPUT_OPS : Nat := 256
/-- Set in the count of ops of a part that another one follows. -/
def MORE_PARTS : Nat := 0x80000000

/-- The input of a tick. While there is a part to come the world isn't stepped, and what it answers is empty. The first
    part's count is then above what the ops are, and who reads them goes by their length. -/
partial def readInput (out before : ByteArray) : IO ByteArray := do
  let part ← netphysTick out (INPUT_HEADER + INPUT_OPS * 64).toUSize
  let input := if before.isEmpty then part else before ++ part.extract INPUT_HEADER part.size
  if part.size >= INPUT_HEADER && Cube.readU32 part 4 >= MORE_PARTS then readInput ByteArray.empty input else return input

partial def loop (w : Cube.World) (t : Nat) : IO Unit := do
  let input ← readInput (Cube.emit w t) ByteArray.empty
  loop (Cube.tick w input) (t + 1)

-- Island sleep on: a resting island costs nothing, so a space of many islands keeps its tick.
@[export cube_guest_run] def run (_u : Unit) : IO Unit := loop { Cube.reset 16 0 with sleep := true } 0
