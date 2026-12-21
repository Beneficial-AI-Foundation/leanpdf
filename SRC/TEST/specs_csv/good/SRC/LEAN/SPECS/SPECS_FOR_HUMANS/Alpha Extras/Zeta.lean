namespace Outer
namespace Inner
/--PRIMARY SPEC
Qualified names are written in full.
-/
def deep_spec : Prop := True
end Inner
/--PRIMARY SPEC
One level up.
-/
def mid_spec : Prop := True
end Outer
