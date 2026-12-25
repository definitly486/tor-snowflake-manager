#!/usr/bin/env python3
"""Tor Snowflake Manager — FreeBSD."""
import os
import re
import shlex
import shutil
import subprocess
import threading
import time
import tkinter as tk
from pathlib import Path
from tkinter import ttk, messagebox

SESSION = "tor-snowflake"
SOCKS = "127.0.0.1:19050"
ENGINE = Path(__file__).resolve().with_name("tor-bridges-freebsd.sh")
ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
BOOT = re.compile(r"Bootstrapped\s+(\d+)%\s*(?:\(([^)]+)\))?")

class Manager:
    def __init__(self, root):
        self.root = root
        root.title("Tor Snowflake Manager")
        root.minsize(650, 480)
        self.set_window_icon()
        self.center_window(820, 650)
        self.status = tk.StringVar(value="Проверка сессии…")
        self.mode = tk.StringVar(value="2")
        self.percent = tk.IntVar(value=0)
        self.socks = tk.StringVar(value=SOCKS)
        self.busy = False
        self.last = None
        self.alive = False
        self.seen_alive = False

        main = ttk.Frame(root, padding=14)
        main.pack(fill="both", expand=True)
        ttk.Label(main, text="Tor Snowflake Manager", font=("TkDefaultFont", 19, "bold")).pack(anchor="w")
        ttk.Label(main, text="FreeBSD • управление через tmux").pack(anchor="w")
        box = ttk.LabelFrame(main, text="Состояние подключения", padding=12)
        box.pack(fill="x", pady=12)
        ttk.Label(box, textvariable=self.status, font=("TkDefaultFont", 13, "bold")).pack(anchor="w")
        self.bar = ttk.Progressbar(box, maximum=100, variable=self.percent)
        self.bar.pack(fill="x", pady=8)
        ttk.Label(box, textvariable=self.socks).pack(anchor="w")

        options = ttk.LabelFrame(main, text="Snowflake Client", padding=10)
        options.pack(fill="x")
        ttk.Radiobutton(options, text="1. Собрать из исходников (Git + Go)", variable=self.mode, value="1").pack(anchor="w")
        ttk.Radiobutton(options, text="2. Использовать системный snowflake-client", variable=self.mode, value="2").pack(anchor="w")

        actions = ttk.Frame(main)
        actions.pack(fill="x", pady=12)
        self.start_btn = ttk.Button(actions, text="Подключить", command=self.start)
        self.start_btn.pack(side="left", padx=(0, 6))
        self.stop_btn = ttk.Button(actions, text="Остановить", command=self.stop)
        self.stop_btn.pack(side="left", padx=6)
        ttk.Button(actions, text="Обновить", command=self.poll).pack(side="left", padx=6)
        ttk.Button(actions, text="Копировать SOCKS5", command=self.copy).pack(side="left", padx=6)

        logs = ttk.LabelFrame(main, text="Журнал tmux", padding=6)
        logs.pack(fill="both", expand=True)
        self.log = tk.Text(logs, wrap="word", state="disabled", font=("TkFixedFont", 10))
        scroll = ttk.Scrollbar(logs, command=self.log.yview)
        self.log.configure(yscrollcommand=scroll.set)
        scroll.pack(side="right", fill="y")
        self.log.pack(side="left", fill="both", expand=True)
        ttk.Label(main, text="Закрытие окна не останавливает Tor.").pack(anchor="w", pady=(8, 0))
        self.root.after(100, self.poll)
        self.root.after(2000, self.tick)

    def set_window_icon(self):
        """Set the application/window-manager icon using the installed PNG."""
        candidates = [
            Path(__file__).resolve().with_name("tor-snowflake-manager.png"),
            Path("/usr/local/share/pixmaps/tor-snowflake-manager.png"),
        ]
        for icon_path in candidates:
            try:
                if icon_path.is_file():
                    self._window_icon = tk.PhotoImage(file=str(icon_path))
                    self.root.iconphoto(True, self._window_icon)
                    return
            except tk.TclError:
                pass

    def center_window(self, width, height):
        """Open centered on the screen containing the pointer (multi-monitor safe)."""
        self.root.update_idletasks()
        screen_width = self.root.winfo_screenwidth()
        screen_height = self.root.winfo_screenheight()
        x = max(0, (screen_width - width) // 2)
        y = max(0, (screen_height - height) // 2)
        self.root.geometry(f"{width}x{height}+{x}+{y}")

    def run(self, args, timeout=12):
        return subprocess.run(args, capture_output=True, text=True, errors="replace", timeout=timeout)

    def write_log(self, value):
        if value == self.last:
            return
        self.last = value
        self.log.configure(state="normal")
        self.log.delete("1.0", "end")
        self.log.insert("end", value)
        self.log.see("end")
        self.log.configure(state="disabled")

    def parse(self, data):
        lines = data.splitlines()
        # Start from the latest Tor process, not an older bootstrap.
        last_start = max((i for i,x in enumerate(lines) if "Запускаю Tor" in x), default=-1)
        recent = lines[last_start:] if last_start >= 0 else lines
        matches = list(BOOT.finditer("\n".join(recent)))
        if matches:
            latest = matches[-1]
            self.percent.set(int(latest.group(1)))
            self.bootstrap_stage = latest.group(2) or ""
        else:
            self.bootstrap_stage = ""
        if any("Подключение через Tor успешно" in x or "Tor работает. SOCKS5 доступен" in x for x in recent):
            self.status.set("Подключено — выход через Tor подтверждён")
        elif any("Проверка соединения не удалась" in x for x in recent):
            self.status.set("Контроль соединения — ошибка проверки")
        elif any("Повторный запуск" in x or "Повторное подключение" in x or "Соединение потеряно" in x for x in recent):
            self.status.set("Ожидание повторного подключения")
        elif self.percent.get() == 100:
            self.status.set("Bootstrap 100% — проверка выхода через Tor")
        elif self.percent.get() > 0:
            stage = f" ({self.bootstrap_stage})" if self.bootstrap_stage else ""
            self.status.set(f"Подключение Tor: {self.percent.get()}%{stage}")
        else:
            self.status.set("Подключение / подготовка Snowflake…")

    def poll(self):
        tmux = shutil.which("tmux")
        if not tmux:
            self.alive = False
            self.status.set("Не установлен tmux")
            self.write_log("Установи зависимости согласно README.")
            return
        try:
            panes = self.run([tmux, "list-panes", "-t", SESSION, "-F", "#{pane_dead}"])
            session_exists = panes.returncode == 0
            pane_is_alive = session_exists and any(x.strip() == "0" for x in panes.stdout.splitlines())
            # Capture even a dead pane: remain-on-exit keeps the startup error visible.
            result = self.run([tmux, "capture-pane", "-p", "-J", "-S", "-1000", "-t", SESSION]) if session_exists else None
            self.alive = bool(pane_is_alive and result and result.returncode == 0)
            if result and result.returncode == 0:
                if self.alive and not self.seen_alive:
                    self.percent.set(0)
                self.seen_alive = self.alive
                data = ANSI.sub("", result.stdout)
                self.write_log(data)
                if self.alive:
                    self.parse(data)
                else:
                    self.percent.set(0)
                    self.status.set("Остановлен — последняя ошибка сохранена в журнале")
            else:
                self.seen_alive = False
                self.percent.set(0)
                self.status.set("Остановлен — сессия tmux не найдена")
        except (OSError, subprocess.TimeoutExpired) as e:
            self.status.set("Ошибка tmux")
            self.write_log(str(e))

    def tick(self):
        self.poll()
        self.root.after(2000, self.tick)

    def async_run(self, task):
        if self.busy:
            return
        self.busy = True
        self.start_btn.state(["disabled"])
        self.stop_btn.state(["disabled"])
        def worker():
            try:
                error = task()
            except Exception as e:
                error = str(e)
            self.root.after(0, lambda: self.finish(error))
        threading.Thread(target=worker, daemon=True).start()

    def finish(self, error):
        self.busy = False
        self.start_btn.state(["!disabled"])
        self.stop_btn.state(["!disabled"])
        self.poll()
        if error:
            messagebox.showerror("Tor Snowflake Manager", error)

    def start(self):
        if not ENGINE.is_file():
            messagebox.showerror("Ошибка", "Не найден файл " + str(ENGINE))
            return
        tmux = shutil.which("tmux")
        if not tmux:
            messagebox.showerror("Ошибка", "Не установлен tmux.")
            return
        if self.alive:
            self.poll()
            return
        mode = self.mode.get()
        self.percent.set(0)
        def task():
            result = self.run(["/bin/sh", str(ENGINE), "--daemon", mode], timeout=20)
            if result.returncode:
                return result.stderr + "\n" + result.stdout
            return None
        self.async_run(task)

    def stop(self):
        tmux = shutil.which("tmux")
        if not tmux:
            messagebox.showerror("Ошибка", "Не установлен tmux.")
            return
        if not self.alive:
            self.poll()
            return

        def task():
            # Ctrl+C отправляется в foreground process group tmux-pane.
            # Shell-скрипт обрабатывает SIGINT через trap и выполняет cleanup,
            # который завершает только запущенный им дочерний процесс Tor.
            sent = self.run([
                tmux, "send-keys", "-t", SESSION, "C-c"
            ], timeout=5)
            if sent.returncode:
                return sent.stderr or "Не удалось отправить Ctrl+C в сессию Tor Snowflake."

            # remain-on-exit может сохранять мёртвую pane, поэтому проверяем
            # pane_dead, а не наличие самой tmux-сессии.
            for _ in range(45):
                time.sleep(1)
                pane = self.run([
                    tmux, "list-panes", "-t", SESSION,
                    "-F", "#{pane_dead}"
                ], timeout=3)
                if pane.returncode or all(x.strip() == "1" for x in pane.stdout.splitlines()):
                    port = self.run([
                        "sockstat", "-4", "-l", "-p", "19050"
                    ], timeout=5)
                    if port.returncode == 0:
                        listeners = [
                            line for line in port.stdout.splitlines()[1:]
                            if line.strip()
                        ]
                        if not listeners:
                            return None
                        return (
                            "Скрипт завершился, но порт 127.0.0.1:19050 всё ещё занят. "
                            "Tor не подтверждённо остановлен; другие процессы не завершались. "
                            "Проверь ~/.local/share/tor-snowflake/tor.log и sockstat."
                        )
                    return "Не удалось проверить SOCKS-порт после остановки."

            return (
                "Скрипт не завершился за 45 секунд. "
                "tmux-сессия оставлена работать, чтобы не осиротить Tor. "
                "Проверь журнал: ~/.local/share/tor-snowflake/tor.log."
            )

        self.async_run(task)

    def copy(self):
        self.root.clipboard_clear()
        self.root.clipboard_append(SOCKS)
        self.root.update_idletasks()

def main():
    root = tk.Tk()
    Manager(root)
    root.mainloop()

if __name__ == "__main__":
    main()
