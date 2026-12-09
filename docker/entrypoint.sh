#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_DIR="${WORKSPACE_DIR:-/workspace}"
LATEX_DIR="${WORKSPACE_DIR}/latex"
ASSETS_DIR="${WORKSPACE_DIR}/assets"
ARTIFACTS_DIR="${WORKSPACE_DIR}/artifacts"
OUTPUT_DIR="${WORKSPACE_DIR}/output"

TARGET=""
REQUESTED_ENGINE="auto"

declare -a CANDIDATE_FILES=()
COMPILED_COUNT=0
SKIPPED_COUNT=0
FAILED_COUNT=0

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            --target)
                [ $# -lt 2 ] && { echo "[error] Missing value for --target" >&2; exit 1; }
                TARGET="$2"
                shift 2
                ;;
            --engine)
                [ $# -lt 2 ] && { echo "[error] Missing value for --engine" >&2; exit 1; }
                REQUESTED_ENGINE="$2"
                shift 2
                ;;
            *)
                if [ -z "$TARGET" ]; then
                    TARGET="$1"
                else
                    REQUESTED_ENGINE="$1"
                fi
                shift
                ;;
        esac
    done
}

normalize_target() {
    [ -z "$TARGET" ] && return 0

    TARGET="${TARGET//\\//}"
    TARGET="${TARGET#./}"
    TARGET="${TARGET#/}"
    TARGET="${TARGET#latex/}"

    if [[ "$TARGET" != *.tex ]] && [ ! -f "$LATEX_DIR/$TARGET" ]; then
        TARGET="${TARGET}.tex"
    fi
}

refresh_custom_fonts() {
    if command -v fc-cache >/dev/null 2>&1 && [ -d "$ASSETS_DIR" ] && find "$ASSETS_DIR" -maxdepth 3 -type f \( -iname '*.ttf' -o -iname '*.otf' \) 2>/dev/null | grep -q .; then
        mkdir -p "$FONTCONFIG_CACHE"
        fc-cache -f "$ASSETS_DIR" >/dev/null 2>&1 || true
    fi
}

find_target_files() {
    if [ -z "$TARGET" ]; then
        while IFS= read -r -d '' file; do
            CANDIDATE_FILES+=("$file")
        done < <(find "$LATEX_DIR" -type f -name '*.tex' -print0 | LC_ALL=C sort -z)
        return 0
    fi

    if [ -f "$LATEX_DIR/$TARGET" ]; then
        CANDIDATE_FILES+=("$LATEX_DIR/$TARGET")
        return 0
    fi

    if [[ "$TARGET" != */* ]]; then
        while IFS= read -r -d '' match; do
            CANDIDATE_FILES+=("$match")
        done < <(find "$LATEX_DIR" -type f -name "$TARGET" -print0 | LC_ALL=C sort -z)

        if [ "${#CANDIDATE_FILES[@]}" -gt 1 ]; then
            echo "[error] Multiple files named '$TARGET' exist in latex/:" >&2
            for match in "${CANDIDATE_FILES[@]}"; do
                echo "        - ${match#$LATEX_DIR/}" >&2
            done
            echo "        Pass the relative path under latex/ to disambiguate." >&2
            exit 1
        fi
    fi

    if [ "${#CANDIDATE_FILES[@]}" -eq 0 ]; then
        echo "[error] Target '$TARGET' not found in latex/." >&2
        exit 1
    fi
}

resolve_engine() {
    local tex_file="$1"
    if [ "$REQUESTED_ENGINE" != "auto" ]; then
        echo "$REQUESTED_ENGINE"
        return 0
    fi

    local magic
    magic=$(head -n 20 "$tex_file" \
        | sed -n 's/^[[:space:]]*%[[:space:]]*![[:space:]]*TEX[[:space:]]\+\(TS-\)\?program[[:space:]]*=[[:space:]]*\([A-Za-z0-9_-]\+\).*/\2/ip' \
        | head -n 1 \
        | tr '[:upper:]' '[:lower:]')

    case "$magic" in
        pdflatex|xelatex|lualatex) echo "$magic" ;;
        *) echo "pdflatex" ;;
    esac
}

prepare_artifact_subdirs() {
    local src_dir="$1"
    local doc_artifacts_dir="$2"

    mkdir -p "$doc_artifacts_dir"
    while IFS= read -r subdir; do
        [ -n "$subdir" ] && mkdir -p "$doc_artifacts_dir/$subdir"
    done < <(find "$src_dir" -mindepth 1 -type d -printf '%P\n' 2>/dev/null || true)
}

compile_document() {
    local tex_file="$1"
    local rel_path="${tex_file#$LATEX_DIR/}"

    # Only compile root documents containing \documentclass; skip partial \input fragments
    if ! grep -Eq '^[[:space:]]*\\documentclass([[:space:]]*\[|[[:space:]]*\{)' "$tex_file"; then
        echo "[skip]  $rel_path (partial file; no \\documentclass)"
        SKIPPED_COUNT=$((SKIPPED_COUNT + 1))
        return 0
    fi

    local engine
    engine="$(resolve_engine "$tex_file")"

    local engine_flag
    case "$engine" in
        pdflatex) engine_flag="-pdf" ;;
        xelatex)  engine_flag="-xelatex" ;;
        lualatex)
            if ! command -v lualatex >/dev/null 2>&1; then
                echo "[fail]  $rel_path: 'lualatex' is not installed in this image." >&2
                echo "        Uncomment 'luatex' in docker/packages.txt and run with --rebuild / -Rebuild." >&2
                FAILED_COUNT=$((FAILED_COUNT + 1))
                return 0
            fi
            engine_flag="-lualatex"
            ;;
        *)
            echo "[fail]  $rel_path: unsupported engine '$engine'." >&2
            FAILED_COUNT=$((FAILED_COUNT + 1))
            return 0
            ;;
    esac

    local src_dir tex_base stem rel_no_ext rel_dir
    src_dir="$(dirname "$tex_file")"
    tex_base="$(basename "$tex_file")"
    stem="${tex_base%.tex}"
    rel_no_ext="${rel_path%.tex}"
    rel_dir="$(dirname "$rel_path")"

    local doc_artifacts_dir="$ARTIFACTS_DIR/$rel_no_ext"
    local doc_out_dir="$OUTPUT_DIR"
    [ "$rel_dir" != "." ] && doc_out_dir="$OUTPUT_DIR/$rel_dir"
    local target_pdf="$doc_out_dir/${stem}.pdf"

    mkdir -p "$doc_out_dir"
    prepare_artifact_subdirs "$src_dir" "$doc_artifacts_dir"

    echo "[build] $rel_path (engine: $engine)"

    if (
        cd "$src_dir"
        TEXINPUTS="${src_dir}//:${TEXINPUTS}" \
        BIBINPUTS="${src_dir}//:${BIBINPUTS}" \
        BSTINPUTS="${src_dir}//:${BSTINPUTS}" \
        latexmk \
            "$engine_flag" \
            -interaction=nonstopmode \
            -halt-on-error \
            -file-line-error \
            -outdir="$doc_artifacts_dir" \
            "$tex_base" \
            > "$doc_artifacts_dir/${stem}.stdout.log" 2>&1
    ); then
        local built_pdf="$doc_artifacts_dir/${stem}.pdf"
        if [ -f "$built_pdf" ]; then
            cp -f "$built_pdf" "$target_pdf"
            local pdf_size
            pdf_size=$(du -h "$target_pdf" | cut -f1)
            echo "[ok]    $rel_path -> output/${rel_no_ext}.pdf (${pdf_size})"
            COMPILED_COUNT=$((COMPILED_COUNT + 1))
        else
            echo "[fail]  $rel_path: latexmk succeeded but PDF is missing." >&2
            FAILED_COUNT=$((FAILED_COUNT + 1))
        fi
    else
        echo "[fail]  $rel_path: compilation failed. Recent log output:" >&2
        if [ -f "$doc_artifacts_dir/${stem}.log" ]; then
            tail -n 35 "$doc_artifacts_dir/${stem}.log" >&2
        elif [ -f "$doc_artifacts_dir/${stem}.stdout.log" ]; then
            tail -n 35 "$doc_artifacts_dir/${stem}.stdout.log" >&2
        fi
        FAILED_COUNT=$((FAILED_COUNT + 1))
    fi
}

compile_all_documents() {
    local total="${#CANDIDATE_FILES[@]}"

    # Fast path for a single document: stream directly without subshell overhead
    if [ "$total" -eq 1 ]; then
        compile_document "${CANDIDATE_FILES[0]}"
        return 0
    fi

    local max_jobs="${COMPILE_JOBS:-$(nproc 2>/dev/null || echo 2)}"
    [ "$max_jobs" -lt 1 ] && max_jobs=1

    local job_dir
    job_dir="$(mktemp -d /tmp/compile-jobs.XXXXXX)"

    local -a pids=()
    local i=0
    for tex_file in "${CANDIDATE_FILES[@]}"; do
        while [ "${#pids[@]}" -ge "$max_jobs" ]; do
            wait "${pids[0]}" || true
            pids=("${pids[@]:1}")
        done

        (
            COMPILED_COUNT=0
            SKIPPED_COUNT=0
            FAILED_COUNT=0
            compile_document "$tex_file" >"$job_dir/$i.out" 2>&1
            printf '%s %s %s\n' "$COMPILED_COUNT" "$SKIPPED_COUNT" "$FAILED_COUNT" >"$job_dir/$i.counts"
        ) &
        pids+=("$!")
        i=$((i + 1))
    done

    for pid in "${pids[@]}"; do
        wait "$pid" || true
    done

    local j=0
    while [ "$j" -lt "$total" ]; do
        [ -f "$job_dir/$j.out" ] && cat "$job_dir/$j.out"
        if [ -f "$job_dir/$j.counts" ]; then
            read -r c s f <"$job_dir/$j.counts"
            COMPILED_COUNT=$((COMPILED_COUNT + c))
            SKIPPED_COUNT=$((SKIPPED_COUNT + s))
            FAILED_COUNT=$((FAILED_COUNT + f))
        else
            FAILED_COUNT=$((FAILED_COUNT + 1))
        fi
        j=$((j + 1))
    done

    rm -rf "$job_dir"
}

main() {
    parse_args "$@"
    normalize_target

    mkdir -p "$ARTIFACTS_DIR" "$OUTPUT_DIR"

    export TEXINPUTS="${ASSETS_DIR}//:${LATEX_DIR}//:"
    export BIBINPUTS="${ASSETS_DIR}//:${LATEX_DIR}//:"
    export BSTINPUTS="${ASSETS_DIR}//:${LATEX_DIR}//:"
    export OSFONTDIR="${ASSETS_DIR}//"
    export FONTCONFIG_CACHE="/tmp/fontconfig"

    refresh_custom_fonts
    find_target_files

    if [ "${#CANDIDATE_FILES[@]}" -eq 0 ]; then
        echo "[warn]  No .tex files found in latex/."
        exit 0
    fi

    compile_all_documents

    echo ""
    echo "Summary: compiled=${COMPILED_COUNT}, skipped=${SKIPPED_COUNT}, failed=${FAILED_COUNT}"

    if [ "$FAILED_COUNT" -gt 0 ]; then
        exit 1
    fi

    if [ "$COMPILED_COUNT" -eq 0 ]; then
        echo "[error] No root LaTeX documents (with \\documentclass) were found in latex/." >&2
        exit 1
    fi
}

main "$@"
