import LeanPdf.Core.Doc

/-!
# The decoded-bytes budget at the scope that is proved (task 19.5)

Plan.md §4 S3 (bounded memory and time), §6 Phase 19 (STORE-4); rule D3 of
`LeanPdf.Core.Doc`.

The decoded-bytes budget (`Filter.Budget`, starting at `limits.maxDecodedTotalBytes`, 1 GiB at
the default limits) is charged **per budgeted operation**: each operation that decodes streams
(opening a page's contents, extracting text, reading attachments, …) starts from its own
`Filter.Budget.init limits`. It is not a cap on everything decoded from one document over a
session. This file states the bound for the operation that matters most for a page: decoding
its content streams.

* `page_contents_within_budget`: when one page's content streams decode successfully from a
  fresh budget, their sizes add up to at most `limits.maxDecodedTotalBytes`. It instantiates
  `Core.Doc.Doc.decodeContentsB_total` at `Filter.Budget.init limits`.

The per-stream cap (`maxDecodedStreamBytes`, 256 MiB by default) is `decodeStream_size_le`.
-/

namespace LeanPdf.Spec.Budget

open LeanPdf LeanPdf.Core.Doc

/-- **One page's content streams fit in one operation's budget** (S3, task 19.5). If the
content streams of `page` decode successfully from a fresh budget (`Budget.init limits`), the
decoded streams together are at most `limits.maxDecodedTotalBytes` bytes (1 GiB at the
default limits). -/
theorem page_contents_within_budget {doc : Doc} {limits : Limits} {page : Page}
    {parts : List ByteArray}
    (h : (doc.decodeContentsB limits (Core.Filter.Budget.init limits) page).1 = .ok parts) :
    (parts.map ByteArray.size).sum ≤ limits.maxDecodedTotalBytes :=
  Nat.le_trans (Nat.le_add_right _ _) (Doc.decodeContentsB_total h)

end LeanPdf.Spec.Budget
