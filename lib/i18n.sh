#!/usr/bin/env bash
# ==============================================================================
# lib/i18n.sh — GNU gettext localization with graceful English fallback
# Part of Advance Universal System Update Manager
# ==============================================================================

_I18N_DOMAIN="advance"
_I18N_ENABLED=false
_I18N_OVERRIDE_LANG=""
_I18N_NON_C_LOCALE=""
_I18N_EFFECTIVE_LANG="en"
_I18N_MAP_LOADED=false
_I18N_LOADED_MO=""
declare -gA _I18N_MAP=()

_i18n_clear_map() {
    _I18N_MAP=()
    _I18N_MAP_LOADED=false
    _I18N_LOADED_MO=""
}

i18n_resolve_locale_dir() {
    local domain="${1:-$_I18N_DOMAIN}"
    TEXTDOMAIN="$domain"
    local candidate=""
    if [[ -n "${ADVANCE_LOCALE_DIR:-}" && -d "$ADVANCE_LOCALE_DIR" ]]; then
        candidate="$ADVANCE_LOCALE_DIR"
    elif [[ -n "${SOURCE_DIR:-}" && -d "$SOURCE_DIR/locale" ]]; then
        candidate="$SOURCE_DIR/locale"
    elif [[ -n "${ADVANCE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/advance}" && -d "${ADVANCE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/advance}/locale" ]]; then
        candidate="${ADVANCE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/advance}/locale"
    elif [[ -d "/usr/share/locale" ]]; then
        candidate="/usr/share/locale"
    fi
    TEXTDOMAINDIR="$candidate"
    export TEXTDOMAIN TEXTDOMAINDIR
}

_i18n_find_non_c_locale() {
    local short="$1"
    local all_locales=""
    command -v locale >/dev/null 2>&1 || return 1
    all_locales=$(locale -a 2>/dev/null || true)
    [[ -z "$all_locales" ]] && return 1

    local match=""
    if [[ -n "$short" ]]; then
        match=$(printf '%s\n' "$all_locales" | grep -iE "^${short}(_[A-Za-z0-9]+)?\.utf-?8$" | head -n 1 || true)
    fi
    if [[ -z "$match" ]]; then
        match=$(printf '%s\n' "$all_locales" | grep -iE "^en_US\.utf-?8$" | head -n 1 || true)
    fi
    if [[ -z "$match" ]]; then
        match=$(printf '%s\n' "$all_locales" | grep -viE "^(C|POSIX)(\.utf-?8)?$" | grep -iE "\.utf-?8$" | head -n 1 || true)
    fi
    [[ -n "$match" ]] || return 1
    printf '%s' "$match"
}

_i18n_find_mo_file() {
    local lang="$1"
    local short="${lang%%_*}"
    [[ -n "$TEXTDOMAINDIR" ]] || return 1
    if [[ -f "$TEXTDOMAINDIR/$lang/LC_MESSAGES/${TEXTDOMAIN}.mo" ]]; then
        printf '%s' "$TEXTDOMAINDIR/$lang/LC_MESSAGES/${TEXTDOMAIN}.mo"
        return 0
    fi
    if [[ -n "$short" && -f "$TEXTDOMAINDIR/$short/LC_MESSAGES/${TEXTDOMAIN}.mo" ]]; then
        printf '%s' "$TEXTDOMAINDIR/$short/LC_MESSAGES/${TEXTDOMAIN}.mo"
        return 0
    fi
    return 1
}

_i18n_has_mo_file() {
    _i18n_find_mo_file "$1" >/dev/null
}

_i18n_build_cache_stream() {
    local mo_file="$1"
    local hdr="$2"
    msgunfmt --no-wrap "$mo_file" 2>/dev/null | awk -v hdr="$hdr" '
function unesc(s,   out, i, c, n) {
    out = ""; n = length(s)
    for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (c == "\\" && i < n) {
            i++; c = substr(s, i, 1)
            if (c == "n") out = out "\n"
            else if (c == "t") out = out "\t"
            else if (c == "r") out = out "\r"
            else if (c == "\"") out = out "\""
            else if (c == "\\") out = out "\\"
            else out = out "\\" c
        } else {
            out = out c
        }
    }
    return out
}
function sq(s) {
    gsub(/\047/, "\047\\\047\047", s)
    return "\047" s "\047"
}
function flush_entry() {
    if (has_id && has_str && id != "" && str != "" && !is_plural) {
        printf "[%s]=%s\n", sq(unesc(id)), sq(unesc(str))
    }
    id = ""; str = ""; has_id = 0; has_str = 0; is_plural = 0; state = ""
}
BEGIN {
    print hdr
    print "declare -gA _I18N_MAP=("
}
/^$/ { flush_entry(); next }
/^msgid "/ { flush_entry(); has_id = 1; state = "id"; id = substr($0, 8, length($0) - 8); next }
/^msgid_plural "/ { is_plural = 1; state = ""; next }
/^msgstr "/ { has_str = 1; state = "str"; str = substr($0, 9, length($0) - 9); next }
/^msgstr\[/ { is_plural = 1; state = ""; next }
/^"/ { s = substr($0, 2, length($0) - 2); if (state == "id") id = id s; else if (state == "str") str = str s }
END {
    flush_entry()
    print ")"
}
'
}

_i18n_load_catalog() {
    local mo_file="$1"
    local lang_key="$2"
    if [[ -n "$mo_file" && "$_I18N_MAP_LOADED" == true && "$_I18N_LOADED_MO" == "$mo_file" ]]; then
        return 0
    fi
    _i18n_clear_map

    [[ -n "$mo_file" && -f "$mo_file" && -n "$lang_key" ]] || return 1
    command -v msgunfmt >/dev/null 2>&1 || return 1
    command -v awk >/dev/null 2>&1 || return 1

    local mo_sig=""
    if command -v stat >/dev/null 2>&1; then
        mo_sig=$(stat -c '%Y_%s' "$mo_file" 2>/dev/null || true)
    fi

    local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/${TEXTDOMAIN}/i18n"
    local cache_file="${cache_dir}/${lang_key}.cache.sh"
    local expected_hdr="# i18n-cache v1|${mo_file}|${mo_sig}"

    if [[ -n "$mo_sig" && -f "$cache_file" ]]; then
        local first_line=""
        IFS= read -r first_line < "$cache_file" 2>/dev/null || true
        if [[ "$first_line" == "$expected_hdr" ]]; then
            # shellcheck source=/dev/null
            source "$cache_file" 2>/dev/null || true
            if (( ${#_I18N_MAP[@]} > 0 )); then
                _I18N_MAP_LOADED=true
                _I18N_LOADED_MO="$mo_file"
                return 0
            fi
        fi
    fi

    if [[ -n "$mo_sig" ]] && mkdir -p "$cache_dir" 2>/dev/null; then
        local tmp_file="${cache_file}.tmp.$$"
        if _i18n_build_cache_stream "$mo_file" "$expected_hdr" > "$tmp_file" 2>/dev/null; then
            mv -f "$tmp_file" "$cache_file" 2>/dev/null || rm -f "$tmp_file" 2>/dev/null
            if [[ -f "$cache_file" ]]; then
                # shellcheck source=/dev/null
                source "$cache_file" 2>/dev/null || true
                if (( ${#_I18N_MAP[@]} > 0 )); then
                    _I18N_MAP_LOADED=true
                    _I18N_LOADED_MO="$mo_file"
                    return 0
                fi
            fi
        else
            rm -f "$tmp_file" 2>/dev/null || true
        fi
    fi

    # Fallback when cache dir is not writable: load NUL-delimited pairs directly
    local k="" v=""
    while IFS= read -r -d '' k && IFS= read -r -d '' v; do
        [[ -n "$k" ]] && _I18N_MAP["$k"]="$v"
    done < <(msgunfmt --no-wrap "$mo_file" 2>/dev/null | awk '
function unesc(s,   out, i, c, n) {
    out = ""; n = length(s)
    for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (c == "\\" && i < n) {
            i++; c = substr(s, i, 1)
            if (c == "n") out = out "\n"
            else if (c == "t") out = out "\t"
            else if (c == "r") out = out "\r"
            else if (c == "\"") out = out "\""
            else if (c == "\\") out = out "\\"
            else out = out "\\" c
        } else {
            out = out c
        }
    }
    return out
}
function flush_entry() {
    if (has_id && has_str && id != "" && str != "" && !is_plural) {
        printf "%s%c%s%c", unesc(id), 0, unesc(str), 0
    }
    id = ""; str = ""; has_id = 0; has_str = 0; is_plural = 0; state = ""
}
/^$/ { flush_entry(); next }
/^msgid "/ { flush_entry(); has_id = 1; state = "id"; id = substr($0, 8, length($0) - 8); next }
/^msgid_plural "/ { is_plural = 1; state = ""; next }
/^msgstr "/ { has_str = 1; state = "str"; str = substr($0, 9, length($0) - 9); next }
/^msgstr\[/ { is_plural = 1; state = ""; next }
/^"/ { s = substr($0, 2, length($0) - 2); if (state == "id") id = id s; else if (state == "str") str = str s }
END { flush_entry() }
')
    if (( ${#_I18N_MAP[@]} > 0 )); then
        _I18N_MAP_LOADED=true
        _I18N_LOADED_MO="$mo_file"
        return 0
    fi
    return 1
}

_i18n_is_english_or_c() {
    local val="$1"
    case "$val" in
        ""|C|POSIX|C.*|POSIX.*|en|en_*|en-*|en.*) return 0 ;;
        *) return 1 ;;
    esac
}

i18n_init() {
    local lang_override="${1:-}"
    _I18N_ENABLED=false
    _I18N_OVERRIDE_LANG=""
    _I18N_NON_C_LOCALE=""
    _I18N_EFFECTIVE_LANG="en"

    i18n_resolve_locale_dir "$_I18N_DOMAIN"

    local req=""
    if [[ -n "$lang_override" ]]; then
        req="$lang_override"
    elif [[ -n "${ADVANCE_LANG:-}" ]]; then
        req="$ADVANCE_LANG"
    elif [[ -n "${UI_LANG:-}" ]]; then
        req="$UI_LANG"
    else
        req="auto"
    fi

    # Strip encoding/modifier for matching (e.g. it_IT.UTF-8 -> it_IT)
    local req_clean="${req%%.*}"
    req_clean="${req_clean%%@*}"

    if [[ "$req_clean" == "auto" ]]; then
        local sys_loc="${LC_ALL:-${LC_MESSAGES:-${LANGUAGE:-${LANG:-}}}}"
        # Handle colon-separated LANGUAGE list by checking first entry
        local sys_first="${sys_loc%%:*}"
        local sys_clean="${sys_first%%.*}"
        sys_clean="${sys_clean%%@*}"
        if _i18n_is_english_or_c "$sys_clean"; then
            _i18n_clear_map
            return 0
        fi
        if ! command -v gettext >/dev/null 2>&1; then
            _i18n_clear_map
            return 0
        fi
        if ! _i18n_has_mo_file "$sys_clean"; then
            _i18n_clear_map
            return 0
        fi
        # If LC_ALL/LC_MESSAGES/LANG is C/POSIX/C.UTF-8 but LANGUAGE is set to non-English,
        # gettext ignores LANGUAGE unless LC_MESSAGES is a non-C locale.
        local base_loc="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
        local base_clean="${base_loc%%.*}"
        base_clean="${base_clean%%@*}"
        if [[ -z "$base_clean" || "$base_clean" == "C" || "$base_clean" == "POSIX" ]]; then
            local short="${sys_clean%%_*}"
            _I18N_NON_C_LOCALE=$(_i18n_find_non_c_locale "$short" || true)
            if [[ -z "$_I18N_NON_C_LOCALE" ]]; then
                _i18n_clear_map
                return 0
            fi
            _I18N_OVERRIDE_LANG="$sys_clean"
        fi
        _I18N_EFFECTIVE_LANG="${sys_clean%%_*}"
        _I18N_ENABLED=true
        local auto_mo=""
        auto_mo=$(_i18n_find_mo_file "$sys_clean" || true)
        _i18n_load_catalog "$auto_mo" "$_I18N_EFFECTIVE_LANG" || true
        return 0
    fi

    # Explicit language requested
    if _i18n_is_english_or_c "$req_clean"; then
        _I18N_EFFECTIVE_LANG="en"
        _i18n_clear_map
        return 0
    fi

    if ! command -v gettext >/dev/null 2>&1; then
        _i18n_clear_map
        return 0
    fi

    if ! _i18n_has_mo_file "$req_clean"; then
        _i18n_clear_map
        return 0
    fi

    local short="${req_clean%%_*}"
    _I18N_OVERRIDE_LANG="$req_clean"
    local base_loc="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
    local base_clean="${base_loc%%.*}"
    base_clean="${base_clean%%@*}"
    if [[ -z "$base_clean" || "$base_clean" == "C" || "$base_clean" == "POSIX" ]]; then
        _I18N_NON_C_LOCALE=$(_i18n_find_non_c_locale "$short" || true)
        if [[ -z "$_I18N_NON_C_LOCALE" ]]; then
            _i18n_clear_map
            return 0
        fi
    fi
    _I18N_EFFECTIVE_LANG="$short"
    _I18N_ENABLED=true
    local req_mo=""
    req_mo=$(_i18n_find_mo_file "$req_clean" || true)
    _i18n_load_catalog "$req_mo" "$_I18N_EFFECTIVE_LANG" || true
    return 0
}

t() {
    local msg="$1"
    if [[ "$_I18N_ENABLED" != true ]]; then
        printf '%s' "$msg"
        return 0
    fi
    if [[ "$_I18N_MAP_LOADED" == true ]]; then
        if [[ -n "$msg" && -n "${_I18N_MAP[$msg]+x}" ]]; then
            printf '%s' "${_I18N_MAP[$msg]}"
        else
            printf '%s' "$msg"
        fi
        return 0
    fi
    local out=""
    if [[ -n "$_I18N_OVERRIDE_LANG" ]]; then
        if [[ -n "$_I18N_NON_C_LOCALE" ]]; then
            out=$(LC_ALL="" LC_MESSAGES="$_I18N_NON_C_LOCALE" LANGUAGE="$_I18N_OVERRIDE_LANG" TEXTDOMAINDIR="$TEXTDOMAINDIR" gettext -d "$TEXTDOMAIN" -- "$msg" 2>/dev/null || printf '%s' "$msg")
        else
            out=$(LANGUAGE="$_I18N_OVERRIDE_LANG" TEXTDOMAINDIR="$TEXTDOMAINDIR" gettext -d "$TEXTDOMAIN" -- "$msg" 2>/dev/null || printf '%s' "$msg")
        fi
    else
        out=$(TEXTDOMAINDIR="$TEXTDOMAINDIR" gettext -d "$TEXTDOMAIN" -- "$msg" 2>/dev/null || printf '%s' "$msg")
    fi
    printf '%s' "$out"
}

tf() {
    local fmt="$1"
    shift
    local translated
    translated="$(t "$fmt")"
    # shellcheck disable=SC2059
    printf -- "$translated" "$@"
}

tn() {
    local singular="$1"
    local plural="$2"
    local n="${3:-0}"
    if [[ "$_I18N_ENABLED" != true ]] || ! command -v ngettext >/dev/null 2>&1; then
        if [[ "$n" == "1" ]]; then
            printf '%s' "$singular"
        else
            printf '%s' "$plural"
        fi
        return 0
    fi
    local out=""
    if [[ -n "$_I18N_OVERRIDE_LANG" ]]; then
        if [[ -n "$_I18N_NON_C_LOCALE" ]]; then
            out=$(LC_ALL="" LC_MESSAGES="$_I18N_NON_C_LOCALE" LANGUAGE="$_I18N_OVERRIDE_LANG" TEXTDOMAINDIR="$TEXTDOMAINDIR" ngettext -d "$TEXTDOMAIN" -- "$singular" "$plural" "$n" 2>/dev/null || true)
        else
            out=$(LANGUAGE="$_I18N_OVERRIDE_LANG" TEXTDOMAINDIR="$TEXTDOMAINDIR" ngettext -d "$TEXTDOMAIN" -- "$singular" "$plural" "$n" 2>/dev/null || true)
        fi
    else
        out=$(TEXTDOMAINDIR="$TEXTDOMAINDIR" ngettext -d "$TEXTDOMAIN" -- "$singular" "$plural" "$n" 2>/dev/null || true)
    fi
    if [[ -z "$out" ]]; then
        if [[ "$n" == "1" ]]; then printf '%s' "$singular"; else printf '%s' "$plural"; fi
    else
        printf '%s' "$out"
    fi
}

tnf() {
    local singular="$1"
    local plural="$2"
    local n="${3:-0}"
    shift 3
    local fmt
    fmt="$(tn "$singular" "$plural" "$n")"
    # shellcheck disable=SC2059
    printf -- "$fmt" "$@"
}

i18n_available_langs() {
    printf '%s\n' "auto"
    printf '%s\n' "en"
    [[ -n "$TEXTDOMAINDIR" && -d "$TEXTDOMAINDIR" ]] || return 0
    local d lang
    for d in "$TEXTDOMAINDIR"/*; do
        [[ -d "$d" ]] || continue
        if [[ -f "$d/LC_MESSAGES/${TEXTDOMAIN}.mo" ]]; then
            lang="$(basename "$d")"
            [[ "$lang" == "en" || "$lang" == "auto" ]] && continue
            printf '%s\n' "$lang"
        fi
    done | sort -u
}

i18n_is_yes() {
    local ch="${1:-}"
    [[ "$ch" =~ ^[YySs]$ ]]
}
