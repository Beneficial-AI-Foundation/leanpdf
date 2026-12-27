import GTK_SPECS_FOR_HUMANS.«Privacy & Security».Systems
import GTK_SPECS_FOR_HUMANS.«Privacy & Security».ViewerEffects
import GTK_SPECS_FOR_HUMANS.«Privacy & Security».PrivilegedActions
import GTK_SPECS_FOR_HUMANS.«Privacy & Security».ChooserGrants
import GTK_SPECS_FOR_HUMANS.«Privacy & Security».FilesPanel
import GTK_SPECS_FOR_HUMANS.«Privacy & Security».FileRequests

/-!
# The specs about the lean-gtk viewer (task 30.19)

Phase 30, Decision D30 (4). Root of the library `LeanPdfGtkSpec`, which exists only with the build option `gtk`. The
default build has no part of it, so that it does not need lean-gtk; `LeanPdfSpec` has the specs of everything else,
among them `display_ops_local`, which holds for every program that uses lean-gtk.
-/
