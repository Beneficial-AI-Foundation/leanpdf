import LeanGtk.View

/-!
# Capscan fixture: the umbrella of a stand-in for lean-gtk (task 30.8)

The modules `LeanGtk*` of this folder stand for the real package, which the ordinary build does not
have. `SRC/TOOLS/capscan-fixtures/run.sh` compiles them into a temporary directory that comes first in
the search path. The lean-gtk viewer may not import this module (D30 (5)).
-/
