"""
IDPrintServer — Administrador de servidor macOS
Equivalente al Id-server.exe de Windows, construido con tkinter.
"""
import os
import sys
import socket
import subprocess
import threading
import tkinter as tk
from tkinter import messagebox
from pathlib import Path


# ── Resolución de rutas ────────────────────────────────────────────────────────
# Dentro del .app bundle, sys.executable está en Contents/MacOS/IDPrintServer.
# Los recursos están en Contents/Resources/.
if getattr(sys, 'frozen', False):
    _macos_dir = Path(sys.executable).parent          # .app/Contents/MacOS/
    RESOURCES  = _macos_dir.parent / 'Resources'      # .app/Contents/Resources/
else:
    # Ejecución directa desde el fuente (desarrollo)
    RESOURCES = Path(__file__).parent.parent / 'macos_build' / 'resources_dev'

APP_DIR   = RESOURCES / 'app'
SCRIPTS   = APP_DIR   / 'scripts'
ICONS_DIR = APP_DIR   / 'icons'
PHP_PID   = APP_DIR   / 'pids' / 'php.pid'
CADDY_PID = APP_DIR   / 'pids' / 'caddy.pid'
START_SH  = SCRIPTS   / 'start_server.sh'
STOP_SH   = SCRIPTS   / 'stop_server.sh'


# ── Utilidades ─────────────────────────────────────────────────────────────────
def get_local_ip() -> str:
    """Devuelve la IP de la red local, o 'localhost' si no hay red."""
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(('8.8.8.8', 80))
            return s.getsockname()[0]
    except Exception:
        return 'localhost'


def process_alive(pidfile: Path) -> bool:
    """Comprueba si el proceso cuyo PID está en pidfile sigue corriendo."""
    if not pidfile.exists():
        return False
    try:
        pid = int(pidfile.read_text().strip())
        os.kill(pid, 0)
        return True
    except (ValueError, ProcessLookupError, PermissionError):
        return False


def run_script(script: Path) -> subprocess.CompletedProcess:
    return subprocess.run(
        ['bash', str(script), str(RESOURCES)],
        capture_output=True, text=True, timeout=20
    )


# ── Ventana principal ──────────────────────────────────────────────────────────
class App(tk.Tk):
    POLL_MS    = 2000   # intervalo de actualización de estado (ms)
    BG_HEADER  = '#1a1a2e'
    BG_STATUS  = '#f5f5f5'
    BG_MAIN    = '#ffffff'
    COLOR_ON   = '#27ae60'
    COLOR_OFF  = '#95a5a6'
    COLOR_STOP = '#c0392b'

    def __init__(self):
        super().__init__()
        self.title('IDPrint Server')
        self.resizable(False, False)
        self.configure(bg=self.BG_MAIN)
        self._icons: dict[str, tk.PhotoImage] = {}
        self._load_icons()
        self._build_ui()
        self._schedule_poll()

    # ── Carga de íconos ────────────────────────────────────────────────────────
    def _load_icons(self):
        for name in ('play', 'stop', 'server', 'public', 'port', 'cert', 'win'):
            path = ICONS_DIR / f'{name}.png'
            if path.exists():
                try:
                    img = tk.PhotoImage(file=str(path))
                    # Escalar si la imagen es muy grande
                    if img.width() > 24:
                        factor = img.width() // 24
                        img = img.subsample(factor, factor)
                    self._icons[name] = img
                except Exception:
                    pass

    def _icon(self, name: str):
        return self._icons.get(name, '')

    # ── Construcción de la UI ──────────────────────────────────────────────────
    def _build_ui(self):
        PAD = 14

        # — Encabezado —
        header = tk.Frame(self, bg=self.BG_HEADER, pady=10)
        header.pack(fill='x')
        tk.Label(
            header, text='  IDPrint Server',
            font=('Helvetica', 17, 'bold'),
            fg='white', bg=self.BG_HEADER,
            image=self._icon('server'), compound='left'
        ).pack(side='left', padx=PAD)

        # — Franja de estado —
        status_frame = tk.Frame(self, bg=self.BG_STATUS, padx=PAD, pady=8)
        status_frame.pack(fill='x')

        self._dot = tk.Label(
            status_frame, text='●',
            font=('Helvetica', 20), fg=self.COLOR_OFF, bg=self.BG_STATUS
        )
        self._dot.pack(side='left')

        self._status_lbl = tk.Label(
            status_frame, text='Detenido',
            font=('Helvetica', 12), bg=self.BG_STATUS
        )
        self._status_lbl.pack(side='left', padx=6)

        # — Info de URLs —
        info = tk.Frame(self, bg=self.BG_MAIN, padx=PAD, pady=PAD)
        info.pack(fill='x')

        self._url_var = tk.StringVar(value='https://localhost')
        self._lan_var = tk.StringVar(value=f'LAN: https://{get_local_ip()}')

        def info_row(icon_name, var, row):
            tk.Label(
                info, image=self._icon(icon_name) or None,
                bg=self.BG_MAIN, width=26
            ).grid(row=row, column=0, sticky='w', pady=3)
            tk.Label(
                info, textvariable=var, anchor='w',
                font=('Helvetica', 11), bg=self.BG_MAIN
            ).grid(row=row, column=1, sticky='w', padx=6)

        info_row('server', self._url_var, 0)
        info_row('public', self._lan_var, 1)

        # — Botones Iniciar / Detener —
        btn_frame = tk.Frame(self, bg=self.BG_MAIN, pady=4)
        btn_frame.pack()

        self._start_btn = tk.Button(
            btn_frame, text='  Iniciar',
            image=self._icon('play'), compound='left',
            font=('Helvetica', 12), bg=self.COLOR_ON, fg='white',
            activebackground='#2ecc71', activeforeground='white',
            relief='flat', padx=12, pady=7,
            command=self._on_start
        )
        self._start_btn.pack(side='left', padx=8)

        self._stop_btn = tk.Button(
            btn_frame, text='  Detener',
            image=self._icon('stop'), compound='left',
            font=('Helvetica', 12), bg=self.COLOR_STOP, fg='white',
            activebackground='#e74c3c', activeforeground='white',
            relief='flat', padx=12, pady=7,
            command=self._on_stop, state='disabled'
        )
        self._stop_btn.pack(side='left', padx=8)

        # — Botón "Abrir en navegador" —
        tk.Button(
            self, text='Abrir en navegador',
            font=('Helvetica', 10), relief='flat',
            fg='#2980b9', bg=self.BG_MAIN, cursor='hand2',
            command=lambda: subprocess.Popen(['open', 'https://localhost'])
        ).pack(pady=(0, 6))

        # — Cola de log —
        log_frame = tk.LabelFrame(
            self, text='Log reciente', font=('Helvetica', 10),
            padx=PAD, pady=4, bg=self.BG_MAIN
        )
        log_frame.pack(fill='both', expand=True, padx=PAD, pady=(0, PAD))

        self._log = tk.Text(
            log_frame, height=7, state='disabled',
            font=('Menlo', 9), bg='#1e1e1e', fg='#d4d4d4',
            relief='flat', wrap='none'
        )
        self._log.pack(fill='both', expand=True)

        self.geometry('430x400')

    # ── Acciones de botones ────────────────────────────────────────────────────
    def _on_start(self):
        self._start_btn.config(state='disabled')
        self._stop_btn.config(state='disabled')
        threading.Thread(target=self._do_start, daemon=True).start()

    def _do_start(self):
        result = run_script(START_SH)
        self.after(0, self._start_done, result)

    def _start_done(self, result: subprocess.CompletedProcess):
        if result.returncode != 0:
            messagebox.showerror(
                'Error al iniciar',
                f'No se pudo iniciar el servidor:\n\n{result.stderr}'
            )
        self._refresh_status()

    def _on_stop(self):
        self._start_btn.config(state='disabled')
        self._stop_btn.config(state='disabled')
        threading.Thread(target=self._do_stop, daemon=True).start()

    def _do_stop(self):
        run_script(STOP_SH)
        self.after(0, self._refresh_status)

    # ── Actualización de estado ────────────────────────────────────────────────
    def _schedule_poll(self):
        self._refresh_status()
        self.after(self.POLL_MS, self._schedule_poll)

    def _refresh_status(self):
        running = process_alive(PHP_PID) and process_alive(CADDY_PID)
        if running:
            self._dot.config(fg=self.COLOR_ON)
            self._status_lbl.config(text='En ejecución')
            self._start_btn.config(state='disabled')
            self._stop_btn.config(state='normal')
            self._url_var.set('https://localhost')
            self._lan_var.set(f'LAN: https://{get_local_ip()}')
        else:
            self._dot.config(fg=self.COLOR_OFF)
            self._status_lbl.config(text='Detenido')
            self._start_btn.config(state='normal')
            self._stop_btn.config(state='disabled')
        self._tail_log()

    def _tail_log(self):
        log_path = APP_DIR / 'logs' / 'php.log'
        if not log_path.exists():
            return
        try:
            lines = log_path.read_text(errors='replace').splitlines()[-25:]
            self._log.config(state='normal')
            self._log.delete('1.0', 'end')
            self._log.insert('end', '\n'.join(lines))
            self._log.config(state='disabled')
            self._log.see('end')
        except Exception:
            pass


if __name__ == '__main__':
    app = App()
    app.mainloop()
