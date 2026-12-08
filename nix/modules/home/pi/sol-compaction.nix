{
  pkgs,
  profile,
}:
pkgs.runCommand "pi-sol-compaction-${profile}" { } ''
  mkdir -p "$out"
  cp ${../../../../agents/extensions/sol-compaction + "/${profile}.ts"} "$out/index.ts"
  cp ${../../../../agents/extensions/sol-compaction/compaction.ts} "$out/compaction.ts"
''
