#!/usr/bin/env bash
# ==============================================================================
# lib/wizard.sh — Express/Comprehensive wizard inference, drafts & exit safety
# Part of Advance Universal System Update Manager
# ==============================================================================

_adv_wizard_drafts_dir() {
    local state_dir="${ADVANCE_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/advance}"
    printf '%s/drafts\n' "$state_dir"
}

_adv_wizard_strip_quotes() {
    local val="$1"
    if [[ "$val" == \"*\" && "$val" =~ ^\".*\"$ ]]; then
        val="${val#\"}"; val="${val%\"}"
    elif [[ "$val" == \'*\' && "$val" =~ ^\'.*\'$ ]]; then
        val="${val#\'}"; val="${val%\'}"
    fi
    printf '%s' "$val"
}

_adv_wizard_reset_fields() {
    WIZ_NAME=""
    WIZ_EMOJI="📦"
    WIZ_UPDATE_CMD=""
    WIZ_REQUIRES_CMD=""
    WIZ_GROUP=""
    WIZ_PRIORITY="0"
    WIZ_CHECK_CMD=""
    WIZ_CHECK_EXIT_CODE=""
    WIZ_CHECK_FILTER=""
    WIZ_CHECK_TIMEOUT_FB=""
    WIZ_FLAGS_AUTO_CONFIRM=""
    WIZ_FLAGS_INTERACTIVE=""
    WIZ_AUTO_CONFIRM=""
    WIZ_FLAGS_OVERRIDE=""
    WIZ_FLAGS=""
    WIZ_COLOR_FLAG=""
    WIZ_EXCLUDE_FLAG=""
    WIZ_EXCLUDE_JOIN=","
    WIZ_EXCLUDE_HOLD_CMD=""
    WIZ_EXCLUDE_UNHOLD_CMD=""
    WIZ_POST_UPDATE_MSG_ID=""
    WIZ_POST_UPDATE_MSG=""
    WIZ_CHECK_DEP_BIN=""
    WIZ_CHECK_DEP_CMD=""
    WIZ_PROBE_CMD=""
    WIZ_LOCK_FILE=""
    WIZ_STALL_TIMEOUT=""
    WIZ_INFER_NOTES=""
    WIZ_INFER_PATH_OK=false
    WIZ_DRAFT_FILE=""
    export WIZ_NAME WIZ_EMOJI WIZ_UPDATE_CMD WIZ_REQUIRES_CMD WIZ_GROUP WIZ_PRIORITY
    export WIZ_CHECK_CMD WIZ_CHECK_EXIT_CODE WIZ_CHECK_FILTER WIZ_CHECK_TIMEOUT_FB
    export WIZ_FLAGS_AUTO_CONFIRM WIZ_FLAGS_INTERACTIVE WIZ_AUTO_CONFIRM
    export WIZ_FLAGS_OVERRIDE WIZ_FLAGS WIZ_COLOR_FLAG WIZ_EXCLUDE_FLAG WIZ_EXCLUDE_JOIN
    export WIZ_EXCLUDE_HOLD_CMD WIZ_EXCLUDE_UNHOLD_CMD WIZ_POST_UPDATE_MSG_ID WIZ_POST_UPDATE_MSG
    export WIZ_CHECK_DEP_BIN WIZ_CHECK_DEP_CMD WIZ_PROBE_CMD WIZ_LOCK_FILE WIZ_STALL_TIMEOUT
    export WIZ_INFER_NOTES WIZ_INFER_PATH_OK WIZ_DRAFT_FILE
}

_adv_wizard_slug() {
    local raw="$1"
    local slug="${raw,,}"
    slug="${slug//[^a-z0-9_-]/_}"
    while [[ "$slug" == *__* ]]; do
        slug="${slug//__/_}"
    done
    slug="${slug#_}"
    slug="${slug%_}"
    if [[ -z "$slug" ]]; then
        local ts
        ts=$(date +%Y%m%d-%H%M%S)
        slug="draft-${ts}-$$"
    fi
    printf '%s\n' "$slug"
}

_adv_wizard_save_draft() {
    local target_file="${1:-${WIZ_DRAFT_FILE:-}}"
    local drafts_dir
    drafts_dir=$(_adv_wizard_drafts_dir)
    mkdir -p "$drafts_dir"

    if [[ -z "$target_file" ]]; then
        local basis="${WIZ_NAME:-${WIZ_REQUIRES_CMD:-}}"
        local slug
        slug=$(_adv_wizard_slug "$basis")
        target_file="$drafts_dir/${slug}.draft"
        if [[ -e "$target_file" ]]; then
            local ts
            ts=$(date +%Y%m%d-%H%M%S)
            target_file="$drafts_dir/${slug}-${ts}-$$.draft"
        fi
    fi

    local saved_at
    saved_at=$(date '+%Y-%m-%d %H:%M:%S')
    local tmp_file="${target_file}.tmp.$$"
    {
        printf 'SAVED_AT=%s\n' "$saved_at"
        printf 'NAME=%s\n' "${WIZ_NAME:-}"
        printf 'EMOJI=%s\n' "${WIZ_EMOJI:-📦}"
        printf 'UPDATE_CMD=%s\n' "${WIZ_UPDATE_CMD:-}"
        printf 'REQUIRES_CMD=%s\n' "${WIZ_REQUIRES_CMD:-}"
        printf 'GROUP=%s\n' "${WIZ_GROUP:-}"
        printf 'PRIORITY=%s\n' "${WIZ_PRIORITY:-0}"
        printf 'CHECK_CMD=%s\n' "${WIZ_CHECK_CMD:-}"
        printf 'CHECK_UPDATES_EXIT_CODE=%s\n' "${WIZ_CHECK_EXIT_CODE:-}"
        printf 'CHECK_FILTER_PATTERN=%s\n' "${WIZ_CHECK_FILTER:-}"
        printf 'CHECK_TIMEOUT_FALLBACK=%s\n' "${WIZ_CHECK_TIMEOUT_FB:-}"
        printf 'FLAGS_AUTO_CONFIRM=%s\n' "${WIZ_FLAGS_AUTO_CONFIRM:-}"
        printf 'FLAGS_INTERACTIVE=%s\n' "${WIZ_FLAGS_INTERACTIVE:-}"
        printf 'AUTO_CONFIRM=%s\n' "${WIZ_AUTO_CONFIRM:-}"
        printf 'FLAGS_OVERRIDE=%s\n' "${WIZ_FLAGS_OVERRIDE:-}"
        printf 'FLAGS=%s\n' "${WIZ_FLAGS:-}"
        printf 'COLOR_FLAG=%s\n' "${WIZ_COLOR_FLAG:-}"
        printf 'EXCLUDE_FLAG=%s\n' "${WIZ_EXCLUDE_FLAG:-}"
        printf 'EXCLUDE_JOIN=%s\n' "${WIZ_EXCLUDE_JOIN:-,}"
        printf 'EXCLUDE_HOLD_CMD=%s\n' "${WIZ_EXCLUDE_HOLD_CMD:-}"
        printf 'EXCLUDE_UNHOLD_CMD=%s\n' "${WIZ_EXCLUDE_UNHOLD_CMD:-}"
        printf 'POST_UPDATE_MSG_ID=%s\n' "${WIZ_POST_UPDATE_MSG_ID:-}"
        printf 'POST_UPDATE_MSG=%s\n' "${WIZ_POST_UPDATE_MSG:-}"
        printf 'CHECK_DEP_BIN=%s\n' "${WIZ_CHECK_DEP_BIN:-}"
        printf 'CHECK_DEP_INSTALL=%s\n' "${WIZ_CHECK_DEP_CMD:-}"
        printf 'PROBE_ACTIVE_CMD=%s\n' "${WIZ_PROBE_CMD:-}"
        printf 'LOCK_FILE=%s\n' "${WIZ_LOCK_FILE:-}"
        printf 'STALL_TIMEOUT=%s\n' "${WIZ_STALL_TIMEOUT:-}"
    } > "$tmp_file" && mv -f "$tmp_file" "$target_file"

    WIZ_DRAFT_FILE="$target_file"
    printf '%s\n' "$target_file"
}

_adv_wizard_list_drafts() {
    local drafts_dir
    drafts_dir=$(_adv_wizard_drafts_dir)
    [[ ! -d "$drafts_dir" ]] && return 0

    local entries=""
    local df mtime d_name d_cmd d_saved key val
    for df in "$drafts_dir"/*.draft; do
        [[ -f "$df" ]] || continue
        d_name=""
        d_cmd=""
        d_saved=""
        while IFS='=' read -r key val || [[ -n "$key" ]]; do
            key="${key%$'\r'}"
            val="${val%$'\r'}"
            case "$key" in
                NAME) d_name="$val" ;;
                UPDATE_CMD) d_cmd="$val" ;;
                SAVED_AT) d_saved="$val" ;;
            esac
        done < "$df"
        mtime=$(stat -c '%Y' "$df" 2>/dev/null || echo 0)
        [[ "$mtime" =~ ^[0-9]+$ ]] || mtime=0
        local disp_name="${d_name:-$(t "(unnamed)")}"
        local disp_cmd="${d_cmd:-$(t "(no command)")}"
        local disp_saved="${d_saved:-$(t "unknown")}"
        entries+="${mtime}|${df}|${disp_name}|${disp_cmd}|${disp_saved}"$'\n'
    done
    [[ -z "$entries" ]] && return 0
    printf '%s' "$entries" | sort -t'|' -k1,1nr | cut -d'|' -f2-
}

_adv_wizard_load_draft() {
    local df="$1"
    [[ ! -f "$df" ]] && return 1
    _adv_wizard_reset_fields
    WIZ_DRAFT_FILE="$df"

    local key val
    while IFS='=' read -r key val || [[ -n "$key" ]]; do
        [[ -z "$key" || "$key" == \#* ]] && continue
        key="${key%$'\r'}"
        val="${val%$'\r'}"
        case "$key" in
            NAME) WIZ_NAME="$val" ;;
            EMOJI) [[ -n "$val" ]] && WIZ_EMOJI="$val" ;;
            UPDATE_CMD) WIZ_UPDATE_CMD="$val" ;;
            REQUIRES_CMD) WIZ_REQUIRES_CMD="$val" ;;
            GROUP) WIZ_GROUP="$val" ;;
            PRIORITY) [[ -n "$val" ]] && WIZ_PRIORITY="$val" ;;
            CHECK_CMD) WIZ_CHECK_CMD="$val" ;;
            CHECK_UPDATES_EXIT_CODE) WIZ_CHECK_EXIT_CODE="$val" ;;
            CHECK_FILTER_PATTERN) WIZ_CHECK_FILTER="$val" ;;
            CHECK_TIMEOUT_FALLBACK) WIZ_CHECK_TIMEOUT_FB="$val" ;;
            FLAGS_AUTO_CONFIRM) WIZ_FLAGS_AUTO_CONFIRM="$val" ;;
            FLAGS_INTERACTIVE) WIZ_FLAGS_INTERACTIVE="$val" ;;
            AUTO_CONFIRM) WIZ_AUTO_CONFIRM="$val" ;;
            FLAGS_OVERRIDE) WIZ_FLAGS_OVERRIDE="$val" ;;
            FLAGS) WIZ_FLAGS="$val" ;;
            COLOR_FLAG) WIZ_COLOR_FLAG="$val" ;;
            EXCLUDE_FLAG) WIZ_EXCLUDE_FLAG="$val" ;;
            EXCLUDE_JOIN) [[ -n "$val" ]] && WIZ_EXCLUDE_JOIN="$val" ;;
            EXCLUDE_HOLD_CMD) WIZ_EXCLUDE_HOLD_CMD="$val" ;;
            EXCLUDE_UNHOLD_CMD) WIZ_EXCLUDE_UNHOLD_CMD="$val" ;;
            POST_UPDATE_MSG_ID) WIZ_POST_UPDATE_MSG_ID="$val" ;;
            POST_UPDATE_MSG) WIZ_POST_UPDATE_MSG="$val" ;;
            CHECK_DEP_BIN) WIZ_CHECK_DEP_BIN="$val" ;;
            CHECK_DEP_INSTALL) WIZ_CHECK_DEP_CMD="$val" ;;
            PROBE_ACTIVE_CMD) WIZ_PROBE_CMD="$val" ;;
            LOCK_FILE) WIZ_LOCK_FILE="$val" ;;
            STALL_TIMEOUT) WIZ_STALL_TIMEOUT="$val" ;;
        esac
    done < "$df"
    return 0
}

_adv_wizard_delete_draft() {
    local df="${1:-${WIZ_DRAFT_FILE:-}}"
    if [[ -n "$df" && -f "$df" ]]; then
        rm -f "$df"
    fi
    if [[ "$df" == "${WIZ_DRAFT_FILE:-}" ]]; then
        WIZ_DRAFT_FILE=""
    fi
}

WIZ_EXIT_ACTION=""
export WIZ_EXIT_ACTION

_adv_wizard_confirm_exit() {
    local has_progress="${1:-false}"
    local current_draft="${2:-${WIZ_DRAFT_FILE:-}}"
    WIZ_EXIT_ACTION="discard"

    if [[ "$has_progress" != true ]]; then
        return 0
    fi

    echo ""
    ui_warn "$(t "You have unsaved setup progress.")"
    echo -e "  [${C_GREEN}C${C_RESET}] $(t "Continue editing (default)")"
    echo -e "  [${C_CYAN}S${C_RESET}] $(t "Save partial draft and exit (resume later)")"
    echo -e "  [${C_RED}D${C_RESET}] $(t "Discard changes and exit")"
    echo -n -e "${C_BOLD}$(t "Choice [C/s/d]:") ${C_RESET}"

    local choice=""
    if ! read -r -n 1 choice; then
        echo ""
        WIZ_EXIT_ACTION="discard"
        return 0
    fi
    echo ""

    case "$choice" in
        [Ss])
            local saved_path
            saved_path=$(_adv_wizard_save_draft "$current_draft")
            WIZ_DRAFT_FILE="$saved_path"
            ui_ok "$(tf "Partial draft saved to %s." "$(tilde_path "$saved_path")")"
            ui_info "$(t "Re-open 'Add New Package Manager' anytime to resume from this draft.")"
            WIZ_EXIT_ACTION="saved"
            ;;
        [Dd])
            ui_info "$(t "Wizard changes discarded.")"
            WIZ_EXIT_ACTION="discard"
            ;;
        *)
            WIZ_EXIT_ACTION="continue"
            ;;
    esac
    return 0
}

_adv_wizard_unique_name() {
    local base="$1"
    [[ -z "$base" ]] && base="Custom Manager"
    local candidate="$base"
    local suffix=1
    while true; do
        local clash=false
        local j
        for ((j=0; j<${#CUSTOM_NAMES[@]}; j++)); do
            if [[ "${CUSTOM_NAMES[$j],,}" == "${candidate,,}" ]]; then
                clash=true
                break
            fi
        done
        [[ "$clash" == false ]] && break
        if [[ $suffix -eq 1 ]]; then
            candidate="$base (Custom)"
        else
            candidate="$base (Custom $suffix)"
        fi
        ((suffix++))
    done
    printf '%s\n' "$candidate"
}

_adv_wizard_find_catalog_match() {
    local bin="$1"
    [[ -z "$bin" ]] && return 1
    local cat_dir
    cat_dir=$(get_catalog_dir)
    [[ -z "$cat_dir" || ! -d "$cat_dir" ]] && return 1

    local conf req key val
    for conf in "$cat_dir"/*/*.conf "$cat_dir"/*.conf; do
        [[ -f "$conf" ]] || continue
        req=""
        while IFS='=' read -r key val || [[ -n "$key" ]]; do
            key="${key%$'\r'}"
            val="${val%$'\r'}"
            if [[ "$key" == "REQUIRES_CMD" ]]; then
                req=$(_adv_wizard_strip_quotes "$val")
                break
            fi
        done < "$conf"
        if [[ "$req" == "$bin" ]]; then
            printf '%s\n' "$conf"
            return 0
        fi
    done
    return 1
}

_adv_wizard_infer_from_cmd() {
    local raw_cmd="$1"
    _adv_wizard_reset_fields
    WIZ_UPDATE_CMD=$(trim "$raw_cmd")

    local auto_bin=""
    auto_bin=$(_infer_required_binary "$WIZ_UPDATE_CMD")
    WIZ_REQUIRES_CMD="$auto_bin"

    local notes=""
    if [[ -n "$auto_bin" ]]; then
        if command -v "$auto_bin" >/dev/null 2>&1; then
            WIZ_INFER_PATH_OK=true
            notes=$(tf "Detected binary '%s' (found in PATH)" "$auto_bin")
        else
            notes=$(tf "Detected binary '%s' (not currently in PATH)" "$auto_bin")
        fi
    fi

    # Generic inline auto-confirm flag extraction (tool-agnostic)
    local -a words=()
    local -a kept_words=()
    local extracted_flag=""
    local w
    read -r -a words <<< "$WIZ_UPDATE_CMD"
    for w in "${words[@]}"; do
        if [[ -z "$extracted_flag" && "$w" =~ ^(-y|--yes|--assume-yes|--noconfirm|--non-interactive|--batch)$ ]]; then
            extracted_flag="$w"
        else
            kept_words+=("$w")
        fi
    done
    if [[ -n "$extracted_flag" && ${#kept_words[@]} -gt 0 ]]; then
        WIZ_FLAGS_AUTO_CONFIRM="$extracted_flag"
        WIZ_UPDATE_CMD="${kept_words[*]}"
        notes+="${notes:+$'\n'}$(tf "Extracted '%s' into Auto-Confirm Flag so interactive mode stays promptable" "$extracted_flag")"
    fi

    # Dynamic catalog lookup (zero hardcoded tool names)
    local cat_match=""
    if [[ -n "$auto_bin" ]] && cat_match=$(_adv_wizard_find_catalog_match "$auto_bin"); then
        local cat_dir parent_dir grp_name
        cat_dir=$(get_catalog_dir)
        parent_dir=$(dirname "$cat_match")
        if [[ "$parent_dir" != "$cat_dir" ]]; then
            grp_name=$(basename "$parent_dir")
            WIZ_GROUP="$grp_name"
        fi

        local key val
        while IFS='=' read -r key val || [[ -n "$key" ]]; do
            [[ -z "$key" || "$key" == \#* ]] && continue
            key="${key#"${key%%[![:space:]]*}"}"; key="${key%"${key##*[![:space:]]}"}"
            val="${val#"${val%%[![:space:]]*}"}"; val="${val%"${val##*[![:space:]]}"}"
            key="${key%$'\r'}"; val="${val%$'\r'}"
            val=$(_adv_wizard_strip_quotes "$val")
            case "$key" in
                EMOJI) [[ -n "$val" ]] && WIZ_EMOJI="$val" ;;
                CHECK_CMD) WIZ_CHECK_CMD="$val" ;;
                CHECK_UPDATES_EXIT_CODE) WIZ_CHECK_EXIT_CODE="$val" ;;
                CHECK_FILTER_PATTERN) WIZ_CHECK_FILTER="$val" ;;
                CHECK_TIMEOUT_FALLBACK) WIZ_CHECK_TIMEOUT_FB="$val" ;;
                FLAGS_AUTO_CONFIRM) [[ -z "$WIZ_FLAGS_AUTO_CONFIRM" ]] && WIZ_FLAGS_AUTO_CONFIRM="$val" ;;
                FLAGS_INTERACTIVE) WIZ_FLAGS_INTERACTIVE="$val" ;;
                AUTO_CONFIRM) WIZ_AUTO_CONFIRM="$val" ;;
                FLAGS_OVERRIDE) WIZ_FLAGS_OVERRIDE="$val" ;;
                FLAGS) WIZ_FLAGS="$val" ;;
                COLOR_FLAG) WIZ_COLOR_FLAG="$val" ;;
                EXCLUDE_FLAG) WIZ_EXCLUDE_FLAG="$val" ;;
                EXCLUDE_JOIN) [[ -n "$val" ]] && WIZ_EXCLUDE_JOIN="$val" ;;
                EXCLUDE_HOLD_CMD) WIZ_EXCLUDE_HOLD_CMD="$val" ;;
                EXCLUDE_UNHOLD_CMD) WIZ_EXCLUDE_UNHOLD_CMD="$val" ;;
                LOCK_FILE) WIZ_LOCK_FILE="$val" ;;
                PROBE_ACTIVE_CMD) WIZ_PROBE_CMD="$val" ;;
            esac
        done < "$cat_match"

        local cat_rel="${cat_match#"$cat_dir"/}"
        notes+="${notes:+$'\n'}$(tf "Loaded smart defaults from catalog recipe (%s)" "$cat_rel")"
    fi

    # Suggest clean capitalized display name avoiding existing collisions
    local raw_label="$auto_bin"
    if [[ -z "$raw_label" ]]; then
        read -r -a words <<< "$WIZ_UPDATE_CMD"
        raw_label="${words[0]:-Custom Manager}"
        raw_label="${raw_label##*/}"
    fi
    local cap_label="${raw_label^}"
    WIZ_NAME=$(_adv_wizard_unique_name "$cap_label")
    WIZ_INFER_NOTES="$notes"
    return 0
}
