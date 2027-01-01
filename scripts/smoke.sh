#!/bin/sh
# Prueba rápida del protocolo MCP de skydive-mac (sin permisos del sistema).
set -e
cd "$(dirname "$0")/.."
NODE="${NODE:-$(command -v node 2>/dev/null || true)}"
[ -n "$NODE" ] && [ -x "$NODE" ] || NODE="/opt/homebrew/bin/node"

printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke","version":"0"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"permissions","arguments":{"op":"status"}}}' \
  '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"applescript","arguments":{"script":"return 1 + 1"}}}' \
| "$NODE" mcp/server.mjs 2>/dev/null | "$NODE" -e '
let buf=""; process.stdin.on("data",d=>buf+=d); process.stdin.on("end",()=>{
  const msgs = buf.trim().split("\n").map(l=>JSON.parse(l));
  const byId = Object.fromEntries(msgs.map(m=>[m.id,m]));
  const tools = (byId[2]?.result?.tools||[]).map(t=>t.name);
  const perms = byId[3]?.result?.content?.[0]?.text || "";
  const as = byId[4]?.result?.content?.[0]?.text || "";
  let ok = true;
  const check = (name, cond) => { console.log((cond?"ok  ":"FAIL")+"  "+name); if(!cond) ok=false; };
  check("initialize", byId[1]?.result?.serverInfo?.name === "skydive-mac");
  check("tools/list ("+tools.length+")", tools.includes("screenshot") && tools.includes("click") && tools.includes("applescript") && tools.includes("panel_say"));
  check("permissions", /Grabación de pantalla/.test(perms));
  check("applescript", /2/.test(as));
  process.exit(ok?0:1);
});'
