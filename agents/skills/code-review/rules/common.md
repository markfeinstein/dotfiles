# Common review rules

**C-01: Tie the failure to the scope.** For a changed boundary, trace a supported caller, input, or stored value through the relevant branch and identify what breaks. In a change review, compare before and after; a downstream failure may be new even if its line is unchanged. In a current-state review, require reachability, not proof that the bug is new.

**C-02: Review the missing case, not the missing pattern.** Before flagging absent validation, cleanup, or handling, check who owns that obligation. A verified caller invariant can discharge it; a nearby comment that merely assumes it cannot.
