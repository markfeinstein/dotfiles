# Working-tree snapshot

Git objects cannot change during a review; working files can (an editor, a formatter, another session). A fingerprint receipt shows that the bytes you reviewed are still the bytes on disk. Use it for every working-tree file you read, including context outside the diff.

1. Create one receipt directory with `mktemp -d /tmp/code-review.XXXXXX` and reuse its literal path; shell variables may not persist between commands.
2. Before reading working files, fingerprint exactly those files and append the line: `node <skill>/scripts/review.mjs fingerprint -- PATH ... >> DIR/receipt`. Repeat for files you read later. Do not hash the whole tree.
3. Before delivering findings, from the same checkout, run `node <skill>/scripts/review.mjs verify < DIR/receipt`. It checks every path and lists each one that changed, went missing, became a symlink or non-regular file, or exceeds 64 MiB.
4. For each listed path, re-read it, append a new fingerprint, and recheck the affected findings, or qualify them as unverified. The latest fingerprint for a path wins.
5. Rerun the plan summary as well. A matching `scopeId` means the inventory and index are unchanged; it says nothing about working bytes.
6. Remove the directory with `rm -r DIR`.
