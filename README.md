<div align="center">

# docker-latex

**Zero-install LaTeX resume workspace: compile ATS-friendly PDFs inside a tiny Docker container locally, and automate builds with GitHub Actions.**

[![Compile LaTeX PDFs](https://github.com/prathamreet/resume-compile-latex-docker-ghActions/actions/workflows/compile-latex.yml/badge.svg)](https://github.com/prathamreet/resume-compile-latex-docker-ghActions/actions/workflows/compile-latex.yml)
[![Latest Release](https://img.shields.io/github/v/release/prathamreet/resume-compile-latex-docker-ghActions?label=release)](https://github.com/prathamreet/resume-compile-latex-docker-ghActions/releases)
[![Downloads](https://img.shields.io/github/downloads/prathamreet/resume-compile-latex-docker-ghActions/total?label=downloads&color=brightgreen)](https://github.com/prathamreet/resume-compile-latex-docker-ghActions/releases)
[![Visitors](https://api.visitorbadge.io/api/VisitorHit?user=prathamreet&repo=resume-compile-latex-docker-ghActions&countColor=%23263759)](https://github.com/prathamreet/resume-compile-latex-docker-ghActions)
[![Docker](https://img.shields.io/badge/Docker-TinyTeX--1-2496ED?logo=docker&logoColor=white)](docker/Dockerfile)
[![License: MIT](https://img.shields.io/github/license/prathamreet/resume-compile-latex-docker-ghActions)](LICENSE)

</div>

### Why `docker-latex`?

LaTeX gives resumes crisp typography and accurate ATS parsing, without forcing you to install a 4-5 GB TeX Live suite on your laptop. It also supercharges AI-assisted resume building: drop your notes in `context/`, ask your AI assistant to generate `.tex` files in `latex/`, and compile directly into clean PDFs in `dist/`.

- **AI-boosted drafting:** [`AGENTS.md`](AGENTS.md) guides AI coding agents to read your `context/` files (old resume, LinkedIn, job descriptions), write clean `.tex` sources, and hand off a one-command compile to PDF.
- **Zero host bloat:** All TeX binaries and packages run inside an isolated Debian + TinyTeX-1 container.
- **ATS-ready PDFs:** Defaults to `latexmk` + `pdflatex` with `glyphtounicode` and scalable vector fonts (with `xelatex` and `lualatex` support).
- **Clean workspace:** Intermediate `.aux`, `.log`, and `.fls` files stay ephemeral in `/tmp`; only final PDFs land in `dist/`.
- **Fast GitHub Actions CI:** Pushes to `main` compile with cached TinyTeX (no Docker overhead in CI) and surface a minimal summary with a direct PDF download link.

---

## Structure

```text
docker-latex/
├── .github/workflows/
│   ├── compile-latex.yml   # Docker-free CI: cached TinyTeX -> compiled PDFs artifact
│   └── release.yml         # Tag push (v*): packages generic starter .zip & .tar.gz
├── context/                # Personal notes (old resume, LinkedIn, portfolio) [gitignored]
├── dist/                   # Compiled PDFs named from master .tex files [gitignored]
├── docker/                 # Dockerfile, entrypoint.sh (parallel latexmk), packages.txt
├── latex/                  # Tracked .tex sources (use latex/private/ for local-only drafts)
├── AGENTS.md               # AI agent instructions for drafting from context/ -> latex/
├── build.ps1               # Windows PowerShell runner
└── build.sh                # Linux / macOS / Git Bash runner
```

---

## How to Use

### Option 1: Cloud Only (Fork & Push)

1. **Fork** this repository on GitHub.
2. Upload or edit your `.tex` files inside `latex/` and push to `main`.
3. Open the **Actions** tab, select the **Compile LaTeX PDFs** run, and click the **`compiled-pdfs.zip`** download link in the summary.

### Option 2: Run Locally with Docker

Requires [Docker](https://www.docker.com/products/docker-desktop/) running on your machine:

1. Download the `.zip` (Windows) or `.tar.gz` (Linux/macOS) starter bundle from [Releases](https://github.com/prathamreet/resume-compile-latex-docker-ghActions/releases) (or clone this repo).
2. Add your personal notes to `context/` and your `.tex` files to `latex/`.
3. Compile into `dist/`:

**Windows (PowerShell):**
```powershell
.\build.ps1                  # Build image (first run) & compile all latex\*.tex
.\build.ps1 main.tex         # Compile one file -> dist\main.pdf
```
*(If blocked by execution policy: `powershell -ExecutionPolicy Bypass -File .\build.ps1`)*

**Linux / macOS / Git Bash:**
```bash
chmod +x build.sh
./build.sh                   # Build image (first run) & compile all latex/*.tex
./build.sh main.tex          # Compile one file -> dist/main.pdf
```

Partial `\input` files without `\documentclass` are skipped automatically, and intermediate `.aux`/`.log` files stay ephemeral in `/tmp`.

---

## Customization

- **Packages:** Add TeX Live package names to [`docker/packages.txt`](docker/packages.txt). The config hash auto-detects edits and rebuilds the image on your next run.
- **Engine:** Defaults to `pdflatex` (best for ATS). Override with `-Engine` / `--engine` (`pdflatex`, `xelatex`, `lualatex`) or add `% !TEX program = xelatex` at the top of a `.tex` file.
- **Custom Fonts / Assets:** Anything inside `context/` is mounted read-only via `TEXINPUTS` and `fontconfig`.

---

## Options

| PowerShell (`build.ps1`) | Bash (`build.sh`) | Effect |
| :--- | :--- | :--- |
| `[Target]` | `[target]` / `-t, --target` | Compile one `.tex` file |
| `-Engine <name>` | `-e, --engine <name>` | `auto`, `pdflatex`, `xelatex`, or `lualatex` |
| `-Rebuild` | `-r, --rebuild` | Force rebuild image (`--no-cache`) |
| `-Clean` | `-c, --clean` | Clear `dist/` before compiling |
| `-CleanOnly` | `--clean-only` | Clear `dist/` and exit |
| `-NoBuild` | `--no-build` | Skip image build/check |

---

## CI/CD & Releases

- **On `push` / `pull_request` to `main`:** [`compile-latex.yml`](.github/workflows/compile-latex.yml) restores cached `~/.TinyTeX` on `ubuntu-latest` (no Docker needed in CI), compiles tracked `latex/` files into `dist/`, uploads **`compiled-pdfs`**, and posts a minimal job summary with PDF sizes and a direct download link.
- **On tag push (`v*`):** [`release.yml`](.github/workflows/release.yml) packages the generic platform files (`docker/`, `build.ps1`, `build.sh`, a generated placeholder `latex/main.tex`, clean placeholders) into `.zip` and `.tar.gz` archives and publishes a GitHub Release.

---

[MIT License](LICENSE)
