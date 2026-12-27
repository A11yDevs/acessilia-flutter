#!/usr/bin/env python3
"""Despeja a árvore AT-SPI do app Linux rodando (Etapa 7).

É essa árvore (papéis, nomes, estados, foco) que o Orca lê no
Linux. Despejar a árvore prova o que o app EXPÕE ao leitor; não
prova a fala do Orca — para isso vale o roteiro manual em
docs/guides/roteiro-leitores-de-tela.md.

Uso (com o app aberto numa sessão com barramento AT-SPI):
    python3 tool/atspi_dump.py [trecho-do-nome-do-app]

Requer python3-pyatspi. Sai com código 2 se nenhum aplicativo
correspondente estiver no barramento de acessibilidade.
"""

import sys

import pyatspi


def dump(node, depth=0, seen=None):
    # Guarda REFERÊNCIAS, não id(): objetos pyatspi são temporários e
    # o id() de um filho já coletado é reutilizado pelo próximo, o que
    # podava a árvore no meio (visto na Etapa 7: só título + 2 botões).
    if seen is None:
        seen = []
    if depth > 30 or id(node) in {id(other) for other in seen}:
        return
    seen.append(node)  # referência viva: id não é reutilizado
    try:
        role = node.getRoleName()
        name = node.name or ""
        states = node.getState()
        flags = []
        for state, label in (
            (pyatspi.STATE_FOCUSED, "FOCUSED"),
            (pyatspi.STATE_FOCUSABLE, "focusable"),
            (pyatspi.STATE_SHOWING, "showing"),
            (pyatspi.STATE_SENSITIVE, "sensitive"),
            (pyatspi.STATE_CHECKED, "checked"),
            (pyatspi.STATE_SELECTED, "selected"),
        ):
            if states.contains(state):
                flags.append(label)
        print(f"{'  ' * depth}{role} {name!r} {' '.join(flags)}".rstrip())
    except Exception as exc:  # nó morreu no meio do despejo
        print(f"{'  ' * depth}<erro: {exc}>")
        return
    for i in range(node.childCount):
        child = node.getChildAtIndex(i)
        if child is not None:
            dump(child, depth + 1, seen)


def main():
    needle = (sys.argv[1] if len(sys.argv) > 1 else "acessilia").lower()
    desktop = pyatspi.Registry.getDesktop(0)
    apps = [desktop.getChildAtIndex(i) for i in range(desktop.childCount)]
    print("aplicativos no barramento AT-SPI:",
          [a.name for a in apps if a is not None])
    matches = [a for a in apps if a is not None and needle in (a.name or "").lower()]
    if not matches:
        print(f"nenhum aplicativo com {needle!r} no nome", file=sys.stderr)
        return 2
    for app in matches:
        dump(app)
    return 0


if __name__ == "__main__":
    sys.exit(main())
