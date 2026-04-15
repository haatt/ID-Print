# -*- mode: python ; coding: utf-8 -*-
"""
IDPrintServer.spec — Spec de PyInstaller para el .app bundle de macOS

Cómo compilar:
    cd macos_port/gui/
    pyinstaller IDPrintServer.spec

El .app resultante estará en:
    macos_port/gui/dist/IDPrintServer.app
"""
from pathlib import Path

# ROOT es la raíz del proyecto (dos niveles sobre gui/)
ROOT         = Path(SPECPATH).parent.parent
MACOS_BUILD  = ROOT / 'macos_build'   # staging generado por build_macos.sh

a = Analysis(
    [str(ROOT / 'macos_port' / 'gui' / 'server_manager.py')],
    pathex=[str(ROOT / 'macos_port' / 'gui')],
    binaries=[],
    datas=[
        # Todo el payload del servidor va a Contents/Resources/app/
        (str(MACOS_BUILD / 'app'), 'app'),
    ],
    hiddenimports=[],
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=[],
    noarchive=False,
)

pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name='IDPrintServer',
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,
    console=False,       # sin ventana de terminal
    icon=str(MACOS_BUILD / 'IDPrintServer.icns'),
)

coll = COLLECT(
    exe,
    a.binaries,
    a.datas,
    strip=False,
    upx=False,
    name='IDPrintServer',
)

app = BUNDLE(
    coll,
    name='IDPrintServer.app',
    icon=str(MACOS_BUILD / 'IDPrintServer.icns'),
    bundle_identifier='com.idprint.server',
    info_plist={
        'CFBundleName':               'IDPrintServer',
        'CFBundleDisplayName':        'IDPrint Server',
        'CFBundleVersion':            '1.0.0',
        'CFBundleShortVersionString': '1.0.0',
        'NSHumanReadableCopyright':   'IDPrint',
        'LSUIElement':                False,
        'NSPrincipalClass':           'NSApplication',
        'NSAppleScriptEnabled':       False,
        'LSMinimumSystemVersion':     '12.0',
        # Entitlements necesarios para binding de red e impresión CUPS
        'com.apple.security.network.server': True,
        'com.apple.security.network.client': True,
        'com.apple.security.print':          True,
    },
)
