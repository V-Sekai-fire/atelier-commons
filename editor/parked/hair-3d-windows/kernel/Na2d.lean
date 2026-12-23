import LeanSlang

/-!
# `Na2d` — two-dimensional neighbourhood attention, forward

The one operation the NAF upsampler takes from NATTEN (`na2d` on its `cutlass-fna` kernel), as a compute
kernel, for machines where NATTEN's compiled kernels do not exist.

Each query attends to a `kh × kw` window of keys taken every `dl` positions. Near an edge the window slides
inward instead of being padded (NATTEN's `get_window_start`). Values may be wider than queries and keys.

    logit(n) = scale · Σ_e q[e] · k_n[e]          for each neighbour n of the window
    w(n)     = exp(logit(n) − max logit)
    dst[e]   = Σ_n w(n) · v_n[e] / Σ_n w(n)

One thread per (batch, row, column, head). Layout of every tensor: `[B, H, W, heads, width]`, row-major.
A dispatch covers the threads from `first` on and writes them at the start of `dst`, so the caller can run a
large tensor in slabs: one long dispatch is reset by the Windows display driver, and `dst` stays small.

Bindings (set 0):

  0  ConstantBuffer<Na2dParams>
  1  StructuredBuffer<float>    q    [B, H, W, heads, d]
  2  StructuredBuffer<float>    k    [B, H, W, heads, d]
  3  StructuredBuffer<float>    val  [B, H, W, heads, dv]
  4  RWStructuredBuffer<float>  dst  [threads of this dispatch, dv]
-/

namespace Na2d

open LeanSlang

private def u (n : Nat) : SlangExpr := .litUint n
private def i32 (n : Int) : SlangExpr := .litInt n
private def x (s : String) : SlangExpr := .var s
private def p (f : String) : SlangExpr := .member (.var "params") f
private def bin (op : String) (a b : SlangExpr) : SlangExpr := .bin op a b
private def tU : SlangType := .scalar .uint
private def tI : SlangType := .scalar .int
private def tF : SlangType := .scalar .float
private def toI (e : SlangExpr) : SlangExpr := .cast tI e
private def toU (e : SlangExpr) : SlangExpr := .cast tU e
private def setU (n : String) (e : SlangExpr) : SlangStmt := .declare tU n (some e)
private def setI (n : String) (e : SlangExpr) : SlangStmt := .declare tI n (some e)
private def setF (n : String) (e : SlangExpr) : SlangStmt := .declare tF n (some e)

/-- NATTEN's window start along one axis, in signed arithmetic. -/
def windowStart : SlangFunctionDecl :=
  { retType := tI
    name := "window_start"
    params :=
      [ ⟨"i", tI, Semantic.none, none, none, .qIn⟩, ⟨"len", tI, Semantic.none, none, none, .qIn⟩
      , ⟨"ks", tI, Semantic.none, none, none, .qIn⟩, ⟨"dl", tI, Semantic.none, none, none, .qIn⟩ ]
    body :=
      [ setI "n" (bin "/" (x "ks") (i32 2))
      , .ifThen (bin "<=" (x "dl") (i32 1))
          [ setI "s" (.call "max" [bin "-" (x "i") (x "n"), i32 0])
          , .ifThen (bin ">=" (bin "+" (x "i") (x "n")) (x "len"))
              [ .assign (x "s") (bin "+" (x "s") (bin "-" (bin "-" (bin "-" (x "len") (x "i")) (x "n")) (i32 1))) ] []
          , .ret (some (x "s")) ] []
      , setI "reach" (bin "*" (x "n") (x "dl"))
      , setI "ni" (bin "-" (x "i") (x "reach"))
      , setI "m" (bin "%" (x "i") (x "dl"))
      , .ifThen (bin "<" (x "ni") (i32 0)) [ .ret (some (x "m")) ] []
      , .ifThen (bin ">=" (bin "+" (x "i") (x "reach")) (x "len"))
          [ setI "a" (bin "*" (bin "/" (x "len") (x "dl")) (x "dl"))
          , setI "b" (bin "-" (x "len") (x "a"))
          , .ifThen (bin "<" (x "m") (x "b"))
              [ .ret (some (bin "-" (bin "+" (bin "-" (x "len") (x "b")) (x "m")) (bin "*" (i32 2) (x "reach")))) ] []
          , .ret (some (bin "-" (bin "+" (x "a") (x "m")) (bin "*" (x "ks") (x "dl")))) ] []
      , .ret (some (x "ni")) ] }

/-- Offset of neighbour (a, c)'s first element in a tensor of the given width. -/
private def neighbour (width : String) : SlangExpr :=
  bin "*"
    (bin "+" (bin "*" (bin "+" (bin "*" (bin "+" (bin "*" (x "b") (p "H")) (x "ny")) (p "W")) (x "nx")) (p "heads")) (x "hd"))
    (p width)

/-- The neighbour's position and its scaled logit `l`. `rowShift` moves the key row (0 in the real kernel). -/
private def logit (rowShift : Nat) : List SlangStmt :=
  [ setU "ny" (bin "+" (toU (x "sy")) (bin "*" (x "a") (p "dlh")))
  , setU "nx" (bin "+" (toU (x "sx")) (bin "*" (x "c") (p "dlw")))
  , setU "ky" (if rowShift == 0 then x "ny" else bin "%" (bin "+" (x "ny") (u rowShift)) (p "H"))
  , setU "ko" (bin "*"
      (bin "+" (bin "*" (bin "+" (bin "*" (bin "+" (bin "*" (x "b") (p "H")) (x "ky")) (p "W")) (x "nx")) (p "heads")) (x "hd"))
      (p "d"))
  , setF "l" (.litFloatExact 0.0)
  , .forCount "e" (u 0) (p "d")
      [ .assign (x "l") (bin "+" (x "l") (bin "*" (.index (x "q") (bin "+" (x "qo") (x "e"))) (.index (x "k") (bin "+" (x "ko") (x "e"))))) ]
  , .assign (x "l") (bin "*" (x "l") (p "scale")) ]

private def overWindow (body : List SlangStmt) : SlangStmt :=
  .forCount "a" (u 0) (p "kh") [ .forCount "c" (u 0) (p "kw") body ]

def shader (rowShift : Nat := 0) : SlangShaderModule :=
  { structs :=
      [ { name := "Na2dParams"
        , fields := (["B", "H", "W", "heads", "d", "dv", "kh", "kw", "dlh", "dlw", "first"].map
              (fun n => (⟨n, tU, Semantic.none, none, none, .qIn⟩ : SlangBinding)))
            ++ [⟨"scale", tF, Semantic.none, none, none, .qIn⟩] } ]
  , globals :=
      [ ⟨"params", .const "Na2dParams", Semantic.none, some 0, some 0, .qIn⟩
      , ⟨"q",   .roBuf tF, Semantic.none, some 1, some 0, .qIn⟩
      , ⟨"k",   .roBuf tF, Semantic.none, some 2, some 0, .qIn⟩
      , ⟨"val", .roBuf tF, Semantic.none, some 3, some 0, .qIn⟩
      , ⟨"dst", .rwBuf tF, Semantic.none, some 4, some 0, .qIn⟩ ]
  , functions :=
      [ windowStart
      , { attrs := [.shaderCompute, .numthreads 64 1 1]
          name := "main"
          params := [⟨"tid", .vec .uint 3, .svDispatchThreadId, none, none, .qIn⟩]
          body :=
            [ setU "i" (bin "+" (.member (x "tid") "x") (p "first"))
            , .ifThen (bin ">=" (x "i") (bin "*" (bin "*" (bin "*" (p "B") (p "H")) (p "W")) (p "heads"))) [ .ret none ] []
            , setU "hd" (bin "%" (x "i") (p "heads"))
            , setU "px" (bin "%" (bin "/" (x "i") (p "heads")) (p "W"))
            , setU "py" (bin "%" (bin "/" (x "i") (bin "*" (p "heads") (p "W"))) (p "H"))
            , setU "b" (bin "/" (x "i") (bin "*" (bin "*" (p "heads") (p "W")) (p "H")))
            , setI "sy" (.call "window_start" [toI (x "py"), toI (p "H"), toI (p "kh"), toI (p "dlh")])
            , setI "sx" (.call "window_start" [toI (x "px"), toI (p "W"), toI (p "kw"), toI (p "dlw")])
            , setU "qo" (bin "*" (x "i") (p "d"))
            , setU "oo" (bin "*" (.member (x "tid") "x") (p "dv"))
            -- pass 1: the largest logit of the window
            , setF "mx" (.litFloatExact (-3.0e38))
            , overWindow (logit rowShift ++ [ .assign (x "mx") (.call "max" [x "mx", x "l"]) ])
            -- pass 2: weights, their sum, and the weighted values
            , .forCount "z" (u 0) (p "dv") [ .assign (.index (x "dst") (bin "+" (x "oo") (x "z"))) (.litFloatExact 0.0) ]
            , setF "total" (.litFloatExact 0.0)
            , overWindow (logit rowShift ++
                [ setF "w" (.call "exp" [bin "-" (x "l") (x "mx")])
                , .assign (x "total") (bin "+" (x "total") (x "w"))
                , setU "vo" (neighbour "dv")
                , .forCount "z" (u 0) (p "dv")
                    [ .assign (.index (x "dst") (bin "+" (x "oo") (x "z")))
                        (bin "+" (.index (x "dst") (bin "+" (x "oo") (x "z")))
                                 (bin "*" (x "w") (.index (x "val") (bin "+" (x "vo") (x "z"))))) ] ])
            , setF "inv" (bin "/" (.litFloatExact 1.0) (x "total"))
            , .forCount "z" (u 0) (p "dv")
                [ .assign (.index (x "dst") (bin "+" (x "oo") (x "z")))
                    (bin "*" (.index (x "dst") (bin "+" (x "oo") (x "z"))) (x "inv")) ] ] } ] }

/-- The kernel, and a planted control that reads its keys one row off: a check that cannot tell the two apart is
    not checking the window. -/
def kernels : List (String × SlangShaderModule) :=
  [ ("na2d", shader 0), ("na2d_control", shader 1) ]

end Na2d
