import Lake
open Lake DSL

-- The spatial fabric map, written once: the logic language and its meaning, the map's rules in it, and
-- the stock procedures of the first slice. Printed to the rows the cluster holds and the C the guest and host build
-- from. Same Trust-Lean pin and Lean toolchain as guests/microcKernel and the morton layer
-- (V-Sekai-fire/trust-lean main at 39a6c26, Lean v4.34.1).
package «spatial-fabric» where

require TrustLean from git
  "https://github.com/V-Sekai-fire/trust-lean.git" @ "39a6c2672d2b32ad3acce34b3126ab6593d3cc93"

@[default_target]
lean_lib «LogicLanguage» where

lean_lib «MapRules» where

lean_lib «MapNumbers» where

lean_lib «MapTrigonometry» where

lean_lib «MapObjects» where

lean_lib «MapProcedures» where

lean_lib «MapLevels» where

lean_exe «spatial_fabric_emit» where
  root := `Emit

lean_exe «spatial_fabric_procedures» where
  root := `ProcedureEmit

-- The stock procedures transcribed from their SQL, the meaning of that SQL, and the comparison of the two models.
lean_lib «StockSql» where

lean_lib «StockTables» where

lean_lib «StockFunctions» where

lean_lib «StockRoot» where

lean_lib «StockCelestial» where

lean_lib «StockMatrix» where

lean_lib «StockTerrestrial» where

lean_lib «StockPhysical» where

lean_lib «StockRepairs» where

lean_lib «StockService» where

lean_lib «StockProofs» where

lean_exe «spatial_fabric_stock_compare» where
  root := `StockCompare
