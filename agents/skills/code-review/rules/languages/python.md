# Python

**PY-01: Reusing an iterable.** When code traverses a value twice, trace whether a caller can supply a one-shot iterator and which result then goes missing. A supported sequence-only contract or prior materialization rules this out.

**PY-02: Paths and links.** When traversal crosses a symlink or resolves user-selected paths, check that the actual operation stays in its intended root. Distinguish inspecting a link from following it; don't flag a boundary crossing that no supported call performs.
