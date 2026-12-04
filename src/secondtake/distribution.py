"""De onde veio esta cópia do app: GitHub (padrão) ou Mac App Store.

O build da loja (scripts/build_macos.sh --appstore) empacota um módulo `secondtake_flavor`
com FLAVOR = 'appstore'. Sem ele (GitHub, pip, testes) vale a variável SECONDTAKE_DISTRIBUTION
ou 'github'.

Na loja (diretriz 2.4.5 da Apple):
- nenhuma verificação de atualização fora da loja;
- o app roda no App Sandbox: o `~` do Python aponta para o container, por isso a pasta Filmes
  real é resolvida pelo banco de usuários.
"""
from __future__ import annotations

import os
import sys

try:                                    # gerado só no build da loja
    import secondtake_flavor as _flavor  # type: ignore[import-not-found]
    FLAVOR = str(getattr(_flavor, 'FLAVOR', 'github'))
except ImportError:
    FLAVOR = os.environ.get('SECONDTAKE_DISTRIBUTION', 'github')

APPSTORE = FLAVOR == 'appstore'
UPDATES = not APPSTORE                  # updater próprio só fora da loja


def sandboxed() -> bool:
    """Rodando dentro do App Sandbox do macOS (o sistema define essa variável no container)."""
    return sys.platform == 'darwin' and bool(os.environ.get('APP_SANDBOX_CONTAINER_ID'))


def real_home() -> str:
    """Pasta pessoal real. No sandbox, HOME aponta para ~/Library/Containers/<id>/Data."""
    if os.name == 'posix':
        try:
            import pwd
            return pwd.getpwuid(os.getuid()).pw_dir
        except (ImportError, KeyError):
            pass
    return os.path.expanduser('~')


def default_output() -> str:
    """Pasta de saída padrão: Filmes/SecondTake (no sandbox, liberada pelo entitlement assets.movies)."""
    return os.path.join(real_home(), 'Movies', 'SecondTake')
