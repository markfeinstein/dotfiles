# Pi hash editing

The managed Pi configuration installs `hash-edit.ts` as two optional tools:

- `hash_read` returns numbered lines with version-bound 12-character hashes.
- `hash_edit` applies non-overlapping replacements only when every target-line
  hash still matches the file that was read.

The tools are an additional editing path; they do not replace Pi's built-in
`edit` tool. Use them for large or concurrent edits where rejecting stale
anchors is more valuable than the shorter input of a normal exact replacement.

## Workflow

1. Call `hash_read` for the relevant file and line range.
2. Copy the returned hashes in order into `hash_edit`.
3. Use 1-based inclusive `startLine` and `endLine` values.
4. Put the replacement in `newText`; an empty string deletes the target range.
5. If the tool reports a stale hash, call `hash_read` again and regenerate the
   complete edit. Do not retry the old hashes.

The extension validates all hunks against one file snapshot before writing. It
rejects stale, overlapping, incomplete, binary, symbolic-link, and mixed or
legacy-line-ending inputs. Writes use a temporary file and an atomic rename,
and the original file mode is preserved. A second read immediately before the
rename detects changes made after the initial snapshot.

`newText` may contain multiple lines. A single trailing newline is treated as
the replacement's line terminator, not as an extra blank line; use two trailing
newlines when the replacement should end with a blank line. The extension
preserves the target file's LF or CRLF convention and final-newline state.

This is a content-safety and stale-edit guard, not a complete replacement for
LSP-aware renames, AST codemods, formatters, or tests.
