"""Canal de distribuição (GitHub × Mac App Store), ffmpeg embutido e acesso a pastas no sandbox."""
import os
import shutil
import sys

import pytest

from secondtake import core, distribution, i18n, updater

sys.path.insert(0, os.path.dirname(__file__))
import synth  # noqa: E402


@pytest.fixture(autouse=True)
def isolated_config(monkeypatch, tmp_path):
    monkeypatch.setattr(i18n, '_config_path', lambda: str(tmp_path / 'config.json'))


def test_default_is_github():
    assert distribution.FLAVOR == os.environ.get('SECONDTAKE_DISTRIBUTION', 'github')
    if distribution.FLAVOR == 'github':
        assert distribution.UPDATES and not distribution.APPSTORE


def test_appstore_never_checks_github(monkeypatch):
    monkeypatch.setattr(distribution, 'UPDATES', False)

    def boom():
        raise AssertionError('a versão da loja não pode consultar o GitHub')
    assert updater.check(force=True, fetch=boom) is None
    assert updater.check(force=False, fetch=boom) is None


def test_default_output_is_real_movies_folder(monkeypatch):
    # no sandbox o HOME aponta para o container; a pasta Filmes real vem do banco de usuários
    monkeypatch.setenv('HOME', '/tmp/container/Data')
    out = distribution.default_output()
    assert out.endswith(os.path.join('Movies', 'SecondTake'))
    if os.name == 'posix':
        assert not out.startswith('/tmp/container')


def test_bundled_ffmpeg_comes_first(monkeypatch, tmp_path):
    exe = tmp_path / ('ffprobe.exe' if sys.platform == 'win32' else 'ffprobe')
    exe.write_bytes(b'')
    monkeypatch.setattr(sys, 'frozen', True, raising=False)
    monkeypatch.setattr(sys, 'executable', str(tmp_path / 'Second Take'))
    assert core.ffmpeg_bin('ffprobe') == str(exe)


def test_appstore_uses_only_bundled_ffmpeg(monkeypatch):
    monkeypatch.setattr(distribution, 'APPSTORE', True)
    monkeypatch.setattr(core.shutil, 'which', lambda name: '/opt/homebrew/bin/' + name)
    assert core.ffmpeg_bin() is None          # não empacotado: nada de Homebrew no sandbox


def test_folder_readable(tmp_path):
    assert core.folder_readable(str(tmp_path))
    assert not core.folder_readable(str(tmp_path / 'nao-existe'))


@pytest.mark.skipif(shutil.which('ffmpeg') is None, reason='ffmpeg não encontrado (clipe sintético)')
def test_scan_files_without_folder_access(monkeypatch, tmp_path):
    """Sandbox: arquivo escolhido sozinho, pasta sem permissão de listagem. Analisa sem quebrar."""
    clip = tmp_path / 'C0001.MP4'
    synth.make_xavc(str(clip), seconds=1.0)
    real = os.listdir

    def denied(path='.'):
        if os.path.abspath(path) == str(tmp_path):
            raise PermissionError(1, 'Operation not permitted', path)
        return real(path)
    monkeypatch.setattr(core.os, 'listdir', denied)
    clips = core.scan_files([str(clip)])
    assert len(clips) == 1 and clips[0].path == str(clip)
