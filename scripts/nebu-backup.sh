#!/bin/sh
# Copias de seguridad cifradas de los datos de Nebu (skill seguridad-apps-webs, falla #19).
#   ./scripts/nebu-backup.sh backup            → crea backups/nebu-AAAAMMDD-HHMMSS.tar.gz.enc (AES-256-CBC + PBKDF2)
#   ./scripts/nebu-backup.sh list              → lista copias y tamaños
#   ./scripts/nebu-backup.sh status            → última copia (JSON)
#   ./scripts/nebu-backup.sh restore <archivo> <carpeta_destino>   → restaura ahí (no pisa los datos vivos)
#   ./scripts/nebu-backup.sh verify <archivo>  → descifra en temporal y comprueba el manifiesto/JSON
# La clave se guarda en ~/.nebu-backup.key (permisos 600) o en $SKYDIVE_BACKUP_KEY. Nunca se imprime.
set -eu
umask 077

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STATE_DIR="${SKYDIVE_STATE_DIR:-$ROOT/state}"
JOURNAL_DIR="${SKYDIVE_JOURNAL_DIR:-$ROOT/journal}"
CONFIG_FILE="${SKYDIVE_CONFIG:-$ROOT/config.json}"
BACKUP_DIR="${SKYDIVE_BACKUP_DIR:-$ROOT/backups}"
KEY_FILE="${SKYDIVE_BACKUP_KEY:-$HOME/.nebu-backup.key}"
KEEP=7

ensure_key() {
  if [ ! -s "$KEY_FILE" ]; then
    mkdir -p "$(dirname "$KEY_FILE")"
    openssl rand -hex 32 > "$KEY_FILE"
    chmod 600 "$KEY_FILE"
  fi
  chmod 600 "$KEY_FILE" 2>/dev/null || true
}

do_backup() {
  ensure_key
  mkdir -p "$BACKUP_DIR"
  chmod 700 "$BACKUP_DIR"
  local ts out stage tmp_tar work
  ts="$(date '+%Y%m%d-%H%M%S')"
  out="$BACKUP_DIR/nebu-$ts.tar.gz.enc"
  work="$(mktemp -d "${TMPDIR:-/tmp}/nebu-backup.XXXXXX")"
  stage="$work/stage"
  tmp_tar="$work/nebu.tar.gz"
  mkdir -p "$stage"
  trap 'rm -rf "$work" 2>/dev/null || true' EXIT INT TERM
  mkdir -p "$stage/data"
  [ -d "$STATE_DIR" ] && cp -R "$STATE_DIR" "$stage/data/state"
  [ -d "$JOURNAL_DIR" ] && cp -R "$JOURNAL_DIR" "$stage/data/journal"
  [ -f "$CONFIG_FILE" ] && cp "$CONFIG_FILE" "$stage/data/config.json"
  mkdir -p "$stage/data/agent"
  for f in system.md chileno.md nebu-identity.md; do
    [ -f "$ROOT/agent/$f" ] && cp "$ROOT/agent/$f" "$stage/data/agent/$f"
  done
  # Nunca incluir la clave de cifrado ni copias de backups dentro del propio backup.
  rm -f "$stage/data/state/attachments/.backup" 2>/dev/null || true
  {
    echo "nebu-backup v1"
    echo "creado: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "host: $(hostname)"
    echo "archivos:"
    (cd "$stage/data" && find . -type f | sort | sed 's/^/  /')
  } > "$stage/data/MANIFEST.txt"
  tar -czf "$tmp_tar" -C "$stage/data" .
  openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -in "$tmp_tar" -out "$out" -pass "file:$KEY_FILE"
  chmod 600 "$out"
  local sha bytes
  sha="$(shasum -a 256 "$out" | awk '{print $1}')"
  bytes="$(stat -f%z "$out")"
  printf '%s  %s\n' "$sha" "$(basename "$out")" > "$out.sha256"
  chmod 600 "$out.sha256"
  rm -rf "$work"
  trap - EXIT INT TERM
  # Retención: conservar las KEEP copias más nuevas.
  ls -1t "$BACKUP_DIR"/nebu-*.tar.gz.enc 2>/dev/null | awk -v keep="$KEEP" 'NR>keep {print}' | while read -r old; do
    rm -f "$old" "$old.sha256"
  done
  python3 - "$BACKUP_DIR/last-backup.json" "$out" "$sha" "$bytes" <<'PY'
import json, os, sys, datetime
p, out, sha, size = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
meta = {"ts": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00","Z"), "file": os.path.basename(out), "bytes": size, "sha256": sha, "encrypted": True, "cipher": "aes-256-cbc-pbkdf2", "keep": 7}
tmp = p + ".tmp"; open(tmp, "w").write(json.dumps(meta, indent=2) + "\n"); os.chmod(tmp, 0o600); os.replace(tmp, p)
print("backup_ok", os.path.basename(out), size, "bytes")
PY
}

do_list() {
  if [ ! -d "$BACKUP_DIR" ]; then echo "sin backups"; return 0; fi
  ls -lh "$BACKUP_DIR"/nebu-*.tar.gz.enc 2>/dev/null || echo "sin backups"
}

do_status() {
  if [ -f "$BACKUP_DIR/last-backup.json" ]; then cat "$BACKUP_DIR/last-backup.json"; else echo '{"ts":null}'; fi
}

do_restore() {
  ensure_key
  local file="$1" dest="$2" tmp_tar tmp_out work
  [ -f "$file" ] || { echo "no existe el backup: $file" >&2; exit 2; }
  [ -n "$dest" ] || { echo "uso: nebu-backup.sh restore <archivo.tar.gz.enc> <carpeta_destino>" >&2; exit 2; }
  mkdir -p "$dest"
  work="$(mktemp -d "${TMPDIR:-/tmp}/nebu-restore.XXXXXX")"
  tmp_tar="$work/restore.tar.gz"
  tmp_out="$work/out"
  mkdir -p "$tmp_out"
  trap 'rm -rf "$work" 2>/dev/null || true' EXIT INT TERM
  openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -in "$file" -out "$tmp_tar" -pass "file:$KEY_FILE"
  tar -xzf "$tmp_tar" -C "$tmp_out"
  [ -f "$tmp_out/MANIFEST.txt" ] || { echo "backup corrupto: falta manifiesto" >&2; exit 3; }
  cp -R "$tmp_out/." "$dest/"
  chmod 700 "$dest"
  rm -rf "$work"
  trap - EXIT INT TERM
  echo "restore_ok $dest"
}

do_verify() {
  ensure_key
  local file="$1" tmp_tar tmp_out work n
  [ -f "$file" ] || { echo "no existe el backup: $file" >&2; exit 2; }
  work="$(mktemp -d "${TMPDIR:-/tmp}/nebu-verify.XXXXXX")"
  tmp_tar="$work/verify.tar.gz"
  tmp_out="$work/out"
  mkdir -p "$tmp_out"
  trap 'rm -rf "$work" 2>/dev/null || true' EXIT INT TERM
  openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -in "$file" -out "$tmp_tar" -pass "file:$KEY_FILE"
  tar -xzf "$tmp_tar" -C "$tmp_out"
  [ -f "$tmp_out/MANIFEST.txt" ] || { echo "verify_fail: falta manifiesto" >&2; exit 3; }
  n="$(find "$tmp_out" -type f | wc -l | tr -d ' ')"
  python3 - "$tmp_out" <<'PY'
import json, os, sys
root = sys.argv[1]
ok = True
for sub in ['state', 'agent']:
    for f in os.listdir(os.path.join(root, sub)) if os.path.isdir(os.path.join(root, sub)) else []:
        if f.endswith('.json'):
            try: json.load(open(os.path.join(root, sub, f)))
            except Exception as e: ok = False; print('json_invalido', sub, f, e)
if os.path.exists(os.path.join(root, 'config.json')):
    try: json.load(open(os.path.join(root, 'config.json')))
    except Exception as e: ok = False; print('json_invalido config.json', e)
print('verify_ok' if ok else 'verify_fail')
sys.exit(0 if ok else 4)
PY
  echo "archivos=$n"
  rm -rf "$work"
  trap - EXIT INT TERM
}

cmd="${1:-status}"
case "$cmd" in
  backup) do_backup ;;
  list) do_list ;;
  status) do_status ;;
  restore) shift; do_restore "${1:-}" "${2:-}" ;;
  verify) shift; do_verify "${1:-}" ;;
  *) echo "uso: nebu-backup.sh {backup|list|status|restore <archivo> <destino>|verify <archivo>}" >&2; exit 2 ;;
esac
