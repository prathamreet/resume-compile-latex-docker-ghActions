#!/usr/bin/env bash
set -euo pipefail

# Prevent Git Bash / MSYS2 on Windows from rewriting container paths like /workspace/latex
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL="*"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="${DOCKER_LATEX_IMAGE:-docker-latex:latest}"

DOCKER_DIR="$SCRIPT_DIR/docker"
LATEX_DIR="$SCRIPT_DIR/latex"
ASSETS_DIR="$SCRIPT_DIR/assets"
ARTIFACTS_DIR="$SCRIPT_DIR/artifacts"
OUTPUT_DIR="$SCRIPT_DIR/output"

TARGET=""
ENGINE="auto"
REBUILD=0
CLEAN=0
CLEAN_ONLY=0
NO_BUILD=0

usage() {
    cat <<'EOF'
Usage: ./build.sh [options] [target.tex]

Scan latex/ and compile root LaTeX documents inside an isolated, lightweight
TinyTeX Docker container, writing intermediate files to artifacts/ and PDFs to output/.

Options:
  -t, --target <file>    Compile a single .tex file (relative to latex/ or filename)
  -e, --engine <engine>  TeX engine: auto (default), pdflatex, xelatex, lualatex
  -r, --rebuild          Force rebuild the Docker image (--no-cache)
  -c, --clean            Clean artifacts/ and output/ before compiling
      --clean-only       Clean artifacts/ and output/ and exit
      --no-build         Skip building/updating Docker image (requires existing image)
  -h, --help             Show this help message

Examples:
  ./build.sh
  ./build.sh ats-resume.tex
  ./build.sh --engine xelatex my-resume.tex
  ./build.sh --clean --rebuild
EOF
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -t|--target)
                [ $# -lt 2 ] && { echo "[error] Missing value for $1" >&2; exit 1; }
                TARGET="$2"
                shift 2
                ;;
            -e|--engine)
                [ $# -lt 2 ] && { echo "[error] Missing value for $1" >&2; exit 1; }
                ENGINE="$2"
                shift 2
                ;;
            -r|--rebuild)
                REBUILD=1
                shift
                ;;
            -c|--clean)
                CLEAN=1
                shift
                ;;
            --clean-only)
                CLEAN_ONLY=1
                CLEAN=1
                shift
                ;;
            --no-build)
                NO_BUILD=1
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            -*)
                echo "[error] Unknown option: $1" >&2
                usage >&2
                exit 1
                ;;
            *)
                if [ -n "$TARGET" ]; then
                    echo "[error] Multiple targets specified ('$TARGET' and '$1')." >&2
                    exit 1
                fi
                TARGET="$1"
                shift
                ;;
        esac
    done

    case "$ENGINE" in
        auto|pdflatex|xelatex|lualatex) ;;
        *)
            echo "[error] Invalid engine '$ENGINE'. Expected: auto, pdflatex, xelatex, lualatex." >&2
            exit 1
            ;;
    esac
}

clean_directory_keep_gitkeep() {
    local dir="$1"
    if [ -d "$dir" ]; then
        find "$dir" -mindepth 1 -maxdepth 1 ! -name '.gitkeep' -exec rm -rf {} +
    fi
}

verify_docker_ready() {
    if ! command -v docker >/dev/null 2>&1; then
        echo "[error] 'docker' command not found. Please install Docker first." >&2
        exit 1
    fi

    if ! docker info >/dev/null 2>&1; then
        echo "[error] Docker daemon is not running. Start Docker Desktop / dockerd and retry." >&2
        exit 1
    fi
}

compute_config_hash() {
    local files=(
        "$DOCKER_DIR/Dockerfile"
        "$DOCKER_DIR/packages.txt"
        "$DOCKER_DIR/entrypoint.sh"
    )
    if command -v sha256sum >/dev/null 2>&1; then
        cat "${files[@]}" | sha256sum | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        cat "${files[@]}" | shasum -a 256 | awk '{print $1}'
    elif command -v openssl >/dev/null 2>&1; then
        cat "${files[@]}" | openssl dgst -sha256 -r | awk '{print $1}'
    else
        echo "unknown"
    fi
}

ensure_docker_image() {
    local config_hash
    config_hash="$(compute_config_hash)"

    local image_exists=0
    local current_label=""
    if current_label="$(docker image inspect --format '{{index .Config.Labels "latex.config.hash"}}' "$IMAGE_NAME" 2>/dev/null)"; then
        image_exists=1
    else
        verify_docker_ready
    fi

    if [ "$NO_BUILD" -eq 1 ]; then
        if [ "$image_exists" -eq 0 ]; then
            echo "[error] Docker image '$IMAGE_NAME' not found and --no-build was set." >&2
            exit 1
        fi
        return 0
    fi

    if [ "$REBUILD" -eq 1 ]; then
        echo "[docker] Rebuilding image '$IMAGE_NAME' (--no-cache)..."
        DOCKER_BUILDKIT=1 docker build --no-cache --label "latex.config.hash=$config_hash" -t "$IMAGE_NAME" "$DOCKER_DIR"
    elif [ "$image_exists" -eq 0 ] || [ "$config_hash" = "unknown" ] || [ "$current_label" != "$config_hash" ]; then
        echo "[docker] Building lightweight TinyTeX image '$IMAGE_NAME'..."
        DOCKER_BUILDKIT=1 docker build --label "latex.config.hash=$config_hash" -t "$IMAGE_NAME" "$DOCKER_DIR"
    else
        echo "[docker] Image '$IMAGE_NAME' is up to date."
    fi
}

run_compiler_container() {
    local host_root="$SCRIPT_DIR"
    if command -v cygpath >/dev/null 2>&1; then
        host_root="$(cygpath -m "$SCRIPT_DIR")"
    fi

    local -a user_flags=()
    case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*) ;;
        *)
            user_flags=(--user "$(id -u):$(id -g)")
            ;;
    esac

    local -a container_args=(--engine "$ENGINE")
    if [ -n "$TARGET" ]; then
        container_args+=(--target "$TARGET")
    fi

    echo "[run] Compiling LaTeX documents from latex/..."
    docker run --rm \
        ${user_flags[@]+"${user_flags[@]}"} \
        -v "${host_root}/latex:/workspace/latex:ro" \
        -v "${host_root}/assets:/workspace/assets:ro" \
        -v "${host_root}/artifacts:/workspace/artifacts" \
        -v "${host_root}/output:/workspace/output" \
        "$IMAGE_NAME" \
        "${container_args[@]}"
}

main() {
    local start_ts
    start_ts="$(date +%s)"

    parse_args "$@"

    mkdir -p "$LATEX_DIR" "$ASSETS_DIR" "$ARTIFACTS_DIR" "$OUTPUT_DIR"

    if [ "$CLEAN" -eq 1 ]; then
        echo "[clean] Cleaning artifacts/ and output/ (preserving .gitkeep)..."
        clean_directory_keep_gitkeep "$ARTIFACTS_DIR"
        clean_directory_keep_gitkeep "$OUTPUT_DIR"
        [ "$CLEAN_ONLY" -eq 1 ] && exit 0
    fi

    if ! command -v docker >/dev/null 2>&1; then
        echo "[error] 'docker' command not found. Please install Docker first." >&2
        exit 1
    fi

    local tex_count
    tex_count=$(find "$LATEX_DIR" -type f -name '*.tex' | wc -l | tr -d '[:space:]')
    if [ "$tex_count" -eq 0 ] && [ "$REBUILD" -eq 0 ]; then
        echo "[warn] No .tex files found in latex/. Add a .tex file (e.g., latex/my-resume.tex) and re-run."
        exit 0
    fi

    ensure_docker_image

    if [ "$tex_count" -eq 0 ]; then
        echo "[warn] Image built, but no .tex files found in latex/."
        exit 0
    fi

    run_compiler_container
    local elapsed=$(( $(date +%s) - start_ts ))
    echo "[done] Completed in ${elapsed}s"
}

main "$@"
