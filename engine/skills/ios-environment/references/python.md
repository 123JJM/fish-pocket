# Python

For `pip`, a venv, and Python packages beyond the standard library.

Python 3.15 is built into the app: `python`, `python3`, `python3.15`, `pip`, `pip3` and `pip3.15` work, and so do `#!/usr/bin/env python3` scripts run as a whole command. Pure Python runs close to desktop speed. The standard library is complete apart from GUI modules: `sqlite3`, `ssl`, `threading`, `asyncio` and `venv` all work.

- `pip install` works for pure-Python packages. Outside a venv they go to `~/.local`. The first `pip` sets pip itself up, which takes a few seconds.
- `python3 -m venv .venv` works, and so does `source .venv/bin/activate` (for that one command, or for the rest of a terminal session). Its `bin/python`, `bin/pip` and the commands pip installs (`bin/black`, `bin/pytest`…) run anywhere in a command line.
- **Bundled packages:** `numpy`, `pandas`, `lxml`, `Pillow`, `python-docx`, `python-pptx`, `openpyxl` and `XlsxWriter` are installed. Do not `pip install` them; pip sees them as installed. A venv sees them only with `--system-site-packages`.
- **Other packages with compiled extensions do not work**: `matplotlib`, `scipy`, `torch`, `cryptography` and the like. pip fails to build them, or they fail to import. Say so instead of retrying, and look for a pure-Python alternative.
- **Programs that import `numpy`, `pandas`, `lxml`, `PIL`, `docx` or `pptx` run one at a time**, in a shared Python that stays loaded, so the next one imports them at once. While one runs, the next waits: keep them short, and do not run servers or endless loops in them. What a program sets inside these packages (pandas options, print options, random seeds) carries over to the next: set what you rely on. A program that imports them only through another package fails to import them: run it with `DSH_PYTHON_SHARED=1` in its environment.
- **`subprocess` runs only Python.** From Python, `subprocess.run([sys.executable, …])` and `python3 …` work; any other program (`git`, `ls`, a shell) raises `FileNotFoundError`. So does `multiprocessing`. Use Python's own modules (`shutil`, `pathlib`, `glob`) instead of shelling out.
- **Do not use `ctypes` to call system libraries.** Python runs inside the app's own process, so one wrong type or release crashes the whole app, not just the script.
- **No interactive Python.** `python3` with no script reads its program from stdin; there is no prompt, and `input()` gets only what was piped in.
- `uv`, `poetry` and `conda` are native programs and do not exist: use `pip` and `venv`.
