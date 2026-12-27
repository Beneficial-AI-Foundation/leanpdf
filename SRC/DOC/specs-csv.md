# specs.csv is generated

`specs.csv` at the repository root is never edited by hand (VeriApps Guide, Appendix C.1 and
C.3.1). `SRC/TOOLS/specs_csv.py` (Python 3, standard library only) builds it from the Lean files
in `SRC/LEAN/SPECS/SPECS_FOR_HUMANS/<Category>/<Topic>.lean`; nothing else is read.

```
python3 -I SRC/TOOLS/specs_csv.py                      # print the CSV
python3 -I SRC/TOOLS/specs_csv.py --output specs.csv   # regenerate
python3 -I SRC/TOOLS/specs_csv.py --check              # exit 1 + unified diff if specs.csv is stale
python3 -I SRC/TOOLS/specs_csv.py --selftest           # run the fixtures in SRC/TEST/specs_csv/
```

`--gtk` prints (or writes with `--output`) the same table for the specs about the lean-gtk viewer, in
`SRC/LEAN/SPECS/GTK_SPECS_FOR_HUMANS/`. Only a build with `-Kgtk=true` has them, so they are not in `specs.csv`
(task 30.19). A name may not be in both trees.

Options for fixtures: `--root DIR` (a `SRC`-like directory), `--require A,B` (required
categories), `--against FILE` (what `--check` compares with).

## Rules

* A primary spec is a docstring whose first line is exactly `/--PRIMARY SPEC` (trailing spaces
  allowed), ending at `-/`, followed by `def <name> ... : Prop`. Blank lines and `@[...]`
  attribute lines may sit between. Anything else after it is an error.
* Description: the docstring text, newlines and runs of spaces collapsed to single spaces, ends
  trimmed.
* Name: fully qualified, i.e. prefixed by every enclosing `namespace` of the file (`section`s
  add nothing), so a reader can find the definition. `private`/`protected`/`noncomputable`
  modifiers before `def` are accepted.
* `/--SECONDARY SPEC` and plain `/--` docstrings are ignored.
* Columns (header kept as in the store's reader): `"Folder","Topic","Spec description","Lean spec name"`.
  A category row fills column 1, a topic row column 2 (file name without `.lean`), a spec row
  columns 3-4. All fields quoted, `\n` line ends.
* Order: Privacy & Security, Stability, Correctness, then other categories alphabetically.
  Topics alphabetically by file name (no order file). Specs in source order. A topic with no
  primary specs gets no row.

## Refusals (exit 1, `file:line: message` on stderr)

A missing required category folder; a category with no primary specs; `/--PRIMARY SPEC` not
followed by a `def`; a `def` that is not `: Prop`; an unterminated primary docstring; two specs
with the same qualified name.

Fixtures live in `SRC/TEST/specs_csv/<case>/` (`SRC/` tree, `required.txt`, and
`expected.csv` or `expected-error.txt`).
