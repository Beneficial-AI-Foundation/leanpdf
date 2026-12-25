import LeanPdf.Api
/-! Planted violation of the reach scan's self-test (`SRC/TOOLS/test-hygiene.sh`, task 29.13): a value computed at start parses
bytes that C code supplies. -/

/-- Bytes from C. -/
@[extern "planted_bytes"] opaque bytes : Nat → ByteArray

/-- Unused, and computed all the same. -/
def value : Bool := (LeanPdf.Api.openBytes (bytes 0) {}).toBool

def main : IO UInt32 := return 0
