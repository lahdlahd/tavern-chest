#!/bin/sh
# Builds tests/tavernchest_e2e.txtar from the current sources.
# Run it from the repo root: sh tests/make-e2e.sh
set -eu
out=tests/tavernchest_e2e.txtar
cat tests/e2e_head.txtar > "$out"
for f in p/chest/gnomod.toml p/chest/chest.gno; do
	printf -- '-- chest/%s --\n' "$(basename "$f")" >> "$out"; cat "$f" >> "$out"
done
for f in r/tavernchest/gnomod.toml r/tavernchest/tavernchest.gno r/tavernchest/render.gno; do
	printf -- '-- realm/%s --\n' "$(basename "$f")" >> "$out"; cat "$f" >> "$out"
done
echo "wrote $out"

# Second test: deploy the deploy.sh build output after genesis.
sh deploy.sh --build-only g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5 >/dev/null
out=tests/tavernchest_deploy.txtar
cat tests/deploy_head.txtar > "$out"
for d in chest tavernchest; do
	for f in build/$d/*; do
		printf -- '-- %s/%s --\n' "$d" "$(basename "$f")" >> "$out"; cat "$f" >> "$out"
	done
done
echo "wrote $out"
