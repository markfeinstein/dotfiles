# Tests

**T-01: Distinguish broken from fixed.** When a change relies on a test as evidence, trace setup, call, and assertion against the old and new behavior. Flag a material path the test claims to protect but cannot distinguish; not the mere absence of a new test file.

**T-02: Check the stub boundary.** When the dependency contract changes, compare what the stub returns or accepts with the real call site. Do not demand a live integration test if a contract fixture actually exercises that boundary.
