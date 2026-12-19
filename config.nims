# Pragmas come from the shared Rune-Pragmas repo (sibling clone first,
# submodule second). Nothing is copied into this repository.
if dirExists(thisDir() & "/../Rune-Pragmas/meta"):
  switch("path", thisDir() & "/../Rune-Pragmas/meta")
elif dirExists(thisDir() & "/submodules/Rune-Pragmas/meta"):
  switch("path", thisDir() & "/submodules/Rune-Pragmas/meta")

# Var-Invariants: needs, gives, keeps (sibling clone first, submodule second).
if dirExists(thisDir() & "/../Var-Invariants/src"):
  switch("path", thisDir() & "/../Var-Invariants/src")
elif dirExists(thisDir() & "/submodules/Var-Invariants/src"):
  switch("path", thisDir() & "/submodules/Var-Invariants/src")

## Build presets: configs/default.toml, plus configs/<name>.toml with -d:preset=<name>.
when fileExists(thisDir() & "/../Nimble-Tasks/src/preset.nims"):
  include "../Nimble-Tasks/src/preset.nims"
elif fileExists(thisDir() & "/submodules/Nimble-Tasks/src/preset.nims"):
  include "submodules/Nimble-Tasks/src/preset.nims"
else:
  proc applyPreset() = echo "config.nims: Nimble-Tasks/src/preset.nims not found; configs/*.toml ignored."
applyPreset()
