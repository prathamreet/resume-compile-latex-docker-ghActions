# Agent Instructions: docker-latex

## Workspace Roles

- `context/`: Read-only personal background material (old resumes, portfolio notes, LinkedIn exports, job descriptions, custom fonts, or assets). Gitignored.
- `latex/`: LaTeX `.tex` source files. Put local-only drafts in `latex/private/` (gitignored) when working in a public repository.
- `dist/`: Final compiled PDFs named after each master `.tex` file (for example, `latex/main.tex` -> `dist/main.pdf`). Gitignored.
- `docker/`: Isolated TinyTeX container config (`Dockerfile`, `entrypoint.sh`, `packages.txt`).
- `build.ps1` / `build.sh`: Local Docker build and compile runners.

## Drafting LaTeX Files

1. Read all relevant files inside `context/` before drafting or updating `.tex` files in `latex/`.
2. Use only verified facts, metrics, dates, roles, and skills present in `context/` or explicitly provided by the user. Ask if required details are missing.
3. Keep output ATS-friendly by default:
   - Single-column layout, clean hierarchy, standard section headings, and `pdflatex` with `\usepackage[T1]{fontenc}`, `\usepackage{lmodern}`, `\input{glyphtounicode}`, and `\pdfgentounicode=1`.
   - Use `xelatex` (`% !TEX program = xelatex`) only when custom `.ttf`/`.otf` fonts from `context/` are requested.
4. Use packages already listed in `docker/packages.txt` (plus `TinyTeX-1` core packages). If a new package is required, add its TeX Live package name to `docker/packages.txt` and note that the Docker image will rebuild on the next run.
5. Keep intermediate `.aux`, `.log`, and `.fls` files out of the repo (`docker/entrypoint.sh` routes them to `/tmp`). Never commit personal `context/` or `dist/` files.

## Compilation & User Feedback Loop

- **Default (user compiles):** After creating or editing `.tex` files in `latex/`, do NOT run Docker automatically. Provide the compile command and ask the user to generate the PDF and share feedback (page fit, spacing, layout, wording):
  - Windows (PowerShell): `.\build.ps1` (or `.\build.ps1 <file.tex>`)
  - Linux / macOS / Git Bash: `./build.sh` (or `./build.sh <file.tex>`)
- **When explicitly asked by the user:** If the user asks you to run Docker, compile, or test the PDF yourself, execute the appropriate `build.ps1` / `build.sh` command, verify compilation succeeds without errors, check the generated PDF in `dist/` (page count, layout/text extraction if requested), and report the results concisely.
