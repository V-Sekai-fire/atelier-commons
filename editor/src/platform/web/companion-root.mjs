// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
//
// Single source of truth for *where* the Companion keeps its installed release
// and its cached private Node runtime. This module is browser-safe on purpose:
// it imports nothing, so the web editor's command generator
// (src/platform/web/install-command.js) can share it. It emits the shell and
// PowerShell expression that resolves the base directory at run time on the
// user's machine.
//
// The node side resolves the same base with services/paths.mjs `dataHome`, and
// companion/install.mjs carries an inline copy of the identical rule (it runs
// from two different layouts and must not import release code before verifying
// it, so it cannot share this file). tests/companion/install-flow.test.mjs is
// the regression lock: it runs the expression below under a real shell and under
// PowerShell and asserts the resolved path equals `dataHome(env,platform)`, and
// the end-to-end tests assert the release lands at `dataHome()/Companion/<ver>`,
// which ties install.mjs to the same rule. Change the rule in all three places
// together, or the test fails.
//
// The rule: ATELIER_HOME overrides everything. Otherwise Windows keeps the
// application's files with the application under %LOCALAPPDATA%\Anime Atelier
// (where the API keys and the solver already live), falling back to the old
// %USERPROFILE%\Anime Atelier when a previous build installed there and the
// LOCALAPPDATA copy does not exist yet. macOS and Linux use $HOME/Anime Atelier,
// as the Companion always has.

export const productName='Anime Atelier'

// A single statement that assigns the base directory to `base` (POSIX) or
// `$base` (PowerShell). Everything else in the command is derived from it, so
// the installer and this command can never disagree about the location again.
export function companionBaseStatement(platform){
  if(platform==='windows'){
    const name="'"+productName+"'"
    // Windows PowerShell 5.1 and pwsh both reject `if` used as a bare argument
    // (Join-Path (if ...)), so the LOCALAPPDATA root goes through a variable.
    return "$base = if ($env:ATELIER_HOME) { $env:ATELIER_HOME } else { "+
      "$laRoot = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $HOME 'AppData/Local' }; "+
      "$local = Join-Path $laRoot "+name+"; "+
      "$prior = Join-Path $HOME "+name+"; "+
      "if (-not (Test-Path -LiteralPath $local) -and (Test-Path -LiteralPath $prior)) { $prior } else { $local } }"
  }
  // zsh and dash both honour ${VAR:-default} and ${VAR:?message}.
  return 'base="${ATELIER_HOME:-${HOME:?}/'+productName+'}"'
}
