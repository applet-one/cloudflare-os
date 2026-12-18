#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
if [[ $# != 1 ]]; then echo "Usage: bash examples/azure-container-apps/stage.sh NEW_BUILD_CONTEXT" >&2; exit 2; fi
mkdir -- "$1"
out=$(cd -- "$1" && pwd)
cd "$repo"
unset VITE_CF_ACCESS_MODE
pnpm exec vp run --cache '@gadgets/typed-storage#build'
pnpm exec vp run --cache '@gadgets/workshop-backend#build:bundled-blueprints'
pnpm exec vp run --cache '@gadgets/workshop-frontend#build:assets'
(cd packages/workshop-backend && pnpm exec wrangler deploy --dry-run --outdir "$out/backend")
(cd packages/router && pnpm exec wrangler deploy --dry-run --outdir "$out/router")
rm -f -- "$out"/{backend,router}/*.map "$out"/{backend,router}/README.md
cp -R packages/workshop-frontend/dist "$out/assets"
cp examples/azure-container-apps/Dockerfile "$out/"
mkdir -p "$out/data/do" "$out/data/kv-cache"
node --input-type=module - "$out" <<'JS'
import { readFileSync, readdirSync, writeFileSync } from 'node:fs';
const out = process.argv[2];
const modules = readdirSync(`${out}/backend`).sort().filter((name) => name !== 'server.js');
if (modules.some((name) => !/^[\w.-]+\.txt$/.test(name))) {
  throw new Error('Backend has an unexpected module; update the workerd module declarations.');
}
const text = readFileSync('examples/azure-container-apps/config.capnp', 'utf8');
writeFileSync(`${out}/config.capnp`, text.replace('# BACKEND_TEXT_MODULES', modules.map((name) =>
  `(name = "${name}", text = embed "backend/${name}"),`).join('\n        ')));
JS
