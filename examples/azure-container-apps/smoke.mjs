import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { passwordHash } from '../../packages/api-cli/src/session.ts';
import { table } from '../../packages/api-cli/generated/commands.ts';

const require = createRequire(new URL('../../packages/api-cli/package.json', import.meta.url));
const { newWebSocketRpcSession, RpcTarget } = require('capnweb');
const [origin, mode, oldWorkspaceId, gadgetArgument] = process.argv.slice(2);
const { POC_USERNAME: username, POC_PASSWORD: password } = process.env;
assert(username && password, 'Set POC_USERNAME and POC_PASSWORD');
assert(mode === 'write' || (mode === 'read' && oldWorkspaceId && /^\d+$/.test(gadgetArgument ?? '')),
  'Usage: node examples/azure-container-apps/smoke.mjs ORIGIN write | ORIGIN read WORKSPACE_ID GADGET_ID');
const marker = `Azure POC smoke test: ${username}`;
const url = new URL('/api', origin);
url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:';
const root = newWebSocketRpcSession(url.href);
const timer = setTimeout(() => { throw new Error('Smoke test timed out'); }, 60_000);

try {
  const hash = await passwordHash(username, password, table.constants.SERVICE_SALT);
  if (mode === 'write') assert(await root.createAccount(username, 'Azure POC', hash));
  const token = await root.login(username, hash);
  assert(token, 'Password login failed');
  using api = await root.authenticate(token);
  using workspace = mode === 'write'
    ? await api.newWorkspaceFromBlueprint('format.document', {})
    : await api.openWorkspace(oldWorkspaceId);
  const workspaceId = (await workspace.getMetadata()).id;
  let gadgetId;
  if (mode === 'write') {
    const found = Promise.withResolvers();
    class Collector extends RpcTarget {
      entry(summary) { if (summary.type === 'gadget') gadgetId ??= summary.id; }
      ready() { found.resolve(); }
      removed() {}
    }
    using _subscription = await workspace.subscribeToWorkpieces(new Collector());
    await found.promise;
    assert(gadgetId !== undefined, 'Bundled document gadget not found');
  } else {
    gadgetId = Number(gadgetArgument);
  }
  using gadget = await workspace.getGadget(gadgetId);
  assert(await gadget.getUiBundle(), 'Gadget has no UI bundle');
  using doc = await gadget.connectToGadget();
  if (mode === 'write') await doc.setMarkdown({ markdown: marker });
  assert((await doc.getMarkdown()).includes(marker), 'Document marker not found');
  console.log(JSON.stringify({ mode, workspaceId, gadgetId, documentVerified: true }));
} finally {
  clearTimeout(timer);
  root[Symbol.dispose]();
}
