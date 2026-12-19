#!/usr/bin/env bash
# Verify the Homebrew Bundle MAS patch overrides the class method that Bundle
# calls when it discovers and installs Mac App Store apps.
set -euo pipefail

patch=$1

if ! grep -Fqx '+      def self.package_manager_executable' "$patch"; then
  printf 'FAIL MAS patch: package_manager_executable must be a class method\n' >&2
  exit 1
fi

if grep -Fqx '+      def package_manager_executable' "$patch"; then
  printf 'FAIL MAS patch: found an instance method instead of the class method\n' >&2
  exit 1
fi

if ! grep -Fqx '+        Pathname.new("@mas@")' "$patch"; then
  printf 'FAIL MAS patch: Nix mas executable substitution is missing\n' >&2
  exit 1
fi

printf 'ok Homebrew Bundle uses the injected mas executable class method\n'
