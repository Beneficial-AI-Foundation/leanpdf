/-!
# Capscan fixture: a sound module of the stand-in for lean-gtk (task 30.8)

Pure, as lean-gtk's own `LeanGtk.Audio.Mix` is: only its name says that it is about sound (D30 (6)).
-/

namespace LeanGtk.Audio

/-- Adds two samples. -/
def mix (a b : Int) : Int := a + b

end LeanGtk.Audio
