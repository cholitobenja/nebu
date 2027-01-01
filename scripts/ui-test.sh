#!/bin/sh
# Pruebas de UI de Nebu (panel, hitbox, turbo, avisos, ventanas, anotaciones).
exec python3 "$(dirname "$0")/ui-test.py" "$@"
