#!/usr/bin/env bash
# ============================================================================
#  Lynds Corp Build System — build.sh
#  Build system automatizado para proyectos C y C++
# ----------------------------------------------------------------------------
#  MIT License
#  Copyright (c) 2026 David Baña Szymaniak
#
#  Permission is hereby granted, free of charge, to any person obtaining a copy
#  of this software and associated documentation files (the "Software"), to deal
#  in the Software without restriction, including without limitation the rights
#  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
#  copies of the Software, and to permit persons to whom the Software is
#  furnished to do so, subject to the following conditions:
#
#  The above copyright notice and this permission notice shall be included in
#  all copies or substantial portions of the Software.
#
#  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
#  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
#  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
#  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
#  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
#  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
#  SOFTWARE.
# ============================================================================

set -euo pipefail

# ============================================================================
#  Configuración global
# ============================================================================
SCRIPT_NAME="$(basename "$0")"
PROJECT_DIR="$(pwd)"

DEFAULT_BUILD_DIR="build"
DEFAULT_BUILD_DIR_REL="build-release"
DEFAULT_BUILD_DIR_SAN="build-san"
DEFAULT_CXX_STANDARD="c++17"
DEFAULT_C_STANDARD="c11"
CPU_CORES_DIVISION=2

# Colores
LC="\e[38;5;46m"        # Lynds Corp verde
NJ="\e[38;5;27m"        # Ninja azul
ERR="\e[91m"
WARN="\e[93m"
DIM="\e[2m"
BOLD="\e[1m"
NC="\e[0m"

# ============================================================================
#  Helpers de logging
# ============================================================================
log()   { echo -e "${LC}[Lynds Corp]${NC} $*"; }
info()  { echo -e "${NJ}[INFO]${NC} $*"; }
warn()  { echo -e "${WARN}[AVISO]${NC} $*" >&2; }
error() { echo -e "${ERR}[ERROR]${NC} $*" >&2; }

# ============================================================================
#  Detección de gestor de paquetes
# ============================================================================
detect_pkg_manager() {
    local pm
    for pm in apt dnf pacman brew apk zypper; do
        if command -v "$pm" >/dev/null 2>&1; then
            echo "$pm"
            return 0
        fi
    done
    echo "unknown"
}

pkg_install_hint() {
    local pkg="$1"
    local pm; pm="$(detect_pkg_manager)"
    case "$pm" in
        apt)    echo "    sudo apt install $pkg" ;;
        dnf)    echo "    sudo dnf install $pkg" ;;
        pacman) echo "    sudo pacman -S $pkg" ;;
        brew)   echo "    brew install $pkg" ;;
        apk)    echo "    sudo apk add $pkg" ;;
        zypper) echo "    sudo zypper install $pkg" ;;
        *)      echo "    Instala '$pkg' con el gestor de paquetes de tu sistema." ;;
    esac
}

require_tool() {
    local tool="$1" pkg="${2:-$1}"
    if ! command -v "$tool" >/dev/null 2>&1; then
        error "Herramienta requerida no encontrada: '$tool'"
        echo -e "${DIM}  Instalación sugerida ($(detect_pkg_manager)):${NC}"
        pkg_install_hint "$pkg"
        exit 1
    fi
}

# ============================================================================
#  Ayuda
# ============================================================================
show_help() {
    cat <<EOF
${LC}${BOLD}Lynds Corp Build System${NC} — build system automatizado para C y C++

${NJ}${BOLD}USO:${NC}
  $SCRIPT_NAME [MODO]

${NJ}${BOLD}MODOS:${NC}
  ${BOLD}(sin argumentos)${NC}  Compilación normal (Debug)      → $DEFAULT_BUILD_DIR/
  ${BOLD}build${NC}             Igual que sin argumentos
  ${BOLD}release${NC}           Compilación optimizada (-O2)    → $DEFAULT_BUILD_DIR_REL/
  ${BOLD}sanitize${NC}          Con ASan + UBSan                → $DEFAULT_BUILD_DIR_SAN/
  ${BOLD}re${NC}                clean + build
  ${BOLD}rerelease${NC}         clean + release
  ${BOLD}resanitize${NC}        clean + sanitize
  ${BOLD}clean${NC}             Elimina todos los directorios de build
  ${BOLD}deps${NC}              Comprueba herramientas instaladas
  ${BOLD}help${NC}              Muestra esta ayuda

${NJ}${BOLD}VARIABLES EN .lmake${NC} (archivo bash, se sourcea)
  ${BOLD}COMPILER${NC}         gcc, g++, clang, clang++, ninja, make, o "g++ -O2"
  ${BOLD}OUTPUT_FILENAME${NC}  Nombre del ejecutable de salida
  ${BOLD}BUILD_DIR${NC}        Directorio de build normal    (defecto: $DEFAULT_BUILD_DIR)
  ${BOLD}BUILD_DIR_REL${NC}    Directorio de build release   (defecto: $DEFAULT_BUILD_DIR_REL)
  ${BOLD}BUILD_DIR_SAN${NC}    Directorio de build sanitize  (defecto: $DEFAULT_BUILD_DIR_SAN)
  ${BOLD}CXXFLAGS${NC}         Flags extra para C++
  ${BOLD}CFLAGS${NC}           Flags extra para C
  ${BOLD}LDFLAGS${NC}          Flags extra de enlazado
  ${BOLD}CPU_CORES${NC}        Nº de procesos a usar
  ${BOLD}CXX_STANDARD${NC}     Estándar de C++ (defecto: $DEFAULT_CXX_STANDARD)
  ${BOLD}C_STANDARD${NC}       Estándar de C   (defecto: $DEFAULT_C_STANDARD)

${NJ}${BOLD}CONDICIONALES EN .lmake${NC}
  La variable ${BOLD}\${MODE}${NC} contiene el modo actual (build/release/sanitize).
  Puedes usar bash normal:

    if [ "\$MODE" = "release" ]; then
        COMPILER="g++ -O3 -march=native"
    elif [ "\$MODE" = "sanitize" ]; then
        COMPILER="g++ -g -O1"
    else
        COMPILER="g++"
    fi

${NJ}${BOLD}NOTAS:${NC}
  - El script crea automáticamente un CMakeLists.txt si usas ninja/make y no existe.
  - Detecta el lenguaje (C/C++) según las extensiones en src/.
  - Detecta COMPILER y OUTPUT_FILENAME si no están definidos.

EOF
}

# ============================================================================
#  Comando: deps
# ============================================================================
cmd_deps() {
    log "Comprobando herramientas instaladas..."
    echo ""
    local missing=0
    for tool in gcc g++ clang clang++ cmake ninja make cc c++; do
        if command -v "$tool" >/dev/null 2>&1; then
            printf "  ${LC}✔${NC} %-10s ${DIM}%s${NC}\n" "$tool" "$(command -v "$tool")"
        else
            printf "  ${WARN}✘${NC} %-10s ${DIM}no encontrado${NC}\n" "$tool"
            missing=1
        fi
    done
    echo ""
    if [ "$missing" = 1 ]; then
        warn "Algunas herramientas no están instaladas. Instálalas con tu gestor de paquetes."
    else
        log "Todas las herramientas comunes están disponibles."
    fi
}

# ============================================================================
#  Generador de CMakeLists.txt
# ============================================================================
generate_cmakelists() {
    local cmakelists="$PROJECT_DIR/CMakeLists.txt"
    if [ -f "$cmakelists" ]; then
        return 0
    fi

    local src_dir="$PROJECT_DIR/src"
    local has_c=false has_cpp=false

    if find "$src_dir" -type f \( -name '*.cpp' -o -name '*.cc' -o -name '*.cxx' \) 2>/dev/null | grep -q .; then
        has_cpp=true
    fi
    if find "$src_dir" -type f -name '*.c' 2>/dev/null | grep -q .; then
        has_c=true
    fi

    if ! $has_c && ! $has_cpp; then
        error "No se encontraron fuentes (.c, .cpp, .cc, .cxx) en '$src_dir'."
        exit 1
    fi

    local langs=""
    $has_cpp && langs="CXX"
    if $has_c; then
        langs="${langs:+$langs }C"
    fi

    local target_name="${OUTPUT_FILENAME:-$(basename "$PROJECT_DIR")}"
    if [[ ! "$target_name" =~ ^[a-zA-Z_][a-zA-Z0-9_.-]*$ ]]; then
        target_name="$(printf '%s' "$target_name" | tr -c 'a-zA-Z0-9_.-' '_')"
    fi

    {
        echo "# CMakeLists.txt generado automáticamente por $SCRIPT_NAME"
        echo "# Edita este archivo o borra para regenerarlo."
        echo "cmake_minimum_required(VERSION 3.15)"
        echo "project($target_name LANGUAGES $langs)"
        echo ""
        echo "set(CMAKE_CXX_STANDARD ${CXX_STANDARD#c++})"
        echo "set(CMAKE_CXX_STANDARD_REQUIRED ON)"
        echo "set(CMAKE_C_STANDARD ${C_STANDARD#c})"
        echo "set(CMAKE_C_STANDARD_REQUIRED ON)"
        echo "set(CMAKE_EXPORT_COMPILE_COMMANDS ON)"
        echo ""
        echo "file(GLOB_RECURSE SOURCES CONFIGURE_DEPENDS"
        if $has_cpp; then
            echo "    \"\${CMAKE_CURRENT_SOURCE_DIR}/src/*.cpp\""
            echo "    \"\${CMAKE_CURRENT_SOURCE_DIR}/src/*.cc\""
            echo "    \"\${CMAKE_CURRENT_SOURCE_DIR}/src/*.cxx\""
        fi
        if $has_c; then
            echo "    \"\${CMAKE_CURRENT_SOURCE_DIR}/src/*.c\""
        fi
        echo ")"
        echo ""
        echo "add_executable($target_name \${SOURCES})"
        echo "target_include_directories($target_name PRIVATE \"\${CMAKE_CURRENT_SOURCE_DIR}/src\")"
        if [ -d "$PROJECT_DIR/include" ]; then
            echo "target_include_directories($target_name PRIVATE \"\${CMAKE_CURRENT_SOURCE_DIR}/include\")"
        fi
    } > "$cmakelists"

    log "CMakeLists.txt generado automáticamente."
}

# ============================================================================
#  Main
# ============================================================================
MODE_RAW="${1:-build}"
MODE=""
NEED_CLEAN=false

case "$MODE_RAW" in
    -h|--help|help) show_help; exit 0 ;;
    deps)           cmd_deps; exit 0 ;;
    re)             MODE=build;    NEED_CLEAN=true ;;
    rerelease)      MODE=release;  NEED_CLEAN=true ;;
    resanitize)     MODE=sanitize; NEED_CLEAN=true ;;
    build|release|sanitize|clean)
                    MODE="$MODE_RAW" ;;
    *)
        error "Modo desconocido: '$MODE_RAW'"
        echo "  Usa '$SCRIPT_NAME help' para ver los modos disponibles."
        exit 1
        ;;
esac

# Para 'clean', sourceamos con MODE=build para obtener los BUILD_DIR por defecto
MODE_FOR_SOURCE="$MODE"
if [ "$MODE" = "clean" ]; then
    MODE_FOR_SOURCE=build
fi

export MODE="$MODE_FOR_SOURCE"

# ============================================================================
#  Cargar .lmake
# ============================================================================
CENV_LOADED=false
if [ -f "$PROJECT_DIR/.lmake" ]; then
    log "Cargando configuración desde .lmake (MODE=$MODE_FOR_SOURCE)..."
    set -a
    # shellcheck disable=SC1091
    . "$PROJECT_DIR/.lmake"
    set +a
    CENV_LOADED=true
else
    warn "No se encontró .lmake en $PROJECT_DIR — usando autodetección."
fi

# ============================================================================
#  Defaults
# ============================================================================
BUILD_DIR="${BUILD_DIR:-$DEFAULT_BUILD_DIR}"
BUILD_DIR_REL="${BUILD_DIR_REL:-$DEFAULT_BUILD_DIR_REL}"
BUILD_DIR_SAN="${BUILD_DIR_SAN:-$DEFAULT_BUILD_DIR_SAN}"
CXX_STANDARD="${CXX_STANDARD:-$DEFAULT_CXX_STANDARD}"
C_STANDARD="${C_STANDARD:-$DEFAULT_C_STANDARD}"

# ============================================================================
#  Comando: clean
# ============================================================================
if [ "$MODE_RAW" = "clean" ]; then
    log "Limpiando: ${NJ}$BUILD_DIR${NC}, ${NJ}$BUILD_DIR_REL${NC}, ${NJ}$BUILD_DIR_SAN${NC}"
    rm -rf "$BUILD_DIR" "$BUILD_DIR_REL" "$BUILD_DIR_SAN"
    log "✔ Limpieza completa."
    exit 0
fi

# ============================================================================
#  Autodetección de COMPILER
# ============================================================================
if [ -z "${COMPILER:-}" ]; then
    SRC_DIR_PROBE="$PROJECT_DIR/src"
    if find "$SRC_DIR_PROBE" -type f \( -name '*.cpp' -o -name '*.cc' -o -name '*.cxx' \) 2>/dev/null | grep -q .; then
        COMPILER="g++"
    elif find "$SRC_DIR_PROBE" -type f -name '*.c' 2>/dev/null | grep -q .; then
        COMPILER="gcc"
    else
        error "No se encontraron fuentes y COMPILER no está definido en .lmake."
        exit 1
    fi
    info "COMPILER auto-detectado: $COMPILER"
fi

# ============================================================================
#  Autodetección de OUTPUT_FILENAME
# ============================================================================
if [ -z "${OUTPUT_FILENAME:-}" ]; then
    OUTPUT_FILENAME="$(basename "$PROJECT_DIR")"
    info "OUTPUT_FILENAME auto-detectado: $OUTPUT_FILENAME"
fi

# ============================================================================
#  Clean para re/rerelease/resanitize
# ============================================================================
if $NEED_CLEAN; then
    case "$MODE" in
        build)    log "Limpiando ${NJ}$BUILD_DIR${NC}...";     rm -rf "$BUILD_DIR" ;;
        release)  log "Limpiando ${NJ}$BUILD_DIR_REL${NC}..."; rm -rf "$BUILD_DIR_REL" ;;
        sanitize) log "Limpiando ${NJ}$BUILD_DIR_SAN${NC}..."; rm -rf "$BUILD_DIR_SAN" ;;
    esac
fi

# ============================================================================
#  Flags por modo
# ============================================================================
SAN_FLAGS="-fsanitize=address,undefined -fno-omit-frame-pointer -g"

case "$MODE" in
    build)
        ACTIVE_BUILD_DIR="$BUILD_DIR"
        EXTRA_FLAGS=""
        CMAKE_BUILD_TYPE="Debug"
        ;;
    release)
        ACTIVE_BUILD_DIR="$BUILD_DIR_REL"
        EXTRA_FLAGS="-O2 -DNDEBUG"
        CMAKE_BUILD_TYPE="Release"
        ;;
    sanitize)
        ACTIVE_BUILD_DIR="$BUILD_DIR_SAN"
        EXTRA_FLAGS="$SAN_FLAGS"
        CMAKE_BUILD_TYPE="Debug"
        ;;
esac

log "Modo: ${BOLD}$MODE${NC}  →  ${BOLD}$ACTIVE_BUILD_DIR${NC}"
log "Compilador: ${BOLD}$COMPILER${NC}"

# ============================================================================
#  Cores
# ============================================================================
TOTAL_PROC="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)"
if [ -z "${CPU_CORES:-}" ]; then
    CPU_CORES=$((TOTAL_PROC / CPU_CORES_DIVISION))
elif [ "$CPU_CORES" -gt "$TOTAL_PROC" ]; then
    CPU_CORES="$TOTAL_PROC"
elif [ "$CPU_CORES" -le 0 ]; then
    CPU_CORES=1
fi
[ "$CPU_CORES" -lt 1 ] && CPU_CORES=1
log "Usando ${BOLD}$CPU_CORES${NC} procesadores (de $TOTAL_PROC)."

# ============================================================================
#  Dispatch por COMPILER
# ============================================================================
REALCOMP="${COMPILER%% *}"

case "$REALCOMP" in
    ninja)
        require_tool ninja
        require_tool cmake
        [ ! -d "$PROJECT_DIR/src" ] && { error "No existe '$PROJECT_DIR/src'."; exit 1; }
        generate_cmakelists
        mkdir -p "$ACTIVE_BUILD_DIR"

        CMAKE_ARGS=(-DCMAKE_BUILD_TYPE="$CMAKE_BUILD_TYPE")
        if [ "$MODE" = "sanitize" ]; then
            CMAKE_ARGS+=(-DCMAKE_C_FLAGS_DEBUG="$SAN_FLAGS")
            CMAKE_ARGS+=(-DCMAKE_CXX_FLAGS_DEBUG="$SAN_FLAGS")
            CMAKE_ARGS+=(-DCMAKE_EXE_LINKER_FLAGS="$SAN_FLAGS")
        fi
        if [ ! -f "$ACTIVE_BUILD_DIR/CMakeCache.txt" ]; then
            log "Configurando CMake (Ninja)..."
            cmake -S "$PROJECT_DIR" -B "$ACTIVE_BUILD_DIR" -G Ninja "${CMAKE_ARGS[@]}"
        fi
        log "Compilando con ninja..."
        ninja -C "$ACTIVE_BUILD_DIR" -j "$CPU_CORES"
        ;;

    make)
        require_tool make
        require_tool cmake
        [ ! -d "$PROJECT_DIR/src" ] && { error "No existe '$PROJECT_DIR/src'."; exit 1; }
        generate_cmakelists
        mkdir -p "$ACTIVE_BUILD_DIR"

        CMAKE_ARGS=(-DCMAKE_BUILD_TYPE="$CMAKE_BUILD_TYPE")
        if [ "$MODE" = "sanitize" ]; then
            CMAKE_ARGS+=(-DCMAKE_C_FLAGS_DEBUG="$SAN_FLAGS")
            CMAKE_ARGS+=(-DCMAKE_CXX_FLAGS_DEBUG="$SAN_FLAGS")
            CMAKE_ARGS+=(-DCMAKE_EXE_LINKER_FLAGS="$SAN_FLAGS")
        fi
        if [ ! -f "$ACTIVE_BUILD_DIR/CMakeCache.txt" ]; then
            log "Configurando CMake (Make)..."
            cmake -S "$PROJECT_DIR" -B "$ACTIVE_BUILD_DIR" "${CMAKE_ARGS[@]}"
        fi
        log "Compilando con make..."
        make -C "$ACTIVE_BUILD_DIR" -j "$CPU_CORES"
        ;;

    *)
        # ---- Modo compilador directo ----
        if ! command -v "$REALCOMP" >/dev/null 2>&1; then
            error "El compilador '$REALCOMP' no está en PATH."
            pkg_install_hint "$REALCOMP"
            exit 1
        fi

        SRC_DIR="$PROJECT_DIR/src"
        [ ! -d "$SRC_DIR" ] && { error "No existe el directorio '$SRC_DIR'."; exit 1; }
        mkdir -p "$ACTIVE_BUILD_DIR"

        # Detectar lenguaje del compilador (contiene "++" → C++)
        if [[ "$REALCOMP" == *++* ]]; then
            COMPILER_LANG="CXX"
            STD_FLAG="-std=$CXX_STANDARD"
            WARN_FLAGS="-Wall -Wextra -Wpedantic -Wshadow"
            USER_FLAGS="${CXXFLAGS:-}"
            if find "$SRC_DIR" -type f \( -name '*.cpp' -o -name '*.cc' -o -name '*.cxx' \) | grep -q .; then
                :
            elif find "$SRC_DIR" -type f -name '*.c' | grep -q .; then
                warn "Proyecto solo en C pero COMPILER='$REALCOMP'. Compilando .c con el compilador C++."
            fi
        else
            COMPILER_LANG="C"
            STD_FLAG="-std=$C_STANDARD"
            WARN_FLAGS="-Wall -Wextra -Wpedantic"
            USER_FLAGS="${CFLAGS:-}"
            if find "$SRC_DIR" -type f \( -name '*.cpp' -o -name '*.cc' -o -name '*.cxx' \) | grep -q .; then
                error "El compilador '$REALCOMP' no es de C++. Usa 'g++' o 'clang++'."
                exit 1
            fi
        fi

        # Recoger fuentes
        ALL_SRC=()
        if [ "$COMPILER_LANG" = "CXX" ]; then
            while IFS= read -r -d '' f; do ALL_SRC+=("$f"); done < <(
                find "$SRC_DIR" -type f \( -name '*.cpp' -o -name '*.cc' -o -name '*.cxx' -o -name '*.c' \) -print0
            )
        else
            while IFS= read -r -d '' f; do ALL_SRC+=("$f"); done < <(
                find "$SRC_DIR" -type f -name '*.c' -print0
            )
        fi

        if [ "${#ALL_SRC[@]}" -eq 0 ]; then
            error "No se encontraron fuentes en '$SRC_DIR'."
            exit 1
        fi

        INCLUDE_FLAGS="-I$SRC_DIR"
        [ -d "$PROJECT_DIR/include" ] && INCLUDE_FLAGS="$INCLUDE_FLAGS -I$PROJECT_DIR/include"

        # Determinar qué hay que recompilar (incremental por mtime)
        ALL_OBJ=()
        NEED_SRC=()
        NEED_OBJ=()
        for f in "${ALL_SRC[@]}"; do
            rel="${f#"$SRC_DIR"/}"
            rel="${rel//\//_}"
            obj="$ACTIVE_BUILD_DIR/${rel%.*}.o"
            ALL_OBJ+=("$obj")
            if [ ! -f "$obj" ] || [ "$f" -nt "$obj" ]; then
                NEED_SRC+=("$f")
                NEED_OBJ+=("$obj")
            fi
        done

        if [ "${#NEED_SRC[@]}" -eq 0 ]; then
            info "Todo está actualizado. Saltando compilación."
        else
            log "Compilando ${#NEED_SRC[@]}/${#ALL_SRC[@]} fuentes con $CPU_CORES procesadores..."

            PIDS=()
            FAILED=0
            for i in "${!NEED_SRC[@]}"; do
                f="${NEED_SRC[$i]}"
                o="${NEED_OBJ[$i]}"
                # shellcheck disable=SC2086
                "$REALCOMP" $STD_FLAG $WARN_FLAGS $INCLUDE_FLAGS $USER_FLAGS $EXTRA_FLAGS \
                    -c "$f" -o "$o" &
                PIDS+=("$!")

                if [ "${#PIDS[@]}" -ge "$CPU_CORES" ]; then
                    if ! wait "${PIDS[0]}"; then FAILED=1; fi
                    PIDS=("${PIDS[@]:1}")
                fi
                [ "$FAILED" = 1 ] && break
            done
            for pid in "${PIDS[@]}"; do
                if ! wait "$pid"; then FAILED=1; fi
            done

            if [ "$FAILED" = 1 ]; then
                error "La compilación falló."
                exit 1
            fi
        fi

        # Linking incremental
        BIN_PATH="$PROJECT_DIR/$OUTPUT_FILENAME"
        NEEDS_LINK=false
        if [ ! -f "$BIN_PATH" ]; then
            NEEDS_LINK=true
        else
            for obj in "${ALL_OBJ[@]}"; do
                if [ "$obj" -nt "$BIN_PATH" ]; then
                    NEEDS_LINK=true
                    break
                fi
            done
        fi

        if $NEEDS_LINK; then
            log "Enlazando → ${NJ}$BIN_PATH${NC}"
            # shellcheck disable=SC2086
            "$REALCOMP" "${ALL_OBJ[@]}" -o "$BIN_PATH" \
                ${LDFLAGS:-} $EXTRA_FLAGS
        else
            info "Binario actualizado. Saltando enlazado."
        fi
        ;;
esac

# ============================================================================
#  Copiar binario a PROJECT_DIR si es CMake (ninja/make)
# ============================================================================
if [[ "$REALCOMP" == "ninja" || "$REALCOMP" == "make" ]]; then
    target_name="${OUTPUT_FILENAME:-$(basename "$PROJECT_DIR")}"
    if [[ ! "$target_name" =~ ^[a-zA-Z_][a-zA-Z0-9_.-]*$ ]]; then
        target_name="$(printf '%s' "$target_name" | tr -c 'a-zA-Z0-9_.-' '_')"
    fi
    if [ -f "$ACTIVE_BUILD_DIR/$target_name" ] && [ "$OUTPUT_FILENAME" != "$target_name" ]; then
        cp "$ACTIVE_BUILD_DIR/$target_name" "$PROJECT_DIR/$OUTPUT_FILENAME" 2>/dev/null || true
    elif [ -f "$ACTIVE_BUILD_DIR/$target_name" ] && [ ! -f "$PROJECT_DIR/$OUTPUT_FILENAME" ]; then
        cp "$ACTIVE_BUILD_DIR/$target_name" "$PROJECT_DIR/$OUTPUT_FILENAME" 2>/dev/null || true
    fi
fi

# ============================================================================
#  Mensaje final
# ============================================================================
echo ""
log "✔ Build completo."
if [ -f "$PROJECT_DIR/$OUTPUT_FILENAME" ]; then
    info "Ejecutable: ${BOLD}$PROJECT_DIR/$OUTPUT_FILENAME${NC}"
fi
