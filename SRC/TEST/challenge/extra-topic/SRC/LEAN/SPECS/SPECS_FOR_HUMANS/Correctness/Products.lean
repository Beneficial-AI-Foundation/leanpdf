import LeanPdf.Sums

namespace LeanPdfSpec

/--PRIMARY SPEC
The sum is the total. -/
def product_total : Prop := ∀ xs, sum xs = total xs

end LeanPdfSpec
