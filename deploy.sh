#!/bin/sh
# Deploys Tavern Chest under your own address namespace, to Onyx (onyx-1) by
# default or to gno.land mainnet (gnoland-1) with NETWORK=mainnet:
#
#   NETWORK=mainnet sh deploy.sh <gnokey key name> <your g1 address> [version]
#
#   sh deploy.sh <gnokey key name> <your g1 address> [version]
#   sh deploy.sh --build-only <your g1 address> [version]  # only write build/, no transactions
#
# A version deploys to new paths when the plain ones are taken, e.g. "v1" gives
# gno.land/p/<address>/chest/v1 and gno.land/r/<address>/tavernchest/v1.
#
# What it does:
#   1. Copies p/chest and r/tavernchest into build/, replacing the placeholder
#      namespace "joel" with your address (test files are left out).
#   2. Deploys gno.land/p/<address>/chest/v0, waits until Onyx has enabled it,
#      then deploys gno.land/r/<address>/tavernchest and waits again.
# Onyx parks each new package until its approval service has type-checked it,
# so the waits are expected. Each deploy costs a gas fee from your key.
#
# Override with env vars: NETWORK, REMOTE, CHAINID, WEB, GAS_FEE, GAS_WANTED,
# MAX_DEPOSIT.
set -eu

NETWORK=${NETWORK:-onyx}
case "$NETWORK" in
mainnet)
	REMOTE=${REMOTE:-https://rpc.gno.land:443}
	CHAINID=${CHAINID:-gnoland-1}
	WEB=${WEB:-https://gno.land}
	GAS_FEE=${GAS_FEE:-1000000ugnot}
	;;
onyx)
	REMOTE=${REMOTE:-https://rpc.onyx.testnets.gno.land:443}
	CHAINID=${CHAINID:-onyx-1}
	WEB=${WEB:-https://onyx.testnets.gno.land}
	GAS_FEE=${GAS_FEE:-10000000ugnot}
	;;
*)
	echo "NETWORK must be onyx or mainnet" >&2
	exit 1
	;;
esac
GAS_WANTED=${GAS_WANTED:-80000000}
MAX_DEPOSIT=${MAX_DEPOSIT:-}

build_only=0
if [ "${1:-}" = "--build-only" ]; then
	build_only=1
	shift
	KEY=""
	ADDR=${1:-}
	VERSION=${2:-}
else
	KEY=${1:-}
	ADDR=${2:-}
	VERSION=${3:-}
	if [ -z "$KEY" ]; then
		echo "usage: sh deploy.sh <key name> <g1 address>" >&2
		exit 1
	fi
fi
case "$ADDR" in
g1*) ;;
*) ADDR="" ;;
esac
PKG="gno.land/p/$ADDR/chest/v0"
REALM="gno.land/r/$ADDR/tavernchest"
if [ -n "$VERSION" ]; then
	case "$VERSION" in
	v*[!0-9]* | v | [!v]*)
		echo "the version must look like v1, v2, ..." >&2
		exit 1
		;;
	esac
	PKG="gno.land/p/$ADDR/chest/$VERSION"
	REALM="gno.land/r/$ADDR/tavernchest/$VERSION"
fi
if [ "${#ADDR}" -ne 40 ]; then
	echo "give your full g1 address (40 characters), e.g. from: gnokey list" >&2
	exit 1
fi

here=$(cd "$(dirname "$0")" && pwd)
out="$here/build"
rm -rf "$out/chest" "$out/tavernchest"
mkdir -p "$out/chest" "$out/tavernchest"
for f in "$here"/p/chest/*.gno "$here"/p/chest/gnomod.toml; do
	case "$f" in *_test.gno) continue ;; esac
	sed -e "s#gno.land/p/joel/chest/v0#$PKG#g" -e "s#gno.land/r/joel/tavernchest#$REALM#g" "$f" > "$out/chest/$(basename "$f")"
done
for f in "$here"/r/tavernchest/*.gno "$here"/r/tavernchest/gnomod.toml; do
	case "$f" in *_test.gno) continue ;; esac
	sed -e "s#gno.land/p/joel/chest/v0#$PKG#g" -e "s#gno.land/r/joel/tavernchest#$REALM#g" "$f" > "$out/tavernchest/$(basename "$f")"
done
if grep -rq "gno.land/[pr]/joel/" "$out"; then
	echo "namespace rewrite missed a path" >&2
	exit 1
fi
echo "build ready in $out"
[ "$build_only" = 1 ] && exit 0

deposit=""
[ -n "$MAX_DEPOSIT" ] && deposit="-max-deposit $MAX_DEPOSIT"

wait_enabled() {
	echo "waiting for Onyx to enable $1 ..."
	i=0
	until gnokey query vm/qfile --data "$1" -remote "$REMOTE" >/dev/null 2>&1; do
		i=$((i + 1))
		if [ "$i" -gt 60 ]; then
			echo "still not enabled after 10 minutes; check the package on gnoweb and rerun later" >&2
			exit 1
		fi
		sleep 10
	done
	echo "enabled: $1"
}

deploy() {
	# $1 dir, $2 pkgpath
	# shellcheck disable=SC2086
	gnokey maketx addpkg -pkgdir "$1" -pkgpath "$2" \
		-gas-fee "$GAS_FEE" -gas-wanted "$GAS_WANTED" $deposit \
		-broadcast -chainid "$CHAINID" -remote "$REMOTE" "$KEY"
	wait_enabled "$2"
}

deploy "$out/chest" "$PKG"
deploy "$out/tavernchest" "$REALM"

echo
echo "Live at ${WEB}${REALM#gno.land}"
