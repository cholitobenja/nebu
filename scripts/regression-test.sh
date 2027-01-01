#!/bin/sh
# Suite de regresión de Nebu: autodiagnóstico + animaciones + evaluación real de tareas + UI.
cd "$(dirname "$0")/.." || exit 1
FAIL=0
echo "### 1/4 · Autodiagnóstico"; ./scripts/self-test.sh || FAIL=1
echo ""
echo "### 2/4 · Animaciones"; python3 scripts/animations-test.py || FAIL=1
echo ""
echo "### 3/4 · Evaluación de tareas"; ./scripts/task-eval.sh || FAIL=1
echo ""
echo "### 4/4 · Pruebas de UI"; ./scripts/ui-test.sh || FAIL=1
echo ""
if [ "$FAIL" = "0" ]; then echo "✅ Regresión completa OK"; else echo "⚠️ Regresión con fallos"; fi
exit $FAIL
