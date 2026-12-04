# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Second Take: app desktop (macOS arm64 e Windows x64) e CLI em Python que diagnostica e recupera clipes Sony XAVC S corrompidos sem recodificar (saída bit a bit idêntica ao que a câmera gravou). GPL v3, Super8 Produtora. Código, comentários, commits e CHANGELOG são em português do Brasil.

## Comandos

```bash
# ambiente igual ao do CI/build (dependências travadas com hash)
python -m pip install --require-hashes -r requirements-build.txt
python -m pip install --no-deps -e .

python -m pytest                                   # suíte inteira (~15 s; precisa de ffmpeg e python3-tk)
python -m pytest tests/test_layouts.py             # um arquivo
python -m pytest tests/test_recovery.py -k header  # um teste por nome

secondtake scan PASTA --csv diag.csv               # CLI
secondtake repair PASTA -o SAIDA [--mode cabecalho|reconstruir|extrair] [--ref CLIPE] [--data-start N] [--verify]
secondtake-gui                                     # interface

scripts/build_macos.sh [--install]                 # .app + .dmg + .zip em dist/ (precisa de create-dmg)
.\scripts\build_windows.ps1                        # Setup.exe (Inno Setup 6) + zip portátil
python scripts/smoke_test.py "dist/Second Take.app/Contents/MacOS/Second Take"   # teste de fumaça do app empacotado
```

Não há linter configurado. `tests/conftest.py` põe `src/` no path e força `SECONDTAKE_LANG=pt` (os testes conferem mensagens em português).

## Arquitetura

- `core.py`: diagnóstico (`diagnose`), escolha da referência (`_assign_references`, pela `signature` técnica), troca de cabeçalho, leitura de metadados (moov, SPS/`avcC`, `hvcC`, XML da câmera `C0001M01.XML`), prévia via ffmpeg, CSV.
- `rebuild.py`: árvore de boxes MP4, perfil da referência (`load_profile`), varredura dos blocos (`scan_chunks`), resync em IDR, novo `moov` (`build_moov`), extração bruta, sniff do codec.
- `safeio.py`: toda saída passa por escrita atômica (`.part` oculto + fsync + rename) e nome livre (`_2`, `_3`…). Nunca escrever saída direto nem sobrescrever; originais nunca são modificados (há testes para isso).
- `gui.py`: CustomTkinter + tkinterdnd2, sem lógica de recuperação. Trabalho pesado em `threading.Thread`, comunicação com a UI por `queue.Queue` lida em `_poll`. A CLI (`cli.py`) usa o mesmo `core`/`rebuild`.
- `i18n.py`: `CATALOG = {chave: (pt, en)}`; `t()` traduz na hora, `L()`/`Join()` guardam chave + parâmetros e traduzem ao exibir (a troca de idioma reconstrói a janela). Todo texto novo de interface, diagnóstico, CSV ou CLI entra nos dois idiomas; `test_i18n` acusa chave faltando.
- `distribution.py`: origem da cópia (`FLAVOR` = `github` ou `appstore`, vindo do módulo `secondtake_flavor` que só o build `--appstore` empacota, ou de `SECONDTAKE_DISTRIBUTION` nos testes). Na loja: `UPDATES=False` (sem updater, diretriz 2.4.5(vii)), só o ffmpeg embutido, pasta Filmes real via `pwd` (no sandbox o `~` é o container).
- `updater.py`: consulta `releases/latest` do GitHub e compara com `__version__` em `src/secondtake/__init__.py` (fonte única da versão, lida pelo `pyproject.toml`).

### Modelo de recuperação

O XAVC S grava blocos regulares de ~0,5 s: `[G × rtmd][G AUs H.264, cada um começando com AUD (NAL 9)][áudio LPCM big-endian]`. Status do diagnóstico (também no CSV): `OK`, `CABECALHO_DANIFICADO`, `SEM_MOOV`, `VAZIO`, `DESCONHECIDO`. Modos (`clip.extra['mode']`): `cabecalho`, `reconstruir`, `extrair`.

- **Layout por estrutura, não por posição**: `parse_layout` lê as boxes desde o `ftyp` em 0 até o `mdat`. O início dos dados muda por câmera (FX3 262144, FX30 131072 com box `meta` depois do `moov`; `.RSV` começa direto nos dados, no byte 0). `c.extra['data_start']` vem do 1º offset do índice.
- **Troca de cabeçalho** (índice íntegro): só aceita referência com o mesmo `data_start`; layout diferente é recusado (`err.ref_layout_mismatch`), inclusive com `--ref` forçado. Funciona para H.264 e H.265.
- **Reconstrução e extração bruta**: só H.264. Clipes H.265 (XAVC HS) sem índice são recusados (`err.hevc_rebuild`/`diag.hevc_rebuild`) e referências H.265 nunca reconstroem H.264. O layout de blocos do XAVC HS ainda não foi medido em arquivo real.

### Testes

`tests/synth.py` gera clipes XAVC sintéticos com ffmpeg (`codec='h264'|'hevc'`, `data_start=262144|131072`, `tail_meta`) e escreve o `moov` de forma independente do código do app. Todo formato ou correção novo ganha teste com um clipe sintético com o dano correspondente; os testes de recuperação comparam por `framemd5` e PCM com o original. Nunca usar nem versionar material de câmera de clientes (o `.gitignore` bloqueia `*.MP4`, `*.MOV` etc.).

## Regras de interface e plataforma

- Visual: CustomTkinter seguindo claro/escuro do sistema, uma ação principal em azul, menus nativos (no Mac, Sobre/Ajustes ⌘,/Verificar atualizações no menu do app; no Windows, menu Arquivo), ícone claquete "TAKE 2". O Treeview usa o tema clam forçado.
- **Nunca chamar `deiconify` antes do `mainloop`**: no Windows o `mainloop` do CustomTkinter 6 esconde a janela e ela não volta (por isso `after(0, self._reveal)`). O smoke test (`SECONDTAKE_SMOKE=1`, `gui._smoke`) confere `state()`.
- Toda mudança considera Mac e Windows. O PyInstaller precisa de `--hidden-import PIL._tkinter_finder` nos dois scripts de build.

## CI e release

- `tests.yml`: pytest no Linux (Python 3.10 e 3.13) em push/PR.
- `build.yml` (push na main) e `release.yml` (tag `v*`): jobs macOS e Windows em paralelo (lockfile → pytest → build → smoke); o job `publish` só roda com os dois verdes. Actions fixadas por SHA; `contents: write` só no `publish`.
- Assinatura macOS (desde a 0.9.13): `build_macos.sh` é ad-hoc por padrão; com `SECONDTAKE_SIGN_ID` assina com Developer ID + hardened runtime (`scripts/entitlements.plist`) e, com a API key (`APPLE_API_KEY_PATH/ID/ISSUER_ID`) ou `SECONDTAKE_NOTARY_PROFILE`, notariza e grampeia o `.app` e o `.dmg`. Só o `release.yml` notariza (secrets `MACOS_CERT_P12`, `MACOS_CERT_PASSWORD`, `APPLE_TEAM_ID`, `APPLE_API_KEY_P8`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID`); o `build.yml` segue ad-hoc. O DMG ad-hoc leva o atalho "Abrir Ajustes de Segurança" e `assets/Leia-me-adhoc.txt`/`dmg_background_adhoc*.png`; o notarizado, não.
- Dependências: mudar versão exige editar `requirements-build.in`, regenerar o lockfile (comando no topo de `requirements-build.txt`, via `uv pip compile --universal --generate-hashes`) e testar o app empacotado. O `pyproject.toml` mantém faixas amplas.
- Toda versão publicada: novo `__version__`, nova seção no topo do `CHANGELOG.md` e uma tag `vX.Y.Z` nova (nunca reutilizar tag publicada). A tag só depois do `build` da main ficar verde.
- ffmpeg embutido (desde a 0.9.14): `scripts/build_ffmpeg.sh <saída> macos|linux|win64` compila o FFmpeg LGPL mínimo (tag e commit fixados no script; nada de `--enable-gpl`). `build_macos.sh`/`build_windows.ps1` copiam com `SECONDTAKE_FFMPEG_DIR` para o lado do executável; `core.bundled_bin()` acha ali. Componente novo usado pelo app (demuxer, filtro, protocolo) tem de entrar no `configure` do script; a suíte pode ser conferida com o build mínimo no lugar do ffmpeg do sistema. O `.tar.gz` do fonte vai em toda release (LGPL).
- Mac App Store (desde a 0.9.14): `build_macos.sh --appstore` (sandbox, sem updater, `.pkg`). Com `SECONDTAKE_MAS_PROFILE` assina com Apple Distribution e gera o `.pkg` (só roda instalado pelo TestFlight); sem perfil, é a versão sandbox de teste local (aceita `--install`). Job `macos-appstore` no `release.yml` (secrets `MAS_APP_CERT_P12`, `MAS_INSTALLER_CERT_P12`, `MAS_CERT_PASSWORD`, `MAS_PROVISION_PROFILE` + API key). Texto novo que só faz sentido fora da loja (updater, link de doação, Homebrew) fica atrás de `distribution.APPSTORE`/`UPDATES`. Preço na loja: US$ 14,99; doação nunca dentro do app da loja.
- Licença: GPL v3+ com permissão adicional para a App Store (`LICENSE-APPSTORE.md`); contribuições entram com essa permissão.
