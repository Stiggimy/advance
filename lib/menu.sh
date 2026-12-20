#!/usr/bin/env bash
# fzf --preview/--bind strings are single-quoted on purpose: fzf expands them.
# shellcheck disable=SC2016
# ==============================================================================
# lib/menu.sh — Interactive FZF configuration hub, wizards, export/import
# Part of Advance Universal System Update Manager
# Lazy-loaded on-demand when "advance config" or "advance schedule" is called
# ==============================================================================

if ! declare -f _adv_wizard_infer_from_cmd >/dev/null 2>&1; then
    _adv_wiz_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/wizard.sh"
    # shellcheck disable=SC1090
    [[ -f "$_adv_wiz_lib" ]] && source "$_adv_wiz_lib"
    unset _adv_wiz_lib
fi

config_export() {
    local target="$1"
    load_custom_managers

    if [[ -z "$target" ]]; then
        if [[ ${#CUSTOM_NAMES[@]} -eq 0 ]]; then
            ui_info "$(t "No package managers configured to export.")"
            return 0
        fi
        echo -e "${C_BOLD}$(t "Package Managers available for export:")${C_RESET}"
        local i
        for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
            local name="${CUSTOM_NAMES[$i]}"
            local emoji="${CUSTOM_EMOJIS[$i]}"
            local group="${CUSTOM_GROUPS[$i]}"
            [[ -z "$emoji" ]] && emoji="📦"
            local grp_label=""
            [[ -n "$group" ]] && grp_label=" $(tf "(group: %s)" "$group")"
            echo -e "  $(e $emoji)$name$grp_label"
        done
        echo ""
        show_message "config_export_hint" "$(t "Run 'advance config export [name]' to print a manager config.\n   Run 'advance config export -a|--all' to bundle all managers.")"
        return 0
    fi

    if [[ "$target" == "--all" || "$target" == "-a" ]]; then
        if [[ ${#CUSTOM_NAMES[@]} -eq 0 ]]; then
            ui_error "$(t "No package managers configured.")"
            return 1
        fi
        local tar_file="advance-managers.tar.gz"
        tar -czf "$tar_file" -C "$CUSTOM_DIR" .
        ui_ok "$(tf "All package managers exported to %s" "$tar_file")"
        return 0
    fi

    local i found=-1
    for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
        if [[ "${CUSTOM_NAMES[$i],,}" == "${target,,}" ]]; then
            found=$i
            break
        fi
    done

    if [[ $found -eq -1 ]]; then
        ui_error "$(tf "Package manager '%s' not found." "$target")"
        return 1
    fi

    cat "${CUSTOM_FILES[$found]}"
    return 0
}

config_import() {
    local source="$1"
    if [[ -z "$source" ]]; then
        ui_error "$(t "Please specify a file path or URL to import.")"
        return 1
    fi

    local tmp_dir
    tmp_dir=$(mktemp -d)
    trap 'rm -rf "$tmp_dir"' EXIT INT TERM

    _cleanup_import() {
        rm -rf "$tmp_dir"
        trap - EXIT INT TERM
    }

    if [[ "$source" =~ ^https?:// ]]; then
        if ! command -v curl >/dev/null 2>&1; then
            ui_error "$(t "curl is required to download configs from URLs.")"
            _cleanup_import
            return 1
        fi
        ui_info "$(t "Downloading configuration...")"
        local downloaded="$tmp_dir/downloaded"
        if ! curl -fsSL -o "$downloaded" "$source"; then
            ui_error "$(tf "Failed to download from URL: %s" "$source")"
            _cleanup_import
            return 1
        fi
        source="$downloaded"
    fi

    if [[ ! -f "$source" ]]; then
        ui_error "$(tf "Source file does not exist: %s" "$source")"
        _cleanup_import
        return 1
    fi

    if file "$source" | grep -q "gzip compressed data"; then
        ui_info "$(t "Extracting package managers bundle...")"
        tar -xzf "$source" -C "$tmp_dir"
        # Handle directory structure in tarball without piping into while to protect stdin
        local conf_files=()
        while IFS= read -r c; do
            [[ -f "$c" ]] && conf_files+=("$c")
        done < <(find "$tmp_dir" -name "*.conf" -type f)
        for conf in "${conf_files[@]}"; do
            process_imported_conf "$conf"
        done
    else
        process_imported_conf "$source"
    fi

    _cleanup_import
}

process_imported_conf() {
    local conf="$1"
    local name="" emoji="" check_cmd="" update_cmd="" flags="" auto_confirm="" flags_auto_confirm="" flags_interactive="" flags_override=""
    local color_flag="" exclude_flag="" exclude_join="," exclude_hold_cmd="" exclude_unhold_cmd=""
    local check_exit_code="" check_filter="" check_timeout_fb=""
    local enabled="true" requires_cmd="" priority="0"
    local post_update_msg_id="" post_update_msg=""
    local check_dep_bin="" check_dep_cmd="" probe_cmd="" lock_file="" stall_timeout=""
    while IFS='=' read -r key value || [[ -n "$key" ]]; do
        [[ -z "$key" || "$key" == \#* ]] && continue
        key="${key#"${key%%[![:space:]]*}"}"; key="${key%"${key##*[![:space:]]}"}"
        value="${value#"${value%%[![:space:]]*}"}"; value="${value%"${value##*[![:space:]]}"}"
        key="${key%$'\r'}"; value="${value%$'\r'}"
        case "$key" in
            NAME) name="$value" ;;
            EMOJI) emoji="$value" ;;
            CHECK_CMD) check_cmd="$value" ;;
            UPDATE_CMD) update_cmd="$value" ;;
            FLAGS|EXTRA_FLAGS) flags="$value" ;;
            AUTO_CONFIRM) auto_confirm="$value" ;;
            FLAGS_AUTO_CONFIRM|NO_INTERACTIVE_FLAG) flags_auto_confirm="$value" ;;
            FLAGS_INTERACTIVE|INTERACTIVE_FLAG) flags_interactive="$value" ;;
            FLAGS_OVERRIDE|OVERRIDE_FLAG) flags_override="$value" ;;
            COLOR_FLAG) color_flag="$value" ;;
            EXCLUDE_FLAG) exclude_flag="$value" ;;
            EXCLUDE_JOIN) exclude_join="$value" ;;
            EXCLUDE_HOLD_CMD) exclude_hold_cmd="$value" ;;
            EXCLUDE_UNHOLD_CMD) exclude_unhold_cmd="$value" ;;
            CHECK_UPDATES_EXIT_CODE) check_exit_code="$value" ;;
            CHECK_FILTER_PATTERN) check_filter="$value" ;;
            CHECK_TIMEOUT_FALLBACK) check_timeout_fb="$value" ;;
            POST_UPDATE_MSG_ID) post_update_msg_id="$value" ;;
            POST_UPDATE_MSG) post_update_msg="$value" ;;
            CHECK_DEP_BIN) check_dep_bin="$value" ;;
            CHECK_DEP_INSTALL_CMD) check_dep_cmd="$value" ;;
            ENABLED) enabled="$value" ;;
            REQUIRES_CMD) requires_cmd="$value" ;;
            PRIORITY) priority="$value" ;;
            PROBE_ACTIVE_CMD) probe_cmd="$value" ;;
            LOCK_FILE) lock_file="$value" ;;
            STALL_TIMEOUT) stall_timeout="$value" ;;
        esac
    done < "$conf"

    if [[ -z "$name" ]]; then
        local bname="${conf##*/}"
        name="${bname%.conf}"
    fi

    if [[ -z "$update_cmd" ]]; then
        local bname="${conf##*/}"
        ui_error "$(tf "Skipping %s: UPDATE_CMD is missing." "$bname")"
        return 1
    fi

    load_custom_managers
    local i found=-1
    for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
        if [[ "${CUSTOM_NAMES[$i],,}" == "${name,,}" ]]; then
            found=$i
            break
        fi
    done

    # Ask which group to place into
    local target_group=""
    local groups
    mapfile -t groups < <(get_all_groups)
    if [[ ${#groups[@]} -gt 0 ]]; then
        local grp_opts=()
        local _g
        for _g in "${groups[@]}"; do
            grp_opts+=("${_g}"$'\t'"${_g}")
        done
        grp_opts+=("__standalone__"$'\t'"$(t "(standalone)")")
        grp_opts+=("__cancel__"$'\t'"$(t "(cancel)")")
        echo -e "\n$(tf "Which group should '%s' be placed in?" "$name")"
        local grp_choice
        grp_choice=$(printf "%s\n" "${grp_opts[@]}" | fzf --height 10 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(tf "Select group for '%s'" "$name")")
        local grp_key="${grp_choice%%$'\t'*}"
        [[ -z "$grp_key" || "$grp_key" == "__cancel__" ]] && { ui_info "$(t "Cancelled.")"; return 0; }
        [[ "$grp_key" != "__standalone__" ]] && target_group="$grp_key"
    fi

    local target_dir="$CUSTOM_DIR"
    [[ -n "$target_group" ]] && target_dir="$CUSTOM_DIR/$target_group"
    local target_file="$target_dir/${name// /_}.conf"

    if [[ $found -ne -1 ]]; then
        local incoming_hash existing_hash
        incoming_hash=$(cat "$conf" | md5sum | cut -d' ' -f1)
        existing_hash=$(cat "${CUSTOM_FILES[$found]}" | md5sum | cut -d' ' -f1)
        if [[ "$incoming_hash" == "$existing_hash" ]]; then
            ui_info "$(tf "Manager '%s' is already installed and matches this config. Skipping." "$name")"
            return 0
        fi

        ui_warn "$(tf "Conflict: Package manager '%s' already exists but has different settings." "$name")"
        printf '%s\n' "$(t "What would you like to do?")"
        echo "  1) $(t "Overwrite the existing config")"
        echo "  2) $(t "Keep both (rename the imported manager)")"
        echo "  3) $(t "Skip/Cancel import")"
        echo -n "$(t "Choice [3]: ")"
        read -r choice
        case "$choice" in
            1) ui_info "$(tf "Overwriting '%s' config." "$name")"
               target_file="${CUSTOM_FILES[$found]}" ;;
            2)
               while true; do
                   echo -n "$(tf "Enter new name for the imported manager (e.g. %s-custom): " "$name")"
                   read -r new_name
                   new_name=$(echo "$new_name" | xargs)
                   [[ -z "$new_name" ]] && continue

                   local j dup=false
                   for ((j=0; j<${#CUSTOM_NAMES[@]}; j++)); do
                       if [[ "${CUSTOM_NAMES[$j],,}" == "${new_name,,}" ]]; then
                           dup=true
                           break
                       fi
                   done
                   if [[ "$dup" == true ]]; then
                       ui_error "$(tf "Manager '%s' also exists. Try another name." "$new_name")"
                   else
                       name="$new_name"
                       target_file="$target_dir/${name// /_}.conf"
                       ui_warn "$(t "Note: Renaming the manager creates a separate entry, which might cause duplicates if they manage the same packages.")"
                       break
                   fi
               done ;;
            *) ui_info "$(tf "Skipping '%s' import." "$name")"
               return 0 ;;
        esac
    fi

    local show_emoji="$emoji"; [[ -z "$show_emoji" ]] && show_emoji="📦"
    local show_ac
    show_ac="$(t "Follow global")"
    [[ "$auto_confirm" == "true" ]] && show_ac="$(t "ON unless forced")"
    [[ "$auto_confirm" == "false" ]] && show_ac="$(t "OFF unless forced")"
    local lbl_none
    lbl_none="$(t "(none)")"
    local lbl_standalone
    lbl_standalone="$(t "(standalone)")"
    local lbl_none_always
    lbl_none_always="$(t "(none - always runs)")"

    echo -e "\n📋 $(t "Importing package manager:")"
    echo -e "   $(t "Name:")           $name"
    echo -e "   $(t "Emoji:")          $(e $show_emoji)"
    echo -e "   $(t "Requires:")       ${requires_cmd:-$lbl_none}"
    echo -e "   $(t "Priority:")       $priority"
    echo -e "   $(t "Group:")          ${target_group:-$lbl_standalone}"
    echo -e "   $(t "Check:")          ${check_cmd:-$lbl_none_always}"
    echo -e "   $(t "Update:")         $update_cmd"
    echo -e "   $(t "Flags:")          ${flags:-$lbl_none}"
    echo -e "   $(t "Auto-Confirm:")   $show_ac"
    local show_confirm_flag="${flags_auto_confirm:-$lbl_none}"
    [[ "$flags_auto_confirm" == "none" ]] && show_confirm_flag="$(t "none (non-interactive)")"
    echo -e "   $(t "Confirm Flag:")   $show_confirm_flag"
    echo -e "   $(t "Interactive:")    ${flags_interactive:-$lbl_none}"
    echo -e "   $(t "Override:")       ${flags_override:-$lbl_none}"
    echo -e "   $(t "Color Flag:")     ${color_flag:-$lbl_none}"
    echo -e "   $(t "Exclude Flag:")   ${exclude_flag:-$lbl_none}"
    echo ""

    read -p "$(t "Install this manager? [Y/n]: ")" p
    if [[ "$p" =~ ^[Nn]$ ]]; then
        ui_info "$(t "Cancelled.")"
        return 0
    fi

    save_custom_manager "$name" "$emoji" "$check_cmd" "$update_cmd" \
        "$flags_auto_confirm" "$flags_interactive" "$flags_override" \
        "$enabled" "$target_file" "$requires_cmd" "$priority" \
        "$flags" "$auto_confirm" "$color_flag" \
        "$exclude_flag" "$exclude_join" "$exclude_hold_cmd" "$exclude_unhold_cmd" \
        "$check_exit_code" "$check_filter" "$check_timeout_fb" \
        "$post_update_msg_id" "$post_update_msg" \
        "$check_dep_bin" "$check_dep_cmd" \
        "$probe_cmd" "$lock_file" "$stall_timeout"
    _reset_mgr_probe_cache
    ui_ok "$(tf "Package manager '%s' imported successfully!" "$name")"
}

get_active_managers_summary() {
    load_custom_managers
    local groups
    mapfile -t groups < <(get_all_groups)
    local out=""
    local g i rank=0
    for g in "${groups[@]}"; do
        ((++rank))
        local grp_enabled="${GROUP_ENABLED[$g]:-true}"
        local grp_pri
        grp_pri=$(get_group_priority "$g")
        local g_indices=()
        mapfile -t g_indices < <(_get_group_manager_indices "$g")
        local best_name="" best_pri=""
        local standbys=()
        for i in "${g_indices[@]}"; do
            [[ -z "$i" ]] && continue
            [[ "${CUSTOM_ENABLEDS[$i]}" != "true" ]] && continue
            _is_mgr_available "$i" || continue
            local pri="${CUSTOM_PRIORITIES[$i]:-0}"
            if [[ -z "$best_name" ]]; then
                best_name="${CUSTOM_NAMES[$i]}"
                best_pri="$pri"
            else
                standbys+=("${CUSTOM_NAMES[$i]} [P:$pri]")
            fi
        done
        local grp_col
        grp_col=$(printf "#%-2d %-12s (P:%-3s)" "$rank" "[$g]" "$grp_pri")
        local sym_pause="||" sym_star="*" sym_none="x"
        [[ "$USE_EMOJI" == true ]] && sym_pause="⏸" sym_star="★" sym_none="✖"
        if [[ "$grp_enabled" != "true" ]]; then
            out+="  $grp_col → $sym_pause $(t "[Group Disabled]")\n"
        elif [[ -n "$best_name" ]]; then
            local sb_str=""
            if [[ ${#standbys[@]} -gt 0 ]]; then
                local sb_joined
                printf -v sb_joined "%s, " "${standbys[@]}"
                sb_str="  $(tf "(standby: %s)" "${sb_joined%, }")"
            fi
            out+="  $grp_col → $sym_star $best_name [P:$best_pri]$sb_str\n"
        else
            out+="  $grp_col → $sym_none $(t "[No available manager]")\n"
        fi
    done

    local solo_active=()
    for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
        [[ -n "${CUSTOM_GROUPS[$i]}" ]] && continue
        [[ "${CUSTOM_ENABLEDS[$i]}" != "true" ]] && continue
        _is_mgr_available "$i" || continue
        solo_active+=("${CUSTOM_NAMES[$i]}")
    done
    if [[ ${#solo_active[@]} -gt 0 ]]; then
        local solo_joined sym_star="*"
        [[ "$USE_EMOJI" == true ]] && sym_star="★"
        printf -v solo_joined "%s, " "${solo_active[@]}"
        out+="  •   $(t "[standalone]")         → $sym_star ${solo_joined%, }\n"
    fi
    printf "%b" "$out"
}

browse_catalog_menu() {
    local cat_dir
    cat_dir=$(get_catalog_dir)
    if [[ -z "$cat_dir" || ! -d "$cat_dir" ]]; then
        ui_error "$(t "Catalog directory not found.")"
        return 1
    fi

    while true; do
        local menu_items=()
        while IFS= read -r conf; do
            [[ ! -f "$conf" ]] && continue
            local fname="${conf##*/}"
            local gdir="${conf%/*}"
            local gname="${gdir##*/}"
            [[ "$gname" == "managers" ]] && gname=""
            local mname="" req="" probe_cmd="" key val
            while IFS='=' read -r key val || [[ -n "$key" ]]; do
                [[ -z "$key" || "$key" == \#* ]] && continue
                key="${key#"${key%%[![:space:]]*}"}"; key="${key%"${key##*[![:space:]]}"}"
                val="${val#"${val%%[![:space:]]*}"}"; val="${val%"${val##*[![:space:]]}"}"
                key="${key%$'\r'}"; val="${val%$'\r'}"
                case "$key" in
                    NAME) mname="$val" ;;
                    REQUIRES_CMD) req="$val" ;;
                    REQUIRES_BIN) [[ -z "$req" ]] && req="$val" ;;
                    PROBE_ACTIVE_CMD) probe_cmd="$val" ;;
                esac
            done < "$conf"

            local status_tag
            status_tag="$(t "[Not installed]")"
            local enrolled_file="$CUSTOM_DIR/$gname/$fname"
            [[ -z "$gname" ]] && enrolled_file="$CUSTOM_DIR/$fname"

            if [[ -e "$enrolled_file" ]]; then
                if [[ -L "$enrolled_file" ]]; then
                    status_tag="$(t "[Active - Enrolled]")"
                else
                    status_tag="$(t "[Active - Custom]")"
                fi
            elif [[ -z "$req" ]] || command -v "$req" >/dev/null 2>&1; then
                if [[ -z "$probe_cmd" ]] || eval "$probe_cmd" >/dev/null 2>&1; then
                    status_tag="$(t "[Available on system]")"
                fi
            fi

            menu_items+=("$(e 📦)${mname:-$fname} ($gname) $status_tag"$'\t'"$conf")
        done < <(find "$cat_dir" -type f -name "*.conf" | sort)

        menu_items+=("---"$'\t'"sep")
        menu_items+=("$(e 🔙)$(t "Back")"$'\t'"back")

        local sel
        sel=$(printf "%s\n" "${menu_items[@]}" | \
            _PV_BACK="$(t "Return to previous menu.")" \
            _PV_SEP="$(t "Select a recipe above.")" \
            _PV_HDR="$(ui_heading "" "$(t "Recipe Details:")")" \
            fzf --height 20 --reverse \
            --delimiter=$'\t' --with-nth=1 \
            --header "$(t "--- Official Manager Catalog ---")" \
            --preview 'case {2} in
                back) printf "%s\n" "$_PV_BACK" ;;
                sep) printf "%s\n" "$_PV_SEP" ;;
                *)
                    if [ -f {2} ]; then
                        printf "%s\n" "$_PV_HDR"
                        cat {2}
                    fi
                    ;;
            esac' --preview-window=right:55%:wrap)

        [[ -z "$sel" || "$sel" == *$'\t'back ]] && return 0

        local chosen_conf="${sel#*$'\t'}"
        [[ -z "$chosen_conf" || "$chosen_conf" == "sep" || ! -f "$chosen_conf" ]] && continue

        local fname="${chosen_conf##*/}"
        local gname
        gname=$(basename "$(dirname "$chosen_conf")")
        [[ "$gname" == "managers" ]] && gname=""
        local dest="$CUSTOM_DIR/$gname/$fname"
        [[ -z "$gname" ]] && dest="$CUSTOM_DIR/$fname"

        if [[ -e "$dest" ]]; then
            local act
            act=$(printf "%s\n" \
                "remove"$'\t'"$(e ❌)$(t "Remove / Un-enroll from Advance")" \
                "back"$'\t'"$(e 🔙)$(t "Back")" | \
                fzf --height 8 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(tf "Manager '%s' is currently active" "$fname")")
            if [[ "${act%%$'\t'*}" == "remove" ]]; then
                rm -f "$dest"
                ui_ok "$(tf "Un-enrolled %s." "$fname")"
            fi
        else
            local act
            act=$(printf "%s\n" \
                "enroll"$'\t'"$(e ➕)$(t "Enroll into Advance (symlink to catalog)")" \
                "back"$'\t'"$(e 🔙)$(t "Back")" | \
                fzf --height 8 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(tf "Catalog Manager: %s" "$fname")")
            if [[ "${act%%$'\t'*}" == "enroll" ]]; then
                mkdir -p "$(dirname "$dest")"
                ln -sf "$chosen_conf" "$dest"
                ui_ok "$(tf "Enrolled %s successfully!" "$fname")"
            fi
        fi
    done
}

# Helper: Infer required binary from an update command
# Strips leading wrappers (sudo, doas, pkexec, env, nice), environment variables, and flags
_infer_required_binary() {
    local cmd="$1"
    local -a words
    read -r -a words <<< "$cmd"
    local bin=""
    local i
    for ((i=0; i<${#words[@]}; i++)); do
        local w="${words[$i]}"
        # Skip yes | prefix if present (including args like yes y | or yes "y" |)
        if [[ "$w" == "yes" ]]; then
            local p_idx=-1
            local j
            for ((j=i+1; j<${#words[@]} && j<=i+4; j++)); do
                if [[ "${words[$j]}" == "|" ]]; then
                    p_idx=$j
                    break
                fi
            done
            if [[ $p_idx -ge 0 ]]; then
                i=$p_idx
                continue
            fi
        fi
        # Strip path and quotes to identify wrapper basename
        local base_w="${w##*/}"
        base_w="${base_w%.exe}"
        base_w="${base_w//[\"\'\`]/}"
        # Skip privilege escalation, environment, and process wrappers
        if [[ "$base_w" =~ ^(sudo|doas|pkexec|env|nice|ionice|nohup|eatmydata)$ ]]; then
            continue
        fi
        # Skip environment variable assignments (e.g. FOO=bar)
        if [[ "$w" =~ ^[A-Za-z_][A-Za-z0-9_]*=.*$ ]]; then
            continue
        fi
        # Skip standalone option terminator --
        if [[ "$w" == "--" ]]; then
            continue
        fi
        # Skip wrapper flags (both short and long, e.g. -E, -u root, --user=root, --preserve-env)
        if [[ "$w" =~ ^--?[a-zA-Z0-9_-]+(=.*)?$ ]]; then
            if [[ "$w" =~ ^(-[ugphaCnc]|--(user|group|prompt|directory|class|priority))$ && $((i+1)) -lt ${#words[@]} ]]; then
                ((i++))
            fi
            continue
        fi
        # Strip path, optional .exe suffix, and any residual quotes
        bin="${w##*/}"
        bin="${bin%.exe}"
        bin="${bin//[\"\'\`]/}"
        break
    done
    echo "$bin"
}

# Helper: Interactive preset selector for confirmation mode
# Sets SEL_AUTO_CONFIRM, SEL_INTERACTIVE, and SEL_AUTO_CONFIRM_MODE
_select_confirm_mode() {
    local cur_ac="$1"
    local cur_int="$2"

    local cur_label
    cur_label="$(t "none")"
    if [[ "$cur_ac" == "none" ]]; then
        cur_label="$(t "none (already non-interactive)")"
    elif [[ -n "$cur_ac" ]]; then
        cur_label="$cur_ac"
    elif [[ -n "$cur_int" ]]; then
        cur_label="$(tf "interactive (%s)" "$cur_int")"
    fi

    local preset_opts=(
        "y"$'\t'"$(t "-y                                    — Standard yes flag (apt, dnf, flatpak)")"
        "yes"$'\t'"$(t "--yes                                 — Long-form yes flag (conda, etc.)")"
        "noconfirm"$'\t'"$(t "--noconfirm                           — Arch Linux flag (pacman, yay, paru)")"
        "pipe_yes"$'\t'"$(t "yes |                                 — Pipe 'yes' to stdin (tools without CLI flag)")"
        "none"$'\t'"$(t "Already non-interactive (no flag)    — Tool never prompts (brew, snap, cargo)")"
        "custom"$'\t'"$(t "Custom auto-confirm flag...           — Enter a custom confirmation flag")"
        "interactive"$'\t'"$(t "Always interactive / manual prompt    — Never auto-confirm, always prompt user")"
        "clear"$'\t'"$(t "Clear confirmation setting           — No flag configured (warns during run)")"
    )

    local p_choice
    p_choice=$(printf "%s\n" "${preset_opts[@]}" | \
        _PV_Y="$(ui_heading "" "$(t "Auto-Confirm Flag: -y")")"$'\n'"$(t "Used by apt, dnf, flatpak, and many other tools.\nAdvance appends '-y' to automatically accept update prompts during unattended or automatic runs.")" \
        _PV_YES="$(ui_heading "" "$(t "Auto-Confirm Flag: --yes")")"$'\n'"$(t "Used by tools that accept long-form confirmation (e.g. conda, certain CLI utilities).\nAdvance appends '--yes' during automatic runs.")" \
        _PV_NC="$(ui_heading "" "$(t "Auto-Confirm Flag: --noconfirm")")"$'\n'"$(t "Standard for Arch Linux package managers (pacman, yay, paru).\nAdvance appends '--noconfirm' during automatic runs.")" \
        _PV_PIPE="$(ui_heading "" "$(t "Pipe Confirmation: yes |")")"$'\n'"$(t "Pipes 'yes' into standard input for tools that do not support a CLI confirmation flag.\nAdvance executes: yes | <update_cmd>.")" \
        _PV_NONE="$(ui_heading "" "$(t "Non-Interactive: none")")"$'\n'"$(t "For tools that run without prompting for confirmation (e.g. Homebrew, Snap, Cargo).\nAdvance will not append any confirmation flag and will not warn about missing flags.")" \
        _PV_CUST="$(ui_heading "" "$(t "Custom Confirmation Flag")")"$'\n'"$(t "Specify any other auto-confirm flag or prefix required by your package manager.")" \
        _PV_INT="$(ui_heading "" "$(t "Interactive / Manual Confirmation")")"$'\n'"$(t "Disables auto-confirm for this manager so you are always prompted manually before packages are installed.\nOptionally sets an interactive flag (e.g. --interactive) for manual mode.")" \
        _PV_CLR="$(ui_heading "" "$(t "Clear Confirmation Setting")")"$'\n'"$(t "Removes any auto-confirm or interactive flag.\nAdvance will warn that no auto-confirm flag is configured during automatic runs.")" \
        fzf --height 16 --reverse --delimiter=$'\t' --with-nth=2.. \
        --header "$(tf "--- Confirmation Mode (Current: %s) ---" "$cur_label")" \
        --preview 'case {1} in
            y) printf "%b\n" "$_PV_Y" ;;
            yes) printf "%b\n" "$_PV_YES" ;;
            noconfirm) printf "%b\n" "$_PV_NC" ;;
            pipe_yes) printf "%b\n" "$_PV_PIPE" ;;
            none) printf "%b\n" "$_PV_NONE" ;;
            custom) printf "%b\n" "$_PV_CUST" ;;
            interactive) printf "%b\n" "$_PV_INT" ;;
            clear) printf "%b\n" "$_PV_CLR" ;;
        esac' --preview-window=right:50%:wrap)

    [[ -z "$p_choice" ]] && return 1
    local p_key="${p_choice%%$'\t'*}"

    if [[ "$p_key" == "y" ]]; then
        SEL_AUTO_CONFIRM="-y"
        SEL_INTERACTIVE=""
        SEL_AUTO_CONFIRM_MODE=""
    elif [[ "$p_key" == "yes" ]]; then
        SEL_AUTO_CONFIRM="--yes"
        SEL_INTERACTIVE=""
        SEL_AUTO_CONFIRM_MODE=""
    elif [[ "$p_key" == "noconfirm" ]]; then
        SEL_AUTO_CONFIRM="--noconfirm"
        SEL_INTERACTIVE=""
        SEL_AUTO_CONFIRM_MODE=""
    elif [[ "$p_key" == "pipe_yes" ]]; then
        SEL_AUTO_CONFIRM="yes |"
        SEL_INTERACTIVE=""
        SEL_AUTO_CONFIRM_MODE=""
    elif [[ "$p_key" == "none" ]]; then
        SEL_AUTO_CONFIRM="none"
        SEL_INTERACTIVE=""
        SEL_AUTO_CONFIRM_MODE=""
    elif [[ "$p_key" == "custom" ]]; then
        echo -n "$(t "Enter custom auto-confirm flag or prefix: ")"
        local cust
        read -r cust
        cust=$(trim "$cust")
        if [[ "$cust" == "none" || "$cust" == "clear" || "$cust" == "-" ]]; then
            SEL_AUTO_CONFIRM=""
            SEL_INTERACTIVE=""
            SEL_AUTO_CONFIRM_MODE=""
        elif [[ -n "$cust" ]]; then
            SEL_AUTO_CONFIRM="$cust"
            SEL_INTERACTIVE=""
            SEL_AUTO_CONFIRM_MODE=""
        elif [[ -n "$cur_ac" ]]; then
            SEL_AUTO_CONFIRM="$cur_ac"
            SEL_INTERACTIVE=""
            SEL_AUTO_CONFIRM_MODE=""
        else
            SEL_AUTO_CONFIRM=""
            SEL_INTERACTIVE=""
            SEL_AUTO_CONFIRM_MODE=""
        fi
    elif [[ "$p_key" == "interactive" ]]; then
        local _lbl_none
        _lbl_none="$(t "(none)")"
        echo -n "$(tf "Enter manual interactive flag (leave empty if tool prompts by default, 'none' to clear) [current: %s]: " "${cur_int:-$_lbl_none}")"
        local int_flag
        read -r int_flag
        int_flag=$(trim "$int_flag")
        if [[ "$int_flag" == "none" || "$int_flag" == "clear" || "$int_flag" == "-" ]]; then
            SEL_INTERACTIVE=""
        elif [[ -n "$int_flag" ]]; then
            SEL_INTERACTIVE="$int_flag"
        elif [[ -n "$cur_int" ]]; then
            SEL_INTERACTIVE="$cur_int"
        else
            SEL_INTERACTIVE=""
        fi
        SEL_AUTO_CONFIRM=""
        SEL_AUTO_CONFIRM_MODE="false"
    elif [[ "$p_key" == "clear" ]]; then
        SEL_AUTO_CONFIRM=""
        SEL_INTERACTIVE=""
        SEL_AUTO_CONFIRM_MODE=""
    fi
    return 0
}

# Helper: Guided FZF selector for Check Updates mode
# Sets SEL_CHECK_CMD, SEL_CHECK_EXIT_CODE, SEL_CHECK_FILTER in caller scope
_select_check_mode() {
    local cur_check="$1"
    local cur_exit="$2"
    local cur_filter="$3"

    local check_presets=(
        "always"$'\t'"$(t "⚡ Always Run (No Check Command)    — Always execute update command directly")"
        "output"$'\t'"$(t "📋 Output-Based Check Command       — Updates available when command prints output lines")"
        "exit_code"$'\t'"$(t "🔢 Exit-Code Check Command          — Updates available when command returns a specific exit code (e.g. 100)")"
    )

    local c_choice
    c_choice=$(printf "%s\n" "${check_presets[@]}" | \
        _PV_ALWAYS="$(ui_heading "" "$(t "Mode: Always Run (No Pre-Check)")")"$'\n'"$(t "• Advance skips the pre-update check for this manager and always executes its Update Command.\n• Best for: self-updating binaries (e.g. rustup update), custom git-pull scripts, or fast idempotent commands.\n• Saves: CHECK_CMD=(empty)")" \
        _PV_OUTPUT="$(ui_heading "" "$(t "Mode: Output-Based Check Command")")"$'\n'"$(t "• Advance runs the Check Command with a 15s timeout before updating.\n• If the command prints any lines to stdout (after optional noise filtering), updates are marked as available.\n• If stdout is empty, the manager is skipped as Up to Date.\n\nCommon Examples:\n  • Arch / Pacman:   checkupdates\n  • Flatpak:         flatpak remote-ls --updates\n  • NPM:             npm outdated -g\n  • Homebrew:        brew outdated\n  • Snap:            snap refresh --list")" \
        _PV_EXIT="$(ui_heading "" "$(t "Mode: Exit-Code Check Command")")"$'\n'"$(t "• Some package managers signal available updates via a specific non-zero exit code (such as 100 in DNF).\n• Advance runs the Check Command and treats either that exit code or non-empty output as updates available.\n\nCommon Example:\n  • Fedora DNF:      dnf check-update  (Exit Code: 100)")" \
        fzf --height 12 --reverse --delimiter=$'\t' --with-nth=2.. \
        --header "$(t "--- Select Update Check Mode ---")" \
        --preview 'case {1} in
            always) printf "%b\n" "$_PV_ALWAYS" ;;
            output) printf "%b\n" "$_PV_OUTPUT" ;;
            exit_code) printf "%b\n" "$_PV_EXIT" ;;
        esac' --preview-window=right:58%:wrap)

    [[ -z "$c_choice" ]] && return 1
    local c_key="${c_choice%%$'\t'*}"
    local _lbl_none
    _lbl_none="$(t "(none)")"

    if [[ "$c_key" == "always" ]]; then
        SEL_CHECK_CMD=""
        SEL_CHECK_EXIT_CODE=""
        SEL_CHECK_FILTER=""
    elif [[ "$c_key" == "output" ]]; then
        printf '%s\n' "$(t "Enter command that lists available updates to stdout (e.g. 'flatpak remote-ls --updates', 'npm outdated -g'):")"
        echo -n "$(tf "Check Command [current: %s]: " "${cur_check:-$_lbl_none}")"
        local r_chk
        read -r r_chk
        r_chk=$(trim "$r_chk")
        if [[ "$r_chk" == "none" || "$r_chk" == "clear" || "$r_chk" == "-" ]]; then
            SEL_CHECK_CMD=""
        elif [[ -n "$r_chk" ]]; then
            SEL_CHECK_CMD="$r_chk"
        else
            SEL_CHECK_CMD="$cur_check"
        fi
        SEL_CHECK_EXIT_CODE=""
        SEL_CHECK_FILTER="$cur_filter"
    elif [[ "$c_key" == "exit_code" ]]; then
        printf '%s\n' "$(t "Enter check command (e.g. 'dnf check-update'):")"
        echo -n "$(tf "Check Command [current: %s]: " "${cur_check:-$_lbl_none}")"
        local r_chk
        read -r r_chk
        r_chk=$(trim "$r_chk")
        if [[ -n "$r_chk" && "$r_chk" != "none" && "$r_chk" != "clear" && "$r_chk" != "-" ]]; then
            SEL_CHECK_CMD="$r_chk"
        else
            SEL_CHECK_CMD="$cur_check"
        fi
        echo -n "$(tf "Enter exit code that signals updates are available [default: %s]: " "${cur_exit:-100}")"
        local r_code
        read -r r_code
        r_code=$(trim "$r_code")
        if [[ -z "$r_code" ]]; then
            SEL_CHECK_EXIT_CODE="${cur_exit:-100}"
        elif [[ "$r_code" =~ ^[0-9]+$ ]]; then
            SEL_CHECK_EXIT_CODE="$r_code"
        else
            ui_warn "$(t "Invalid exit code; using 100.")"
            SEL_CHECK_EXIT_CODE="100"
        fi
        SEL_CHECK_FILTER="$cur_filter"
    fi
    return 0
}

# Helper: Live test of a manager's check command and survey filters
_test_check_cmd_live() {
    local m_name="$1"
    local c_cmd="$2"
    local c_exit="$3"
    local c_filter="$4"
    local c_fb="$5"
    local req_bin="$6"

    echo ""
    echo -e "${C_BOLD}$(tf "=== Testing Check Command for '%s' ===" "$m_name")${C_RESET}"
    if [[ -z "$c_cmd" ]]; then
        ui_info "$(t "Mode is set to 'Always Run' (no check command configured).")"
        ui_ok "$(t "Verdict: Manager will always execute during updates.")"
        echo -e "\n$(t "Press Enter to return...")"
        read -r
        return 0
    fi

    echo -e "  $(t "Command:")       ${C_CYAN}$c_cmd${C_RESET}"
    [[ -n "$c_exit" ]] && echo -e "  $(t "Updates Code:")  $c_exit"
    [[ -n "$c_filter" ]] && echo -e "  $(t "Noise Filter:")  $c_filter"
    printf '%s\n' "$(t "Running check (15s timeout)...")"

    local out exit_code
    out=$(timeout 15s bash -c "$c_cmd" 2>/dev/null)
    exit_code=$?
    echo -e "  $(t "Raw Exit Code:") $exit_code"

    if [[ -n "$c_exit" && $exit_code -eq "$c_exit" ]]; then
        [[ -z "$out" ]] && out="$(tf "updates available (matched exit code %s)" "$c_exit")"
        exit_code=0
    fi

    if [[ -n "$c_filter" && -n "$out" ]]; then
        out=$(echo "$out" | grep -vE "$c_filter")
    fi

    if [[ $exit_code -eq 124 ]]; then
        ui_warn "$(t "Check command timed out after 15s.")"
        if [[ -n "$c_fb" ]]; then
            local fb_cmd="${c_fb//\$REQUIRES_CMD/$req_bin}"
            echo -e "  $(t "Running Fallback:") ${C_CYAN}$fb_cmd${C_RESET}"
            out=$(eval "$fb_cmd" 2>/dev/null)
            exit_code=$?
        fi
    fi

    if [[ -n "$out" ]]; then
        local line_cnt
        line_cnt=$(printf "%s\n" "$out" | grep -c .)
        ui_ok "$(tf "Verdict: Update available (%s line(s) detected)" "$line_cnt")"
        printf '%s\n' "$(t "── Filtered Output Preview (up to 10 lines) ──")"
        printf "%s\n" "$out" | head -n 10
    elif [[ $exit_code -ne 124 ]]; then
        ui_ok "$(t "Verdict: Up to date (no updates detected)")"
    fi
    echo -e "\n$(t "Press Enter to return...")"
    read -r
}

# Interactive submenu for Check Updates & Survey configuration
# Uses caller variables: name, check_cmd, check_exit_code, check_filter, check_timeout_fb, check_dep_bin, check_dep_cmd, requires_cmd
# If $1 == "live", persists changes immediately via _save_current_mgr & _refresh_found
_edit_check_settings_menu() {
    local mode="${1:-wizard}"
    local _lbl_none _lbl_always _lbl_std
    _lbl_none="$(t "(none)")"
    _lbl_always="$(t "(Always Runs — no check command)")"
    _lbl_std="$(t "(standard: non-empty output)")"
    while true; do
        local chk_disp="${check_cmd:-$_lbl_always}"
        local code_disp="${check_exit_code:-$_lbl_std}"
        local filt_disp="${check_filter:-$_lbl_none}"
        local fb_disp="${check_timeout_fb:-$_lbl_none}"
        local dep_disp="${check_dep_bin:-$_lbl_none}"
        [[ -n "$check_dep_bin" && -n "$check_dep_cmd" ]] && dep_disp="$check_dep_bin ($check_dep_cmd)"

        local chk_menu=(
            "preset"$'\t'"$(e 🧭)$(t "Select Check Mode Preset      (Guided Wizard)")"
            "cmd"$'\t'"$(e 🔎)$(tf "Check Updates Command         (Currently: %s)" "$chk_disp")"
            "exit_code"$'\t'"$(e 🔢)$(tf "Updates Exit Code Quirk       (Currently: %s)" "$code_disp")"
            "filter"$'\t'"$(e 🧹)$(tf "Output Noise Filter Regex     (Currently: %s)" "$filt_disp")"
            "fallback"$'\t'"$(e ⏱️)$(tf "Timeout Fallback Command      (Currently: %s)" "$fb_disp")"
            "dep"$'\t'"$(e 📦)$(tf "Helper Dependency Binary      (Currently: %s)" "$dep_disp")"
            "test"$'\t'"$(e 🧪)$(t "Test Check Command Now        (Run live & preview result)")"
            "sep"$'\t'"---"
            "back"$'\t'"$(e 🔙)$(t "Back")"
        )

        local c_pick
        c_pick=$(printf "%s\n" "${chk_menu[@]}" | \
            _PV_PRESET="$(ui_heading "🧭" "$(t "Select Check Mode Preset")")"$'\n'"$(t "Choose between:\n• Always Run (no check command)\n• Output-Based Check Command (e.g. checkupdates, flatpak remote-ls --updates)\n• Exit-Code Check Command (e.g. dnf check-update with exit code 100)")" \
            _PV_CMD="$(ui_heading "🔎" "$(t "Check Updates Command (CHECK_CMD)")")"$'\n'"$(t "Command executed during the survey phase (advance --check or before updates).\n\n• If empty, Advance always runs the update command.\n• If set, Advance runs this command (15s timeout) and checks whether it produces output.")" \
            _PV_EXIT="$(ui_heading "🔢" "$(t "Updates Exit Code Quirk (CHECK_UPDATES_EXIT_CODE)")")"$'\n'"$(t "Optional non-zero exit code that signals updates are available even if output is empty.\n\n• Example: DNF returns exit code 100 when updates are available.")" \
            _PV_FILT="$(ui_heading "🧹" "$(t "Output Noise Filter Regex (CHECK_FILTER_PATTERN)")")"$'\n'"$(t "Extended regular expression (grep -vE) used to strip header lines or status banners from CHECK_CMD output so they are not mistaken for available package updates.\n\n• Example (APT): ^Listing\n• Example (Cargo): Polling registry|^Package|^[[:space:]]*\$|[[:space:]]No[[:space:]]*\$")" \
            _PV_FB="$(ui_heading "⏱️" "$(t "Timeout Fallback Command (CHECK_TIMEOUT_FALLBACK)")")"$'\n'"$(t "Optional fast offline fallback command executed if CHECK_CMD times out after 15 seconds.\n\n• Example (Arch): \$REQUIRES_CMD -Qu")" \
            _PV_DEP="$(ui_heading "📦" "$(t "Helper Dependency (CHECK_DEP_BIN / CHECK_DEP_INSTALL_CMD)")")"$'\n'"$(t "Optional helper binary required by CHECK_CMD (e.g. checkupdates from pacman-contrib) and the command to auto-install it if missing.")" \
            _PV_TEST="$(ui_heading "🧪" "$(t "Test Check Command Now")")"$'\n'"$(t "Executes your configured Check Command right now with a 15s timeout, applies your Exit Code and Noise Filter settings, and shows whether Advance detects available updates.")" \
            _PV_DEF="$(t "Select an option to configure how Advance checks for updates.")" \
            fzf --height 18 --reverse --delimiter=$'\t' --with-nth=2.. \
            --header "$(tf "--- Check Updates & Survey Settings: %s ---" "$name")" \
            --preview 'case {1} in
                preset) printf "%b\n" "$_PV_PRESET" ;;
                cmd) printf "%b\n" "$_PV_CMD" ;;
                exit_code) printf "%b\n" "$_PV_EXIT" ;;
                filter) printf "%b\n" "$_PV_FILT" ;;
                fallback) printf "%b\n" "$_PV_FB" ;;
                dep) printf "%b\n" "$_PV_DEP" ;;
                test) printf "%b\n" "$_PV_TEST" ;;
                *) printf "%b\n" "$_PV_DEF" ;;
            esac' --preview-window=right:55%:wrap)

        local c_key="${c_pick%%$'\t'*}"
        [[ -z "$c_key" || "$c_key" == "back" ]] && break

        if [[ "$c_key" == "preset" ]]; then
            if _select_check_mode "$check_cmd" "$check_exit_code" "$check_filter"; then
                check_cmd="$SEL_CHECK_CMD"
                check_exit_code="$SEL_CHECK_EXIT_CODE"
                check_filter="$SEL_CHECK_FILTER"
                if [[ "$mode" == "live" ]]; then
                    _save_current_mgr
                    _refresh_found
                fi
                ui_ok "$(t "Check mode updated.")"
            fi
        elif [[ "$c_key" == "cmd" ]]; then
            local _lbl_always_short
            _lbl_always_short="$(t "(always runs)")"
            printf '%s\n' "$(t "Enter check command to detect available updates ('none' or 'clear' for Always Run, press Enter to keep):")"
            echo -n "$(tf "Check Command [current: %s]: " "${check_cmd:-$_lbl_always_short}")"
            local r_chk
            read -r r_chk
            r_chk=$(trim "$r_chk")
            if [[ "$r_chk" == "none" || "$r_chk" == "-" || "$r_chk" == "clear" ]]; then
                check_cmd=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Check command cleared (manager will always run).")"
            elif [[ -n "$r_chk" ]]; then
                check_cmd="$r_chk"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Check command updated.")"
            fi
        elif [[ "$c_key" == "exit_code" ]]; then
            printf '%s\n' "$(t "Enter exit code that indicates updates are available (e.g. 100 for DNF, 'none' to clear):")"
            echo -n "$(tf "Updates Exit Code [current: %s]: " "${check_exit_code:-$_lbl_none}")"
            local r_code
            read -r r_code
            r_code=$(trim "$r_code")
            if [[ "$r_code" == "none" || "$r_code" == "-" || "$r_code" == "clear" ]]; then
                check_exit_code=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Updates exit code cleared.")"
            elif [[ "$r_code" =~ ^[0-9]+$ ]]; then
                check_exit_code="$r_code"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(tf "Updates exit code set to %s." "$check_exit_code")"
            elif [[ -n "$r_code" ]]; then
                ui_warn "$(t "Exit code must be a non-negative integer.")"
            fi
        elif [[ "$c_key" == "filter" ]]; then
            printf '%s\n' "$(t "Enter extended regex of lines to ignore in check output (e.g. '^Listing', 'none' to clear):")"
            echo -n "$(tf "Filter Regex [current: %s]: " "${check_filter:-$_lbl_none}")"
            local r_filt
            read -r r_filt
            r_filt=$(trim "$r_filt")
            if [[ "$r_filt" == "none" || "$r_filt" == "-" || "$r_filt" == "clear" ]]; then
                check_filter=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Output noise filter cleared.")"
            elif [[ -n "$r_filt" ]]; then
                check_filter="$r_filt"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Output noise filter updated.")"
            fi
        elif [[ "$c_key" == "fallback" ]]; then
            printf '%s\n' "$(t "Enter fallback command if check exceeds 15s (e.g. '\$REQUIRES_CMD -Qu', 'none' to clear):")"
            echo -n "$(tf "Timeout Fallback [current: %s]: " "${check_timeout_fb:-$_lbl_none}")"
            local r_fb
            read -r r_fb
            r_fb=$(trim "$r_fb")
            if [[ "$r_fb" == "none" || "$r_fb" == "-" || "$r_fb" == "clear" ]]; then
                check_timeout_fb=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Timeout fallback cleared.")"
            elif [[ -n "$r_fb" ]]; then
                check_timeout_fb="$r_fb"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Timeout fallback updated.")"
            fi
        elif [[ "$c_key" == "dep" ]]; then
            printf '%s\n' "$(t "Enter helper binary required by check command (e.g. 'checkupdates', 'none' to clear):")"
            echo -n "$(tf "Helper Binary [current: %s]: " "${check_dep_bin:-$_lbl_none}")"
            local r_dbin
            read -r r_dbin
            r_dbin=$(trim "$r_dbin")
            if [[ "$r_dbin" == "none" || "$r_dbin" == "-" || "$r_dbin" == "clear" ]]; then
                check_dep_bin=""
                check_dep_cmd=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Helper dependency cleared.")"
            elif [[ -n "$r_dbin" ]]; then
                check_dep_bin="$r_dbin"
                echo -n "$(tf "Enter install command for '%s' [current: %s]: " "$check_dep_bin" "${check_dep_cmd:-$_lbl_none}")"
                local r_dcmd
                read -r r_dcmd
                r_dcmd=$(trim "$r_dcmd")
                [[ -n "$r_dcmd" ]] && check_dep_cmd="$r_dcmd"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Helper dependency updated.")"
            fi
        elif [[ "$c_key" == "test" ]]; then
            _test_check_cmd_live "$name" "$check_cmd" "$check_exit_code" "$check_filter" "$check_timeout_fb" "$requires_cmd"
        fi
    done
}

# Interactive submenu for Advanced Manager Settings (Daemon probe, orphaned lock file, stalled timeout, package hold/unhold, post-update messages)
# Uses caller variables: name, probe_cmd, lock_file, stall_timeout, exclude_hold_cmd, exclude_unhold_cmd, post_update_msg, post_update_msg_id
# If $1 == "live", persists changes immediately via _save_current_mgr & _refresh_found
_edit_advanced_settings_menu() {
    local mode="${1:-wizard}"
    local _lbl_none _lbl_follow _lbl_disabled
    _lbl_none="$(t "(none)")"
    _lbl_follow="$(t "(follow global)")"
    _lbl_disabled="$(t "0s (disabled)")"
    while true; do
        local probe_disp="${probe_cmd:-$_lbl_none}"
        local lock_disp="${lock_file:-$_lbl_none}"
        local stall_disp="${stall_timeout:-$_lbl_follow}"
        [[ "$stall_timeout" == "0" ]] && stall_disp="$_lbl_disabled"
        [[ -n "$stall_timeout" && "$stall_timeout" =~ ^[0-9]+$ && "$stall_timeout" -gt 0 ]] && stall_disp="${stall_timeout}s"
        local hold_disp="${exclude_hold_cmd:-$_lbl_none}"
        local unhold_disp="${exclude_unhold_cmd:-$_lbl_none}"
        local msg_disp="${post_update_msg:-$_lbl_none}"
        local msg_id_disp="${post_update_msg_id:-$_lbl_none}"

        local adv_menu=(
            "probe"$'\t'"$(e 🔌)$(tf "Runtime Service / Daemon Probe  (Currently: %s)" "$probe_disp")"
            "lock"$'\t'"$(e 🔐)$(tf "Orphaned Lock File Path         (Currently: %s)" "$lock_disp")"
            "stall"$'\t'"$(e ⏱️)$(tf "Stalled-Command Timeout         (Currently: %s)" "$stall_disp")"
            "hold"$'\t'"$(e 🔒)$(tf "Package Hold Command            (Currently: %s)" "$hold_disp")"
            "unhold"$'\t'"$(e 🔓)$(tf "Package Unhold Command          (Currently: %s)" "$unhold_disp")"
            "msg"$'\t'"$(e 📢)$(tf "Post-Update Notification Msg    (Currently: %s)" "$msg_disp")"
            "msg_id"$'\t'"$(e 🆔)$(tf "Post-Update Message ID          (Currently: %s)" "$msg_id_disp")"
            "sep"$'\t'"---"
            "back"$'\t'"$(e 🔙)$(t "Back")"
        )

        local a_pick
        a_pick=$(printf "%s\n" "${adv_menu[@]}" | \
            _PV_PROBE="$(ui_heading "🔌" "$(t "Runtime Daemon / Service Probe (PROBE_ACTIVE_CMD)")")"$'\n'"$(t "Command executed by Advance before checking or scheduling updates to verify that a background service or daemon is running.\n\n• If exit code is 0, Advance proceeds with the manager.\n• If non-zero, Advance considers the manager inactive and skips it.\n• Examples:\n    systemctl is-active --quiet docker\n    pgrep -x snapd\n    docker info")" \
            _PV_LOCK="$(ui_heading "🔐" "$(t "Orphaned Lock File Path (LOCK_FILE)")")"$'\n'"$(t "Optional path to an existence-based lock file used by this package manager.\n\n• If an update fails and this file exists, Advance verifies via fuser, lsof, and pgrep whether any process is actively using it.\n• If verified as a stale/orphaned lock (e.g. after a crash or power cut), Advance offers a safe [U] Unlock option in the error recovery menu to remove it and retry.\n• Example:\n    /var/lib/pacman/db.lck")" \
            _PV_STALL="$(ui_heading "⏱️" "$(t "Stalled-Command Inactivity Timeout (STALL_TIMEOUT)")")"$'\n'"$(t "Time in seconds of absolute command inactivity (no output produced) before Advance triggers a stall alert.\n\n• If output stops streaming for this duration, Advance alerts you with an audible bell, desktop notification, and an interactive prompt:\n    [W] Wait (extend time) | [T] Terminate & Escalate | [A] Abort\n• Helps recover automatically or interactively from hung mirrors, stuck downloads, or frozen transactions.\n• Values:\n    • Number in seconds (e.g. 180, 300) or duration (e.g. 3m, 5m)\n    • 0 to disable watchdog for this manager\n    • 'none' or 'clear' to follow global setting\n• Example:\n    180")" \
            _PV_HOLD="$(ui_heading "🔒" "$(t "Package Hold Command (EXCLUDE_HOLD_CMD)")")"$'\n'"$(t "Command template used to temporarily lock or hold packages from updates.\n\n• Package name is appended to the command.\n• Examples:\n    sudo apt-mark hold\n    pacman -D --asdeps")" \
            _PV_UNHOLD="$(ui_heading "🔓" "$(t "Package Unhold Command (EXCLUDE_UNHOLD_CMD)")")"$'\n'"$(t "Command template used to release previously held packages.\n\n• Package name is appended to the command.\n• Examples:\n    sudo apt-mark unhold\n    pacman -D --asexplicit")" \
            _PV_MSG="$(ui_heading "📢" "$(t "Post-Update Notification Message (POST_UPDATE_MSG)")")"$'\n'"$(t "Notice displayed to the user after this package manager completes an update.\n\n• Useful to advise restarting a service, logging out, or rebooting.\n• Example: A new kernel or display driver was updated; reboot recommended.")" \
            _PV_MSGID="$(ui_heading "🆔" "$(t "Post-Update Message ID (POST_UPDATE_MSG_ID)")")"$'\n'"$(t "Unique identifier for this post-update notification message to allow dismissing or tracking.")" \
            _PV_DEF="$(t "Select an advanced setting to configure.")" \
            fzf --height 20 --reverse --delimiter=$'\t' --with-nth=2.. \
            --header "$(tf "--- Advanced Engine Settings: %s ---" "$name")" \
            --preview 'case {1} in
                probe) printf "%b\n" "$_PV_PROBE" ;;
                lock) printf "%b\n" "$_PV_LOCK" ;;
                stall) printf "%b\n" "$_PV_STALL" ;;
                hold) printf "%b\n" "$_PV_HOLD" ;;
                unhold) printf "%b\n" "$_PV_UNHOLD" ;;
                msg) printf "%b\n" "$_PV_MSG" ;;
                msg_id) printf "%b\n" "$_PV_MSGID" ;;
                *) printf "%b\n" "$_PV_DEF" ;;
            esac' --preview-window=right:55%:wrap)

        local a_key="${a_pick%%$'\t'*}"
        [[ -z "$a_key" || "$a_key" == "back" ]] && break

        if [[ "$a_key" == "probe" ]]; then
            printf '%s\n' "$(t "Enter daemon / service check command (e.g. 'systemctl is-active --quiet docker', 'none' to clear):")"
            echo -n "$(tf "Probe Command [current: %s]: " "${probe_cmd:-$_lbl_none}")"
            local r_pr
            read -r r_pr
            r_pr=$(trim "$r_pr")
            if [[ "$r_pr" == "none" || "$r_pr" == "-" || "$r_pr" == "clear" ]]; then
                probe_cmd=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Service probe command cleared.")"
            elif [[ -n "$r_pr" ]]; then
                probe_cmd="$r_pr"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Service probe command updated.")"
            fi
        elif [[ "$a_key" == "lock" ]]; then
            printf '%s\n' "$(t "Enter existence-based lock file path (e.g. '/var/lib/pacman/db.lck', 'none' to clear):")"
            echo -n "$(tf "Lock File [current: %s]: " "${lock_file:-$_lbl_none}")"
            local r_lk
            read -r r_lk
            r_lk=$(trim "$r_lk")
            if [[ "$r_lk" == "none" || "$r_lk" == "-" || "$r_lk" == "clear" ]]; then
                lock_file=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Orphaned lock file path cleared.")"
            elif [[ -n "$r_lk" ]]; then
                lock_file="$r_lk"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Orphaned lock file path updated.")"
            fi
        elif [[ "$a_key" == "stall" ]]; then
            printf '%s\n' "$(t "Enter inactivity timeout in seconds (e.g. '180', '3m', '0' to disable, 'none' to follow global):")"
            echo -n "$(tf "Stalled Timeout [current: %s]: " "$stall_disp")"
            local r_st
            read -r r_st
            r_st=$(trim "$r_st")
            if [[ "$r_st" == "none" || "$r_st" == "-" || "$r_st" == "clear" || "$r_st" == "default" ]]; then
                stall_timeout=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Stalled timeout reset to follow global setting.")"
            elif [[ "$r_st" == "0" || "$r_st" == "off" || "$r_st" == "disable"* ]]; then
                stall_timeout="0"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Stalled timeout disabled (0s) for this manager.")"
            elif [[ -n "$r_st" ]]; then
                local parsed_st
                parsed_st=$(parse_duration "$r_st")
                if [[ "$parsed_st" =~ ^[0-9]+$ && "$parsed_st" -ge 0 ]]; then
                    stall_timeout="$parsed_st"
                    if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                    ui_ok "$(tf "Stalled timeout updated to %ss." "$stall_timeout")"
                else
                    ui_warn "$(t "Invalid duration format. Example: 180s, 3m, 300.")"
                fi
            fi
        elif [[ "$a_key" == "hold" ]]; then
            printf '%s\n' "$(t "Enter package hold command (e.g. 'sudo apt-mark hold', 'none' to clear):")"
            echo -n "$(tf "Hold Command [current: %s]: " "${exclude_hold_cmd:-$_lbl_none}")"
            local r_hold
            read -r r_hold
            r_hold=$(trim "$r_hold")
            if [[ "$r_hold" == "none" || "$r_hold" == "-" || "$r_hold" == "clear" ]]; then
                exclude_hold_cmd=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Package hold command cleared.")"
            elif [[ -n "$r_hold" ]]; then
                exclude_hold_cmd="$r_hold"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Package hold command updated.")"
            fi
        elif [[ "$a_key" == "unhold" ]]; then
            printf '%s\n' "$(t "Enter package unhold command (e.g. 'sudo apt-mark unhold', 'none' to clear):")"
            echo -n "$(tf "Unhold Command [current: %s]: " "${exclude_unhold_cmd:-$_lbl_none}")"
            local r_unhold
            read -r r_unhold
            r_unhold=$(trim "$r_unhold")
            if [[ "$r_unhold" == "none" || "$r_unhold" == "-" || "$r_unhold" == "clear" ]]; then
                exclude_unhold_cmd=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Package unhold command cleared.")"
            elif [[ -n "$r_unhold" ]]; then
                exclude_unhold_cmd="$r_unhold"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Package unhold command updated.")"
            fi
        elif [[ "$a_key" == "msg" ]]; then
            printf '%s\n' "$(t "Enter message displayed after updates run ('none' to clear):")"
            echo -n "$(tf "Post-Update Message [current: %s]: " "${post_update_msg:-$_lbl_none}")"
            local r_msg
            read -r r_msg
            r_msg=$(trim "$r_msg")
            if [[ "$r_msg" == "none" || "$r_msg" == "-" || "$r_msg" == "clear" ]]; then
                post_update_msg=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Post-update message cleared.")"
            elif [[ -n "$r_msg" ]]; then
                post_update_msg="$r_msg"
                if [[ -z "$post_update_msg_id" ]]; then
                    post_update_msg_id="${name,,}_reboot_notice"
                fi
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Post-update message updated.")"
            fi
        elif [[ "$a_key" == "msg_id" ]]; then
            printf '%s\n' "$(t "Enter message ID string (e.g. 'docker_restart_notice', 'none' to clear):")"
            echo -n "$(tf "Message ID [current: %s]: " "${post_update_msg_id:-$_lbl_none}")"
            local r_mid
            read -r r_mid
            r_mid=$(trim "$r_mid")
            if [[ "$r_mid" == "none" || "$r_mid" == "-" || "$r_mid" == "clear" ]]; then
                post_update_msg_id=""
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Post-update message ID cleared.")"
            elif [[ -n "$r_mid" ]]; then
                post_update_msg_id="$r_mid"
                if [[ "$mode" == "live" ]]; then _save_current_mgr; _refresh_found; fi
                ui_ok "$(t "Post-update message ID updated.")"
            fi
        fi
    done
}

# --- PRIORITY & EXECUTION ORDER HELPERS ---

declare -gA _MGR_PROBE_CACHE=()
_reset_mgr_probe_cache() {
    _MGR_PROBE_CACHE=()
}

_is_mgr_available() {
    local idx="$1"
    local req="${CUSTOM_REQUIRES_CMDS[$idx]}"
    local probe="${CUSTOM_PROBE_ACTIVE_CMDS[$idx]}"
    local cache_key="${req}|${probe}"
    if [[ -n "${_MGR_PROBE_CACHE[$cache_key]:-}" ]]; then
        return "${_MGR_PROBE_CACHE[$cache_key]}"
    fi
    if [[ -n "$req" ]] && ! command -v "$req" >/dev/null 2>&1; then
        _MGR_PROBE_CACHE["$cache_key"]=1
        return 1
    fi
    if [[ -n "$probe" ]] && ! eval "$probe" >/dev/null 2>&1; then
        _MGR_PROBE_CACHE["$cache_key"]=1
        return 1
    fi
    _MGR_PROBE_CACHE["$cache_key"]=0
    return 0
}

# Returns manager indices in a group sorted by PRIORITY descending, then NAME ascending
_get_group_manager_indices() {
    local grp="$1"
    local indices=()
    local priorities=()
    local names=()
    local i
    for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
        [[ "${CUSTOM_GROUPS[$i]}" != "$grp" ]] && continue
        indices+=("$i")
        priorities+=("${CUSTOM_PRIORITIES[$i]:-0}")
        names+=("${CUSTOM_NAMES[$i]}")
    done

    local n=${#indices[@]}
    local j tmp
    for ((i=0; i<n-1; i++)); do
        for ((j=0; j<n-i-1; j++)); do
            local p1="${priorities[$j]}"
            local p2="${priorities[$((j+1))]}"
            if [[ $p1 -lt $p2 || ( $p1 -eq $p2 && "${names[$gj]:-${names[$j]}}" > "${names[$((j+1))]}" ) ]]; then
                tmp="${indices[$j]}"; indices[$j]="${indices[$((j+1))]}"; indices[$((j+1))]="$tmp"
                tmp="${priorities[$j]}"; priorities[$j]="${priorities[$((j+1))]}"; priorities[$((j+1))]="$tmp"
                tmp="${names[$j]}"; names[$j]="${names[$((j+1))]}"; names[$((j+1))]="$tmp"
            fi
        done
    done
    [[ ${#indices[@]} -gt 0 ]] && printf "%s\n" "${indices[@]}"
}

# Compute next conflict-free priority in a group ("highest" or "lowest")
_get_next_free_group_priority() {
    local grp="$1"
    local mode="${2:-highest}"
    [[ -z "$grp" ]] && { echo "0"; return 0; }

    local g_indices=()
    mapfile -t g_indices < <(_get_group_manager_indices "$grp")
    if [[ ${#g_indices[@]} -eq 0 ]]; then
        echo "10"
        return 0
    fi

    if [[ "$mode" == "lowest" ]]; then
        local last_idx="${g_indices[$((${#g_indices[@]} - 1))]}"
        local min_p="${CUSTOM_PRIORITIES[$last_idx]:-10}"
        local cand=$((min_p - 10))
        [[ $cand -lt 1 && $min_p -gt 1 ]] && cand=1
        [[ $cand -eq $min_p ]] && cand=$((min_p - 1))
        echo "$cand"
    else
        local first_idx="${g_indices[0]}"
        local max_p="${CUSTOM_PRIORITIES[$first_idx]:-0}"
        local cand=$((max_p + 10))
        [[ $cand -le 0 ]] && cand=10
        echo "$cand"
    fi
}

_save_mgr_by_idx() {
    local idx="$1"
    local new_pri="${2:-${CUSTOM_PRIORITIES[$idx]}}"
    CUSTOM_PRIORITIES[$idx]="$new_pri"
    save_custom_manager \
        "${CUSTOM_NAMES[$idx]}" \
        "${CUSTOM_EMOJIS[$idx]}" \
        "${CUSTOM_CHECKS[$idx]}" \
        "${CUSTOM_UPDATES[$idx]}" \
        "${CUSTOM_FLAGS_AUTO_CONFIRMS[$idx]}" \
        "${CUSTOM_FLAGS_INTERACTIVES[$idx]}" \
        "${CUSTOM_FLAGS_OVERRIDES[$idx]}" \
        "${CUSTOM_ENABLEDS[$idx]}" \
        "${CUSTOM_FILES[$idx]}" \
        "${CUSTOM_REQUIRES_CMDS[$idx]}" \
        "$new_pri" \
        "${CUSTOM_FLAGS[$idx]}" \
        "${CUSTOM_AUTO_CONFIRMS[$idx]}" \
        "${CUSTOM_COLOR_FLAGS[$idx]}" \
        "${CUSTOM_EXCLUDE_FLAGS[$idx]}" \
        "${CUSTOM_EXCLUDE_JOINS[$idx]}" \
        "${CUSTOM_EXCLUDE_HOLD_CMDS[$idx]}" \
        "${CUSTOM_EXCLUDE_UNHOLD_CMDS[$idx]}" \
        "${CUSTOM_CHECK_UPDATES_EXIT_CODES[$idx]}" \
        "${CUSTOM_CHECK_FILTER_PATTERNS[$idx]}" \
        "${CUSTOM_CHECK_TIMEOUT_FALLBACKS[$idx]}" \
        "${CUSTOM_POST_MSG_IDS[$idx]}" \
        "${CUSTOM_POST_MSGS[$idx]}" \
        "${CUSTOM_CHECK_DEP_BINS[$idx]}" \
        "${CUSTOM_CHECK_DEP_INSTALLS[$idx]}" \
        "${CUSTOM_PROBE_ACTIVE_CMDS[$idx]}" \
        "${CUSTOM_LOCK_FILES[$idx]}" \
        "${CUSTOM_STALL_TIMEOUTS[$idx]}"
}

# Renumbers an ordered list of manager indices in clean descending multiples of 10 (N*10 ... 20, 10)
_renumber_group_managers() {
    local grp="$1"
    shift
    local ordered=("$@")
    local total=${#ordered[@]}
    local pos idx target_p
    for ((pos=0; pos<total; pos++)); do
        idx="${ordered[$pos]}"
        [[ -z "$idx" ]] && continue
        target_p=$(( (total - pos) * 10 ))
        if [[ "${CUSTOM_PRIORITIES[$idx]}" != "$target_p" ]]; then
            _save_mgr_by_idx "$idx" "$target_p"
        fi
    done
}

# Moves a manager up, down, top, or bottom within its group and renumbers conflict-free
_move_manager_in_group() {
    local mgr_idx="$1"
    local dir="$2"
    local grp="${CUSTOM_GROUPS[$mgr_idx]}"
    [[ -z "$grp" ]] && return 1

    local g_indices=()
    mapfile -t g_indices < <(_get_group_manager_indices "$grp")
    local n=${#g_indices[@]}
    [[ $n -le 1 ]] && return 0

    local pos=-1 i
    for ((i=0; i<n; i++)); do
        if [[ "${g_indices[$i]}" -eq "$mgr_idx" ]]; then
            pos=$i
            break
        fi
    done
    [[ $pos -eq -1 ]] && return 1

    local new_order=()
    case "$dir" in
        up)
            [[ $pos -eq 0 ]] && return 0
            local tmp="${g_indices[$((pos-1))]}"
            g_indices[$((pos-1))]="${g_indices[$pos]}"
            g_indices[$pos]="$tmp"
            new_order=("${g_indices[@]}")
            ;;
        down)
            [[ $pos -ge $((n-1)) ]] && return 0
            local tmp="${g_indices[$((pos+1))]}"
            g_indices[$((pos+1))]="${g_indices[$pos]}"
            g_indices[$pos]="$tmp"
            new_order=("${g_indices[@]}")
            ;;
        top)
            new_order+=("$mgr_idx")
            for ((i=0; i<n; i++)); do
                [[ $i -ne $pos ]] && new_order+=("${g_indices[$i]}")
            done
            ;;
        bottom)
            for ((i=0; i<n; i++)); do
                [[ $i -ne $pos ]] && new_order+=("${g_indices[$i]}")
            done
            new_order+=("$mgr_idx")
            ;;
    esac

    _renumber_group_managers "$grp" "${new_order[@]}"
    load_custom_managers
    return 0
}

# Sets a custom priority on a manager, automatically shifting colliding managers in the same group
_set_manager_priority_conflict_free() {
    local mgr_idx="$1"
    local target_pri="$2"
    local grp="${CUSTOM_GROUPS[$mgr_idx]}"

    _save_mgr_by_idx "$mgr_idx" "$target_pri"
    if [[ -n "$grp" ]]; then
        # Check and resolve any priority collisions in the group
        local g_indices=()
        mapfile -t g_indices < <(_get_group_manager_indices "$grp")
        # Ensure mgr_idx precedes any manager it collided with at target_pri
        local ordered=()
        local i
        for i in "${g_indices[@]}"; do
            [[ "$i" -eq "$mgr_idx" ]] && continue
            if [[ "${CUSTOM_PRIORITIES[$i]}" -eq "$target_pri" && " ${ordered[*]} " != *" $mgr_idx "* ]]; then
                ordered+=("$mgr_idx")
            fi
            ordered+=("$i")
        done
        if [[ " ${ordered[*]} " != *" $mgr_idx "* ]]; then
            # Insert in sorted position
            ordered=()
            local inserted=false
            for i in "${g_indices[@]}"; do
                [[ "$i" -eq "$mgr_idx" ]] && continue
                if [[ "$inserted" == false && "$target_pri" -gt "${CUSTOM_PRIORITIES[$i]:-0}" ]]; then
                    ordered+=("$mgr_idx")
                    inserted=true
                fi
                ordered+=("$i")
            done
            [[ "$inserted" == false ]] && ordered+=("$mgr_idx")
        fi

        # Shift down any colliding priorities so order is strictly descending
        local prev_p="" idx cur_p
        for idx in "${ordered[@]}"; do
            cur_p="${CUSTOM_PRIORITIES[$idx]:-0}"
            if [[ -n "$prev_p" && "$cur_p" -ge "$prev_p" ]]; then
                cur_p=$((prev_p - 1))
                _save_mgr_by_idx "$idx" "$cur_p"
            fi
            prev_p="$cur_p"
        done
    fi
    load_custom_managers
}

# Moves a group up, down, or top in execution order and renumbers group priorities cleanly
_move_group_order() {
    local target_grp="$1"
    local dir="$2"
    local all_grps=()
    mapfile -t all_grps < <(get_all_groups)
    local n=${#all_grps[@]}
    [[ $n -le 1 ]] && return 0

    local pos=-1 i
    for ((i=0; i<n; i++)); do
        if [[ "${all_grps[$i]}" == "$target_grp" ]]; then
            pos=$i
            break
        fi
    done
    [[ $pos -eq -1 ]] && return 1

    local new_grps=()
    case "$dir" in
        up)
            [[ $pos -eq 0 ]] && return 0
            local tmp="${all_grps[$((pos-1))]}"
            all_grps[$((pos-1))]="${all_grps[$pos]}"
            all_grps[$pos]="$tmp"
            new_grps=("${all_grps[@]}")
            ;;
        down)
            [[ $pos -ge $((n-1)) ]] && return 0
            local tmp="${all_grps[$((pos+1))]}"
            all_grps[$((pos+1))]="${all_grps[$pos]}"
            all_grps[$pos]="$tmp"
            new_grps=("${all_grps[@]}")
            ;;
        top)
            new_grps+=("$target_grp")
            for ((i=0; i<n; i++)); do
                [[ $i -ne $pos ]] && new_grps+=("${all_grps[$i]}")
            done
            ;;
    esac

    for ((i=0; i<n; i++)); do
        local gp=$(( (n - i) * 10 ))
        # shellcheck disable=SC2034
        GROUP_PRIORITY[${new_grps[$i]}]="$gp"
    done
    save_config
    return 0
}

_format_group_order_preview() {
    local grp="$1"
    local grp_enabled="${GROUP_ENABLED[$grp]:-true}"
    local grp_pri
    grp_pri=$(get_group_priority "$grp")
    ui_heading "📁" "$(tf "Group: %s  (Execution Priority: %s)" "$grp" "$grp_pri")"
    local g_indices=()
    mapfile -t g_indices < <(_get_group_manager_indices "$grp")
    local has_winner=false sb_rank=0 idx
    for idx in "${g_indices[@]}"; do
        [[ -z "$idx" ]] && continue
        local m_name="${CUSTOM_NAMES[$idx]}"
        local m_pri="${CUSTOM_PRIORITIES[$idx]:-0}"
        local m_en="${CUSTOM_ENABLEDS[$idx]}"
        local badge=""
        if [[ "$m_en" != "true" ]]; then
            badge="$(t "[○ Disabled]")"; [[ "$USE_EMOJI" != true ]] && badge="$(t "[OFF Disabled]")"
        elif ! _is_mgr_available "$idx"; then
            badge="$(t "[✖ Missing Binary]")"; [[ "$USE_EMOJI" != true ]] && badge="$(t "[x Missing Binary]")"
        elif [[ "$grp_enabled" != "true" ]]; then
            badge="$(t "[⏸ Group Disabled]")"; [[ "$USE_EMOJI" != true ]] && badge="$(t "[-- Group Disabled]")"
        elif [[ "$has_winner" == false ]]; then
            has_winner=true
            badge="$(t "[★ Active Winner]")"; [[ "$USE_EMOJI" != true ]] && badge="$(t "[* Active Winner]")"
        else
            ((++sb_rank))
            badge="$(tf "[↳ Standby #%s]" "$sb_rank")"; [[ "$USE_EMOJI" != true ]] && badge="$(tf "[> Standby #%s]" "$sb_rank")"
        fi
        printf "  • %-16s  [P:%-3s]  %s\n" "$m_name" "$m_pri" "$badge"
    done
}

_adv_wizard_sync_locals_to_wiz() {
    WIZ_NAME="$name"
    WIZ_EMOJI="$emoji"
    WIZ_UPDATE_CMD="$update_cmd"
    WIZ_REQUIRES_CMD="$requires_cmd"
    WIZ_GROUP="$target_group"
    WIZ_PRIORITY="$priority"
    WIZ_CHECK_CMD="$check_cmd"
    WIZ_CHECK_EXIT_CODE="$check_exit_code"
    WIZ_CHECK_FILTER="$check_filter"
    WIZ_CHECK_TIMEOUT_FB="$check_timeout_fb"
    WIZ_FLAGS_AUTO_CONFIRM="$flags_auto_confirm"
    WIZ_FLAGS_INTERACTIVE="$flags_interactive"
    WIZ_AUTO_CONFIRM="$auto_confirm"
    WIZ_FLAGS_OVERRIDE="$flags_override"
    WIZ_FLAGS="$extra_flags"
    WIZ_COLOR_FLAG="$color_flag"
    WIZ_EXCLUDE_FLAG="$exclude_flag"
    WIZ_EXCLUDE_JOIN="$exclude_join"
    WIZ_EXCLUDE_HOLD_CMD="$exclude_hold_cmd"
    WIZ_EXCLUDE_UNHOLD_CMD="$exclude_unhold_cmd"
    WIZ_POST_UPDATE_MSG_ID="$post_update_msg_id"
    WIZ_POST_UPDATE_MSG="$post_update_msg"
    WIZ_CHECK_DEP_BIN="$check_dep_bin"
    WIZ_CHECK_DEP_CMD="$check_dep_cmd"
    WIZ_PROBE_CMD="$probe_cmd"
    WIZ_LOCK_FILE="$lock_file"
    WIZ_STALL_TIMEOUT="$stall_timeout"
}

_adv_wizard_sync_wiz_to_locals() {
    name="$WIZ_NAME"
    emoji="${WIZ_EMOJI:-📦}"
    update_cmd="$WIZ_UPDATE_CMD"
    requires_cmd="$WIZ_REQUIRES_CMD"
    target_group="$WIZ_GROUP"
    priority="${WIZ_PRIORITY:-0}"
    check_cmd="$WIZ_CHECK_CMD"
    check_exit_code="$WIZ_CHECK_EXIT_CODE"
    check_filter="$WIZ_CHECK_FILTER"
    check_timeout_fb="$WIZ_CHECK_TIMEOUT_FB"
    flags_auto_confirm="$WIZ_FLAGS_AUTO_CONFIRM"
    flags_interactive="$WIZ_FLAGS_INTERACTIVE"
    auto_confirm="$WIZ_AUTO_CONFIRM"
    flags_override="$WIZ_FLAGS_OVERRIDE"
    extra_flags="$WIZ_FLAGS"
    color_flag="$WIZ_COLOR_FLAG"
    exclude_flag="$WIZ_EXCLUDE_FLAG"
    exclude_join="${WIZ_EXCLUDE_JOIN:-,}"
    exclude_hold_cmd="$WIZ_EXCLUDE_HOLD_CMD"
    exclude_unhold_cmd="$WIZ_EXCLUDE_UNHOLD_CMD"
    post_update_msg_id="$WIZ_POST_UPDATE_MSG_ID"
    post_update_msg="$WIZ_POST_UPDATE_MSG"
    check_dep_bin="$WIZ_CHECK_DEP_BIN"
    check_dep_cmd="$WIZ_CHECK_DEP_CMD"
    probe_cmd="$WIZ_PROBE_CMD"
    lock_file="$WIZ_LOCK_FILE"
    stall_timeout="$WIZ_STALL_TIMEOUT"
}

_adv_wizard_commit_manager() {
    local target_dir="$CUSTOM_DIR"
    [[ -n "$target_group" ]] && target_dir="$CUSTOM_DIR/$target_group"
    local conf_file="$target_dir/${name// /_}.conf"

    save_custom_manager "$name" "$emoji" "$check_cmd" "$update_cmd" \
        "$flags_auto_confirm" "$flags_interactive" "$flags_override" "true" "$conf_file" \
        "$requires_cmd" "$priority" "$extra_flags" "$auto_confirm" "$color_flag" \
        "$exclude_flag" "$exclude_join" "$exclude_hold_cmd" "$exclude_unhold_cmd" \
        "$check_exit_code" "$check_filter" "$check_timeout_fb" \
        "$post_update_msg_id" "$post_update_msg" \
        "$check_dep_bin" "$check_dep_cmd" "$probe_cmd" "$lock_file" "$stall_timeout"
    _reset_mgr_probe_cache

    load_custom_managers
    if [[ -n "$target_group" ]]; then
        local new_k
        for ((new_k=0; new_k<${#CUSTOM_FILES[@]}; new_k++)); do
            if [[ "${CUSTOM_FILES[$new_k]}" == "$conf_file" ]]; then
                _set_manager_priority_conflict_free "$new_k" "$priority"
                break
            fi
        done
    fi

    _adv_wizard_delete_draft "$resumed_draft"
    ui_ok "$(tf "Package manager '%s' added and enabled successfully!" "$name")"
    target_meta="mgr:$name"
}

add_custom_manager_wizard() {
    local groups=("$@")
    _adv_wizard_reset_fields

    local name="" emoji="📦" update_cmd="" requires_cmd="" target_group="" priority="0"
    local check_cmd="" check_exit_code="" check_filter="" check_timeout_fb=""
    local flags_auto_confirm="" flags_interactive="" auto_confirm=""
    local flags_override="" extra_flags="" color_flag=""
    local exclude_flag="" exclude_join="," exclude_hold_cmd="" exclude_unhold_cmd=""
    local post_update_msg_id="" post_update_msg="" check_dep_bin="" check_dep_cmd=""
    local probe_cmd="" lock_file="" stall_timeout=""
    local resumed_draft="" has_progress=false

    local _wiz_sigint_flag=false
    local _prev_sigint_trap
    _prev_sigint_trap=$(trap -p SIGINT || true)
    trap '_wiz_sigint_flag=true' SIGINT

    _adv_wizard_cleanup_trap() {
        if [[ -n "$_prev_sigint_trap" ]]; then
            eval "$_prev_sigint_trap"
        else
            trap - SIGINT
        fi
    }

    # Check for saved partial drafts
    local -a draft_rows=()
    local d_line
    while IFS= read -r d_line; do
        [[ -n "$d_line" ]] && draft_rows+=("$d_line")
    done < <(_adv_wizard_list_drafts)

    if [[ ${#draft_rows[@]} -gt 0 ]]; then
        local d_opts=()
        local d_path d_name d_cmd d_saved
        for d_line in "${draft_rows[@]}"; do
            IFS='|' read -r d_path d_name d_cmd d_saved <<< "$d_line"
            d_opts+=("$(e 📝)$(tf "Resume Draft: %s — %s (saved %s)" "$d_name" "$d_cmd" "$d_saved")"$'\t'"resume:$d_path")
        done
        d_opts+=("$(e ✨)$(t "Start Fresh (New Package Manager)")"$'\t'"fresh")
        d_opts+=("$(e 🗑️)$(t "Delete All Saved Drafts")"$'\t'"clear")
        d_opts+=("$(e ❌)$(t "Cancel")"$'\t'"cancel")

        local d_pick
        d_pick=$(printf "%s\n" "${d_opts[@]}" | fzf --delimiter=$'\t' --with-nth=1 --height 12 --reverse \
            --header "$(t "Saved Partial Drafts Found")")
        local d_meta="${d_pick#*$'\t'}"
        if [[ -z "$d_pick" || "$d_meta" == "cancel" ]]; then
            _adv_wizard_cleanup_trap
            ui_info "$(t "Wizard cancelled.")"
            return 0
        elif [[ "$d_meta" == "clear" ]]; then
            for d_line in "${draft_rows[@]}"; do
                IFS='|' read -r d_path _ _ _ <<< "$d_line"
                _adv_wizard_delete_draft "$d_path"
            done
            ui_ok "$(t "Cleared saved drafts.")"
        elif [[ "$d_meta" == resume:* ]]; then
            resumed_draft="${d_meta#resume:}"
            if _adv_wizard_load_draft "$resumed_draft"; then
                _adv_wizard_sync_wiz_to_locals
                has_progress=true
                local _lbl_unnamed
                _lbl_unnamed="$(t "unnamed")"
                ui_ok "$(tf "Resumed draft '%s'." "${name:-$_lbl_unnamed}")"
            fi
        fi
    fi

    ui_info "$(t "Add New Package Manager Wizard")"
    echo -e "${C_DIM}$(t "Type your update command and Advance will auto-detect everything it can.")${C_RESET}\n"

    # Choose Express vs Comprehensive
    local wiz_modes=(
        "express"$'\t'"$(e ⚡)$(t "Express Setup (Recommended)    — Enter your update command; auto-infers defaults in 1–2 steps")"
        "comprehensive"$'\t'"$(e 🧭)$(t "Comprehensive Walkthrough      — Step-by-step setup with plain-language guides & examples")"
    )
    local w_choice
    w_choice=$(printf "%s\n" "${wiz_modes[@]}" | \
        _PV_EXP="$(ui_heading "⚡" "$(t "Express Setup (Fastest)")")"$'\n'"$(t "1. Paste or type the command you run to update packages.\n2. Advance automatically extracts the tool name, any confirmation flag (-y, --noconfirm, etc.), and matching catalog defaults.\n3. Confirm the display name and save in one click (or inspect/tweak any field first).")" \
        _PV_COMP="$(ui_heading "🧭" "$(t "Comprehensive Walkthrough")")"$'\n'"$(t "Step-by-step setup with plain-language explanations and copy-paste examples for every option:\n• Update command & auto-detected binary\n• Category / priority group (standalone vs alternative)\n• Update check detection mode\n• Confirmation prompt behavior\n• Full Review & Save screen\n\nYou can save a partial draft if you exit early.")" \
        fzf --height 8 --reverse --delimiter=$'\t' --with-nth=2.. \
        --header "$(t "Select Setup Mode")" \
        --preview 'case {1} in
            express) printf "%b\n" "$_PV_EXP" ;;
            comprehensive) printf "%b\n" "$_PV_COMP" ;;
        esac' --preview-window=right:55%:wrap)

    if [[ -z "$w_choice" || "$_wiz_sigint_flag" == true ]]; then
        _wiz_sigint_flag=false
        if [[ "$has_progress" == true ]]; then
            _adv_wizard_sync_locals_to_wiz
            _adv_wizard_confirm_exit true "$resumed_draft"
            [[ "$WIZ_EXIT_ACTION" != "continue" ]] && { _adv_wizard_cleanup_trap; return 0; }
        else
            _adv_wizard_cleanup_trap
            ui_info "$(t "Wizard cancelled.")"
            return 0
        fi
    fi

    local is_express=true
    [[ "${w_choice%%$'\t'*}" == "comprehensive" ]] && is_express=false

    # Step 1 (Command-First): Update Command
    while true; do
        echo -e "\n${C_BOLD}$(t "Step 1: Update Command")${C_RESET}"
        printf '%s\n' "$(t "What command do you normally run in a terminal to update these packages?")"
        echo -e "${C_DIM}$(t "Copy-paste examples:  my-tool update   |   sudo pkgmgr upgrade -y   |   tool self-update")${C_RESET}"
        local cmd_prompt
        cmd_prompt="$(t "Update Command")"
        [[ -n "$update_cmd" ]] && cmd_prompt+=" $(tf "[Enter to keep: %s]" "$update_cmd")"
        echo -n "${cmd_prompt}: "
        local input_cmd=""
        if ! read -r input_cmd || [[ "$_wiz_sigint_flag" == true ]]; then
            _wiz_sigint_flag=false
            _adv_wizard_sync_locals_to_wiz
            _adv_wizard_confirm_exit "$has_progress" "$resumed_draft"
            [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
            _adv_wizard_cleanup_trap
            return 0
        fi
        input_cmd=$(trim "$input_cmd")
        if [[ -z "$input_cmd" ]]; then
            if [[ -n "$update_cmd" ]]; then
                break
            fi
            _adv_wizard_sync_locals_to_wiz
            _adv_wizard_confirm_exit "$has_progress" "$resumed_draft"
            [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
            _adv_wizard_cleanup_trap
            [[ "$has_progress" != true ]] && ui_info "$(t "Wizard cancelled.")"
            return 0
        fi

        if [[ "$input_cmd" != "$update_cmd" || -z "$resumed_draft" ]]; then
            _adv_wizard_infer_from_cmd "$input_cmd"
            _adv_wizard_sync_wiz_to_locals
            priority=$(_get_next_free_group_priority "$target_group" "highest")
        fi
        has_progress=true
        break
    done

    # Show clear auto-inference card
    local _lbl_none_det _lbl_none_glob _lbl_solo_all _lbl_always
    _lbl_none_det="$(t "(none detected)")"
    _lbl_none_glob="$(t "(none — follows global settings)")"
    _lbl_solo_all="$(t "(standalone — runs alongside all others)")"
    _lbl_always="$(t "(always runs)")"
    echo -e "\n${C_CYAN}${C_BOLD}$(t "Auto-Detected Settings:")${C_RESET}"
    echo "  • $(t "Command to run:")    $update_cmd"
    echo "  • $(t "Required tool:")     ${requires_cmd:-$_lbl_none_det}"
    echo "  • $(t "Auto-confirm flag:") ${flags_auto_confirm:-$_lbl_none_glob}"
    echo "  • $(t "Category / group:")  ${target_group:-$_lbl_solo_all}"
    echo "  • $(t "Update check:")      ${check_cmd:-$_lbl_always}"
    if [[ -n "$WIZ_INFER_NOTES" ]]; then
        while IFS= read -r nline; do
            [[ -n "$nline" ]] && echo -e "  ${C_DIM}ℹ $nline${C_RESET}"
        done <<< "$WIZ_INFER_NOTES"
    fi

    # Step 2: Confirm / Edit Display Name
    local _lbl_def_name
    _lbl_def_name="$(t "Custom Manager")"
    local suggested_name="${name:-$_lbl_def_name}"
    while true; do
        echo -e "\n${C_BOLD}$(t "Step 2: Display Name")${C_RESET}"
        printf '%s\n' "$(t "Pick a short friendly name shown in Advance status lists and summaries.")"
        echo -n "$(tf "Display Name [Enter for '%s']: " "$suggested_name")"
        local input_name=""
        if ! read -r input_name || [[ "$_wiz_sigint_flag" == true ]]; then
            _wiz_sigint_flag=false
            _adv_wizard_sync_locals_to_wiz
            _adv_wizard_confirm_exit true "$resumed_draft"
            [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
            _adv_wizard_cleanup_trap
            return 0
        fi
        input_name=$(trim "$input_name")
        [[ -z "$input_name" ]] && input_name="$suggested_name"

        if [[ "$input_name" =~ [/\\:] ]]; then
            ui_error "$(t "Manager name cannot contain slashes or colons. Choose another name.")"
            continue
        fi

        local dup=false j
        for ((j=0; j<${#CUSTOM_NAMES[@]}; j++)); do
            if [[ "${CUSTOM_NAMES[$j],,}" == "${input_name,,}" ]]; then
                dup=true
                break
            fi
        done
        if [[ "$dup" == true ]]; then
            ui_error "$(tf "Manager name '%s' already exists. Choose another name." "$input_name")"
            continue
        fi
        name="$input_name"
        break
    done

    local go_review=true

    if [[ "$is_express" == true ]]; then
        while true; do
            local exp_opts=(
                "save"$'\t'"$(e ✅)$(tf "Save & Enable '%s' Now       — Finish immediately with auto-detected defaults" "$name")"
                "review"$'\t'"$(e 🔧)$(t "Review / Customize Any Field     — Inspect or edit flags, check command, group, or timeouts")"
                "exit"$'\t'"$(e ❌)$(t "Exit Wizard                      — Save a partial draft or discard")"
            )
            local exp_pick
            exp_pick=$(printf "%s\n" "${exp_opts[@]}" | fzf --height 8 --reverse --delimiter=$'\t' --with-nth=2.. \
                --header "$(tf "Express Summary for '%s' (%s)" "$name" "$update_cmd")")
            local exp_key="${exp_pick%%$'\t'*}"
            if [[ -z "$exp_key" || "$exp_key" == "exit" || "$_wiz_sigint_flag" == true ]]; then
                _wiz_sigint_flag=false
                _adv_wizard_sync_locals_to_wiz
                _adv_wizard_confirm_exit true "$resumed_draft"
                [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
                _adv_wizard_cleanup_trap
                return 0
            elif [[ "$exp_key" == "save" ]]; then
                _adv_wizard_commit_manager
                _adv_wizard_cleanup_trap
                return 0
            else
                go_review=true
                break
            fi
        done
    else
        # Comprehensive Walkthrough (every field pre-filled from inference; ESC offers safe draft exit)
        local _lbl_none
        _lbl_none="$(t "(none)")"
        # Step 3: Required Binary
        while true; do
            echo -e "\n${C_BOLD}$(t "Step 3: Installed Program Check (REQUIRES_CMD)")${C_RESET}"
            printf '%s\n' "$(t "Advance checks if this program exists on your computer before running it.")"
            echo -e "${C_DIM}$(tf "Tip: Press Enter to keep '%s', or type 'none' to skip this check." "${requires_cmd:-$_lbl_none}")${C_RESET}"
            echo -n "$(tf "Program command [Enter to keep '%s']: " "${requires_cmd:-$_lbl_none}")"
            local in_req=""
            if ! read -r in_req || [[ "$_wiz_sigint_flag" == true ]]; then
                _wiz_sigint_flag=false
                _adv_wizard_sync_locals_to_wiz
                _adv_wizard_confirm_exit true "$resumed_draft"
                [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
                _adv_wizard_cleanup_trap
                return 0
            fi
            in_req=$(trim "$in_req")
            if [[ "$in_req" == "none" || "$in_req" == "-" || "$in_req" == "clear" ]]; then
                requires_cmd=""
            elif [[ -n "$in_req" ]]; then
                requires_cmd="$in_req"
            fi
            break
        done

        # Step 4: Group / Category
        local grp_key=""
        while true; do
            local grp_opts=()
            local g
            for g in "${groups[@]}"; do
                [[ -n "$g" ]] && grp_opts+=("$g"$'\t'"$g")
            done
            grp_opts+=("__standalone__"$'\t'"$(t "(standalone — runs independently alongside all other managers)")")
            grp_opts+=("__new__"$'\t'"$(t "(new group — create a new mutually-exclusive category)")")
            grp_opts+=("__skip__"$'\t'"$(e ⏭️)$(t "(skip to Review & Save)")")

            echo -e "\n${C_BOLD}$(t "Step 4: Category / Group")${C_RESET}"
            printf '%s\n' "$(t "Standalone tools always run; grouped tools compete so only your top-priority choice runs.")"

            local grp_choice _lbl_solo_word
            _lbl_solo_word="$(t "standalone")"
            grp_choice=$(printf "%s\n" "${grp_opts[@]}" | \
                _PV_SKIP="$(ui_heading "" "$(t "Skip to Review")")"$'\n'"$(t "Keeps current group setting and jumps straight to Review & Save.")" \
                _PV_SOLO="$(ui_heading "" "$(t "Standalone Manager")")"$'\n'"$(t "• Runs independently alongside all other managers.\n• Best for tools with no alternatives on your system.")" \
                _PV_NEW="$(ui_heading "" "$(t "Create New Category / Group")")"$'\n'"$(t "• Only the highest-priority available tool in a group runs (others act as fallbacks).")" \
                _PV_GRP_HDR="$(t "Existing Group:")" \
                _PV_GRP_RULE="$(ui_rule 20)" \
                _PV_GRP_BODY="$(t "Only the highest-priority available tool in this group runs.")" \
                fzf --height 14 --reverse --delimiter=$'\t' --with-nth=2.. \
                --header "$(tf "Select Group for '%s' (Current: %s)" "$name" "${target_group:-$_lbl_solo_word}")" \
                --preview 'case {1} in
                    __skip__) printf "%b\n" "$_PV_SKIP" ;;
                    __standalone__) printf "%b\n" "$_PV_SOLO" ;;
                    __new__) printf "%b\n" "$_PV_NEW" ;;
                    *) printf "%s %s\n%s\n• %s\n" "$_PV_GRP_HDR" {1} "$_PV_GRP_RULE" "$_PV_GRP_BODY" ;;
                esac' --preview-window=right:55%:wrap)

            grp_key="${grp_choice%%$'\t'*}"
            if [[ -z "$grp_key" || "$_wiz_sigint_flag" == true ]]; then
                _wiz_sigint_flag=false
                _adv_wizard_sync_locals_to_wiz
                _adv_wizard_confirm_exit true "$resumed_draft"
                [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
                _adv_wizard_cleanup_trap
                return 0
            fi

            if [[ "$grp_key" == "__skip__" ]]; then
                go_review=true
                break
            elif [[ "$grp_key" == "__new__" ]]; then
                echo -n "$(t "Enter new group name (e.g. tools, lang, apps): ")"
                local new_grp=""
                read -r new_grp || true
                new_grp=$(trim "$new_grp")
                if [[ -z "$new_grp" ]]; then
                    continue
                fi
                new_grp="${new_grp//[\/\\\:]/}"
                new_grp=$(echo "$new_grp" | tr '[:upper:]' '[:lower:]' | tr ' ' '_')
                [[ -n "$new_grp" ]] && target_group="$new_grp"
            elif [[ "$grp_key" == "__standalone__" ]]; then
                target_group=""
            else
                target_group="$grp_key"
            fi
            priority=$(_get_next_free_group_priority "$target_group" "highest")
            break
        done

        # Step 5: Check Updates Mode (unless skipped)
        if [[ "$grp_key" != "__skip__" ]]; then
            local _lbl_always_run _lbl_global_def
            _lbl_always_run="$(t "Always Run")"
            _lbl_global_def="$(t "global default")"
            while true; do
                echo -e "\n${C_BOLD}$(t "Step 5: Check Updates Mode")${C_RESET}"
                printf '%s\n' "$(tf "Choose how Advance checks whether '%s' has pending updates (current: %s)." "$name" "${check_cmd:-$_lbl_always_run}")"
                if ! _select_check_mode "$check_cmd" "$check_exit_code" "$check_filter" || [[ "$_wiz_sigint_flag" == true ]]; then
                    _wiz_sigint_flag=false
                    _adv_wizard_sync_locals_to_wiz
                    _adv_wizard_confirm_exit true "$resumed_draft"
                    [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
                    _adv_wizard_cleanup_trap
                    return 0
                fi
                check_cmd="$SEL_CHECK_CMD"
                check_exit_code="$SEL_CHECK_EXIT_CODE"
                check_filter="$SEL_CHECK_FILTER"
                break
            done

            # Step 6: Confirmation Mode
            while true; do
                echo -e "\n${C_BOLD}$(t "Step 6: Confirmation Prompts")${C_RESET}"
                printf '%s\n' "$(tf "Choose how '%s' handles [Y/n] prompts (current auto-confirm: %s)." "$name" "${flags_auto_confirm:-$_lbl_global_def}")"
                if ! _select_confirm_mode "$flags_auto_confirm" "$flags_interactive" || [[ "$_wiz_sigint_flag" == true ]]; then
                    _wiz_sigint_flag=false
                    _adv_wizard_sync_locals_to_wiz
                    _adv_wizard_confirm_exit true "$resumed_draft"
                    [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
                    _adv_wizard_cleanup_trap
                    return 0
                fi
                flags_auto_confirm="$SEL_AUTO_CONFIRM"
                flags_interactive="$SEL_INTERACTIVE"
                auto_confirm="$SEL_AUTO_CONFIRM_MODE"
                break
            done
        fi
    fi

    # Review & Save Screen with Safe Exit
    if [[ "$go_review" == true ]]; then
        local _lbl_none _lbl_solo _lbl_always _lbl_std _lbl_follow
        _lbl_none="$(t "(none)")"
        _lbl_solo="$(t "(standalone)")"
        _lbl_always="$(t "(Always Runs)")"
        _lbl_std="$(t "(standard)")"
        _lbl_follow="$(t "(follow global)")"
        while true; do
            local cf_summary="${flags_auto_confirm:-$_lbl_none}"
            [[ "$flags_auto_confirm" == "none" ]] && cf_summary="$(t "none (already non-interactive)")"
            [[ -n "$flags_interactive" ]] && cf_summary="$(tf "interactive (%s)" "$flags_interactive")"
            [[ "$auto_confirm" == "false" && -z "$flags_interactive" ]] && cf_summary="$(t "manual prompt (always interactive)")"

            local chk_summary="${check_cmd:-$_lbl_always}"
            [[ -n "$check_cmd" && -n "$check_exit_code" ]] && chk_summary="$check_cmd [exit:$check_exit_code]"

            local rev_opts=(
                "save"$'\t'"$(e ✅)$(t "Save & Enable Manager")"
                "req"$'\t'"$(e 🔍)$(tf "Required Binary:          %s" "${requires_cmd:-$_lbl_none}")"
                "update"$'\t'"$(e 🚀)$(tf "Update Command:           %s" "$update_cmd")"
                "check"$'\t'"$(e 🔎)$(tf "Check Updates & Survey:   %s" "$chk_summary")"
                "group"$'\t'"$(e 📁)$(tf "Group / Category:         %s" "${target_group:-$_lbl_solo}")"
                "confirm"$'\t'"$(e 🤖)$(tf "Confirmation Mode:        %s" "$cf_summary")"
                "emoji"$'\t'"$(e 🎨)$(tf "Emoji Icon:               %s" "$emoji")"
                "priority"$'\t'"$(e 🔢)$(tf "Group Priority:           %s" "$priority")"
                "flags"$'\t'"$(e 🚩)$(tf "Persistent Flags:         %s" "${extra_flags:-$_lbl_none}")"
                "color"$'\t'"$(e 🌈)$(tf "Color Flag:               %s" "${color_flag:-$_lbl_none}")"
                "override"$'\t'"$(e 💥)$(tf "File Conflict Override:   %s" "${flags_override:-$_lbl_none}")"
                "exclude"$'\t'"$(e 🚫)$(tf "Package Exclude Flag:     %s [join: %s]" "${exclude_flag:-$_lbl_none}" "${exclude_join:-,}")"
                "advanced"$'\t'"$(e ⚙️)$(t "Advanced Engine Settings... (Probe, Lock, Timeout, Hold/Unhold, Post-Msg)")"
                "sep"$'\t'"---"
                "cancel"$'\t'"$(e ❌)$(t "Cancel / Save Draft")"
            )

            local preview_text
            preview_text=$(cat <<PREV_EOF
=== $(e "$emoji") $name ===

  $(t "Status:")        $(t "Enabled")
  $(t "Required Cmd:")  ${requires_cmd:-$_lbl_none}
  $(t "Probe Cmd:")     ${probe_cmd:-$_lbl_none}
  $(t "Group:")         ${target_group:-$_lbl_solo}
  $(t "Priority:")      $priority

$(t "── Commands & Survey ──")
  $(t "Update Cmd:")    $update_cmd
  $(t "Check Cmd:")     ${check_cmd:-$_lbl_always}
  $(t "Exit Code:")     ${check_exit_code:-$_lbl_std}
  $(t "Noise Filter:")  ${check_filter:-$_lbl_none}
  $(t "Fallback Cmd:")  ${check_timeout_fb:-$_lbl_none}
  $(t "Dep Binary:")    ${check_dep_bin:-$_lbl_none}

$(t "── Confirmation & Flags ──")
  $(t "Confirm Mode:")  $cf_summary
  $(t "Auto-Confirm:")  ${flags_auto_confirm:-$_lbl_none}
  $(t "Interactive:")   ${flags_interactive:-$_lbl_none}
  $(t "Override Flag:") ${flags_override:-$_lbl_none}
  $(t "Color Flag:")    ${color_flag:-$_lbl_none}
  $(t "Extra Flags:")   ${extra_flags:-$_lbl_none}

$(t "── Exclusions & Engine ──")
  $(t "Lock File:")     ${lock_file:-$_lbl_none}
  $(t "Stall Timeout:") ${stall_timeout:-$_lbl_follow}
  $(t "Exclude Flag:")  ${exclude_flag:-$_lbl_none}
  $(t "Join Mode:")     ${exclude_join:-,}
  $(t "Hold Cmd:")      ${exclude_hold_cmd:-$_lbl_none}
  $(t "Unhold Cmd:")    ${exclude_unhold_cmd:-$_lbl_none}
  $(t "Post-Msg:")      ${post_update_msg:-$_lbl_none}
PREV_EOF
)
            local rev_choice
            rev_choice=$(export MGR_PREV="$preview_text"; printf "%s\n" "${rev_opts[@]}" | fzf --height 20 --reverse --delimiter=$'\t' --with-nth=2.. \
                --header "$(tf "=== Review & Save Manager: %s ===" "$name")" \
                --preview 'printf "%s\n" "$MGR_PREV"' --preview-window=right:55%:wrap)

            local rev_key="${rev_choice%%$'\t'*}"
            if [[ -z "$rev_key" || "$rev_key" == "cancel" || "$_wiz_sigint_flag" == true ]]; then
                _wiz_sigint_flag=false
                unset MGR_PREV
                _adv_wizard_sync_locals_to_wiz
                _adv_wizard_confirm_exit true "$resumed_draft"
                [[ "$WIZ_EXIT_ACTION" == "continue" ]] && continue
                _adv_wizard_cleanup_trap
                return 0
            fi

            if [[ "$rev_key" == "save" ]]; then
                unset MGR_PREV
                _adv_wizard_commit_manager
                _adv_wizard_cleanup_trap
                return 0
            elif [[ "$rev_key" == "advanced" ]]; then
                _edit_advanced_settings_menu "wizard"
            elif [[ "$rev_key" == "req" ]]; then
                echo -n "$(tf "Enter required binary (command in PATH, 'none' to clear) [current: %s]: " "${requires_cmd:-$_lbl_none}")"
                read -r r_val
                r_val=$(trim "$r_val")
                [[ "$r_val" == "none" || "$r_val" == "-" || "$r_val" == "clear" ]] && requires_cmd=""
                [[ -n "$r_val" && "$r_val" != "none" && "$r_val" != "-" && "$r_val" != "clear" ]] && requires_cmd="$r_val"
            elif [[ "$rev_key" == "update" ]]; then
                echo -n "$(tf "Enter update command [current: %s]: " "$update_cmd")"
                read -r r_val
                r_val=$(trim "$r_val")
                [[ -n "$r_val" ]] && update_cmd="$r_val"
            elif [[ "$rev_key" == "group" ]]; then
                local mv_groups
                mapfile -t mv_groups < <(get_all_groups)
                local mv_opts=()
                for g in "${mv_groups[@]}"; do
                    [[ -n "$g" ]] && mv_opts+=("$g"$'\t'"$g")
                done
                mv_opts+=("__standalone__"$'\t'"$(t "(standalone — runs independently alongside all other managers)")")
                mv_opts+=("__new__"$'\t'"$(t "(new group — create a new mutually-exclusive category)")")
                local g_pick
                g_pick=$(printf "%s\n" "${mv_opts[@]}" | \
                    _PV_SOLO="$(ui_heading "" "$(t "Standalone Manager")")"$'\n'"$(t "• Runs independently alongside all other managers.")" \
                    _PV_NEW="$(ui_heading "" "$(t "Create New Category / Group")")"$'\n'"$(t "• Creates a new mutually-exclusive category.")" \
                    _PV_GRP_HDR="$(t "Existing Group:")" \
                    _PV_GRP_RULE="$(ui_rule 20)" \
                    _PV_GRP_BODY="$(t "Belongs to this mutually-exclusive category.")" \
                    fzf --height 14 --reverse --delimiter=$'\t' --with-nth=2.. \
                    --header "$(tf "Select group for '%s'" "$name")" \
                    --preview 'case {1} in
                        __standalone__) printf "%b\n" "$_PV_SOLO" ;;
                        __new__) printf "%b\n" "$_PV_NEW" ;;
                        *) printf "%s %s\n%s\n• %s\n" "$_PV_GRP_HDR" {1} "$_PV_GRP_RULE" "$_PV_GRP_BODY" ;;
                    esac' --preview-window=right:55%:wrap)
                local g_key="${g_pick%%$'\t'*}"
                if [[ "$g_key" == "__new__" ]]; then
                    echo -n "$(t "Enter new group name: ")"
                    read -r new_g
                    new_g=$(trim "$new_g")
                    if [[ -n "$new_g" ]]; then
                        new_g="${new_g//[\/\\\:]/}"
                        new_g=$(echo "$new_g" | tr '[:upper:]' '[:lower:]' | tr ' ' '_')
                        if [[ -n "$new_g" ]]; then
                            target_group="$new_g"
                            priority=$(_get_next_free_group_priority "$target_group" "highest")
                        fi
                    fi
                elif [[ "$g_key" == "__standalone__" ]]; then
                    target_group=""
                    priority="0"
                elif [[ -n "$g_key" ]]; then
                    target_group="$g_key"
                    priority=$(_get_next_free_group_priority "$target_group" "highest")
                fi
            elif [[ "$rev_key" == "confirm" ]]; then
                if _select_confirm_mode "$flags_auto_confirm" "$flags_interactive"; then
                    flags_auto_confirm="$SEL_AUTO_CONFIRM"
                    flags_interactive="$SEL_INTERACTIVE"
                    auto_confirm="$SEL_AUTO_CONFIRM_MODE"
                fi
            elif [[ "$rev_key" == "emoji" ]]; then
                echo -n "$(tf "Enter emoji icon [current: %s]: " "$emoji")"
                read -r r_val
                r_val=$(trim "$r_val")
                [[ -n "$r_val" ]] && emoji="$r_val"
            elif [[ "$rev_key" == "check" ]]; then
                _edit_check_settings_menu "wizard"
            elif [[ "$rev_key" == "priority" ]]; then
                if [[ -n "$target_group" ]]; then
                    local p_high p_low
                    p_high=$(_get_next_free_group_priority "$target_group" "highest")
                    p_low=$(_get_next_free_group_priority "$target_group" "lowest")
                    local p_opts=(
                        "high"$'\t'"$(e 🥇)$(tf "Highest Priority (P:%s) — Run as ★ Active Winner in '%s'" "$p_high" "$target_group")"
                        "low"$'\t'"$(e ⬇️)$(tf "Fallback Priority (P:%s) — Run as ↳ Standby if others are missing" "$p_low")"
                        "custom"$'\t'"$(e 🔢)$(t "Custom Priority Number...    — Enter integer manually")"
                    )
                    local g_prev
                    g_prev=$(_format_group_order_preview "$target_group")
                    local p_pick
                    p_pick=$(export GRP_PREV="$g_prev"; printf "%s\n" "${p_opts[@]}" | fzf --height 12 --reverse --delimiter=$'\t' --with-nth=2.. \
                        --header "$(tf "--- Select Priority in Group '%s' ---" "$target_group")" \
                        --preview 'printf "%s\n" "$GRP_PREV"' --preview-window=right:55%:wrap)
                    unset GRP_PREV
                    local p_key="${p_pick%%$'\t'*}"
                    if [[ "$p_key" == "high" ]]; then
                        priority="$p_high"
                    elif [[ "$p_key" == "low" ]]; then
                        priority="$p_low"
                    elif [[ "$p_key" == "custom" ]]; then
                        echo -n "$(tf "Enter priority within group (integer, higher = preferred) [current: %s]: " "$priority")"
                        read -r r_val
                        r_val=$(trim "$r_val")
                        [[ "$r_val" =~ ^-?[0-9]+$ ]] && priority="$r_val"
                    fi
                else
                    echo -n "$(tf "Enter priority (integer, higher = preferred) [current: %s]: " "$priority")"
                    read -r r_val
                    r_val=$(trim "$r_val")
                    if [[ -n "$r_val" && "$r_val" =~ ^-?[0-9]+$ ]]; then
                        priority="$r_val"
                    elif [[ -n "$r_val" ]]; then
                        ui_warn "$(t "Priority must be an integer.")"
                    fi
                fi
            elif [[ "$rev_key" == "flags" ]]; then
                echo -n "$(tf "Enter persistent flags (e.g. --needed, 'none' to clear) [current: %s]: " "${extra_flags:-$_lbl_none}")"
                read -r r_val
                r_val=$(trim "$r_val")
                [[ "$r_val" == "none" || "$r_val" == "-" || "$r_val" == "clear" ]] && extra_flags=""
                [[ -n "$r_val" && "$r_val" != "none" && "$r_val" != "-" && "$r_val" != "clear" ]] && extra_flags="$r_val"
            elif [[ "$rev_key" == "color" ]]; then
                echo -n "$(tf "Enter color output flag (e.g. --color=always, 'none' to clear) [current: %s]: " "${color_flag:-$_lbl_none}")"
                read -r r_val
                r_val=$(trim "$r_val")
                [[ "$r_val" == "none" || "$r_val" == "-" || "$r_val" == "clear" ]] && color_flag=""
                [[ -n "$r_val" && "$r_val" != "none" && "$r_val" != "-" && "$r_val" != "clear" ]] && color_flag="$r_val"
            elif [[ "$rev_key" == "override" ]]; then
                echo -n "$(tf "Enter file conflict override flag (e.g. --overwrite '*', 'none' to clear) [current: %s]: " "${flags_override:-$_lbl_none}")"
                read -r r_val
                r_val=$(trim "$r_val")
                [[ "$r_val" == "none" || "$r_val" == "-" || "$r_val" == "clear" ]] && flags_override=""
                [[ -n "$r_val" && "$r_val" != "none" && "$r_val" != "-" && "$r_val" != "clear" ]] && flags_override="$r_val"
            elif [[ "$rev_key" == "exclude" ]]; then
                echo -n "$(tf "Enter package exclude flag (e.g. --ignore, 'none' to clear, press Enter to keep) [current: %s]: " "${exclude_flag:-$_lbl_none}")"
                read -r r_val
                r_val=$(trim "$r_val")
                if [[ "$r_val" == "none" || "$r_val" == "-" || "$r_val" == "clear" ]]; then
                    exclude_flag=""
                else
                    [[ -n "$r_val" ]] && exclude_flag="$r_val"
                    if [[ -n "$exclude_flag" ]]; then
                        echo -n "$(tf "Enter join mode (comma, space, or repeat) [current: %s]: " "${exclude_join:-,}")"
                        read -r r_join
                        r_join=$(trim "$r_join")
                        case "$r_join" in
                            repeat|--repeat) exclude_join="repeat" ;;
                            space|" ") exclude_join="space" ;;
                            comma|",") exclude_join="," ;;
                            *) [[ -n "$r_join" ]] && exclude_join="$r_join" ;;
                        esac
                    fi
                fi
            fi
        done
    fi
    _adv_wizard_cleanup_trap
    return 0
}

manage_custom_managers_menu() {
    local last_idx=0
    local target_meta=""
    while true; do
        load_custom_managers
        local groups
        mapfile -t groups < <(get_all_groups)

        local opt=()
        local opt_meta=()
        opt+=("$(t "--- ACTIONS ---")"$'\t'"sep")
        opt_meta+=("sep")
        opt+=("$(e 🔍)$(t "Scan System for Tools (Auto-Enroll)")"$'\t'"action:scan")
        opt_meta+=("action:scan")
        opt+=("$(e 📚)$(t "Browse Official Catalog...")"$'\t'"action:catalog")
        opt_meta+=("action:catalog")
        opt+=("$(e ➕)$(t "Add Custom Package Manager...")"$'\t'"action:add")
        opt_meta+=("action:add")

        # Show groups in execution order with their managers sorted by priority descending
        local i g g_rank=0
        local _lbl_en _lbl_dis
        _lbl_en="$(t "Enabled")"
        _lbl_dis="$(t "Disabled")"
        for g in "${groups[@]}"; do
            ((++g_rank))
            local grp_enabled="${GROUP_ENABLED[$g]:-true}"
            local grp_status="$_lbl_en"
            [[ "$grp_enabled" != "true" ]] && grp_status="$_lbl_dis"
            local grp_pri
            if [[ -n "${GROUP_PRIORITY[$g]:-}" ]]; then
                grp_pri="${GROUP_PRIORITY[$g]}"
            elif [[ "$g" == "system" ]]; then
                grp_pri="100"
            else
                grp_pri="50"
            fi
            opt+=("$(tf "--- [#%s] %s (%s) [Order P:%s] ---" "$g_rank" "$g" "$grp_status" "$grp_pri")"$'\t'"group:$g")
            opt_meta+=("group:$g")

            local g_indices=()
            mapfile -t g_indices < <(_get_group_manager_indices "$g")
            local has_winner=false sb_rank=0
            for i in "${g_indices[@]}"; do
                [[ -z "$i" ]] && continue
                local name="${CUSTOM_NAMES[$i]}"
                local m_emoji="${CUSTOM_EMOJIS[$i]:-📦}"
                local enabled="${CUSTOM_ENABLEDS[$i]}"
                local pri="${CUSTOM_PRIORITIES[$i]:-0}"
                local role_badge=""
                if [[ "$enabled" != "true" ]]; then
                    role_badge="$(t "[○ Disabled]")"; [[ "$USE_EMOJI" != true ]] && role_badge="$(t "[OFF Disabled]")"
                elif ! _is_mgr_available "$i"; then
                    role_badge="$(t "[✖ Missing]")"; [[ "$USE_EMOJI" != true ]] && role_badge="$(t "[x Missing]")"
                elif [[ "$grp_enabled" != "true" ]]; then
                    role_badge="$(t "[⏸ Group Off]")"; [[ "$USE_EMOJI" != true ]] && role_badge="$(t "[-- Group Off]")"
                elif [[ "$has_winner" == false ]]; then
                    has_winner=true
                    role_badge="$(t "[★ Active Winner]")"; [[ "$USE_EMOJI" != true ]] && role_badge="$(t "[* Active Winner]")"
                else
                    ((++sb_rank))
                    role_badge="$(tf "[↳ Standby #%s]" "$sb_rank")"; [[ "$USE_EMOJI" != true ]] && role_badge="$(tf "[> Standby #%s]" "$sb_rank")"
                fi
                local row_str
                printf -v row_str "  %s%-18s [P:%-3s]  %s" "$(e "$m_emoji")" "$name" "$pri" "$role_badge"
                opt+=("$row_str"$'\t'"${CUSTOM_FILES[$i]}"$'\t'"$g")
                opt_meta+=("mgr:$name")
            done
        done

        # Show standalone managers
        local has_standalone=false
        for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
            [[ -n "${CUSTOM_GROUPS[$i]}" ]] && continue
            has_standalone=true
            break
        done
        if [[ "$has_standalone" == true ]]; then
            opt+=("$(t "--- standalone (run independently) ---")"$'\t'"sep_standalone")
            opt_meta+=("sep")
            local _lbl_solo
            _lbl_solo="$(t "(standalone)")"
            for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
                [[ -n "${CUSTOM_GROUPS[$i]}" ]] && continue
                local name="${CUSTOM_NAMES[$i]}"
                local m_emoji="${CUSTOM_EMOJIS[$i]:-📦}"
                local enabled="${CUSTOM_ENABLEDS[$i]}"
                local role_badge
                role_badge="$(t "[★ Active]")"; [[ "$USE_EMOJI" != true ]] && role_badge="$(t "[* Active]")"
                if [[ "$enabled" != "true" ]]; then
                    role_badge="$(t "[○ Disabled]")"; [[ "$USE_EMOJI" != true ]] && role_badge="$(t "[OFF Disabled]")"
                elif ! _is_mgr_available "$i"; then
                    role_badge="$(t "[✖ Missing]")"; [[ "$USE_EMOJI" != true ]] && role_badge="$(t "[x Missing]")"
                fi
                local row_str
                printf -v row_str "  %s%-18s [Solo]   %s" "$(e "$m_emoji")" "$name" "$role_badge"
                opt+=("$row_str"$'\t'"${CUSTOM_FILES[$i]}"$'\t'"$_lbl_solo")
                opt_meta+=("mgr:$name")
            done
        fi

        opt+=("---"$'\t'"sep")
        opt_meta+=("sep")
        opt+=("$(e 🔙)$(t "Back")"$'\t'"back")
        opt_meta+=("back")

        # Restore cursor position by target_meta if set, otherwise last_idx
        if [[ -n "$target_meta" ]]; then
            local m_idx
            for ((m_idx=0; m_idx<${#opt_meta[@]}; m_idx++)); do
                if [[ "${opt_meta[$m_idx]}" == "$target_meta" ]]; then
                    last_idx=$m_idx
                    break
                fi
            done
            target_meta=""
        fi

        local bind_args=()
        [[ $last_idx -gt 0 ]] && bind_args=(--bind "start:pos($((last_idx + 1)))")
        # ctrl-up/ctrl-down are only known to newer fzf; older ones (e.g. 0.60) abort with "unsupported key"
        local expect_keys="alt-up,alt-down"
        echo | fzf --filter '' --expect=ctrl-up,ctrl-down >/dev/null 2>&1 && expect_keys+=",ctrl-up,ctrl-down"
        local fzf_out
        fzf_out=$(printf "%s\n" "${opt[@]}" | \
            _PV_SCAN="$(ui_heading "🔍" "$(t "Scan System for Tools")")"$'\n'"$(t "Probes your system and automatically enrolls any installed package managers from the official catalog into Advance as clean symlinks.")" \
            _PV_CAT="$(ui_heading "📚" "$(t "Browse Official Catalog")")"$'\n'"$(t "View all official recipes (system, containers, language runtimes, firmware) and easily enroll or un-enroll them.")" \
            _PV_ADD="$(ui_heading "➕" "$(t "Add Package Manager")")"$'\n'"$(t "Register a new package manager or custom update script.\n\nYou can configure custom update commands, group priorities, auto-confirm flags, and required binaries.")" \
            _PV_SOLO="$(ui_heading "📦" "$(t "Standalone Managers")")"$'\n'"$(t "These managers run independently and do not compete with any group.")" \
            _PV_SEP="$(ui_heading "⚡" "$(t "Actions")")"$'\n'"$(t "Common management options.")" \
            _PV_GRP="$(ui_heading "📁" "$(t "Group Execution Header")")"$'\n'"$(t "• Press Enter to toggle this group ON/OFF or adjust its execution order.\n• Press Alt+Up / Alt+Down directly in the list to move this group earlier or later!\n\nPriority Rule:\n• Groups run in descending order (#1 runs first, #2 second, etc.).\n• Inside each group, only the ★ Active Winner runs; ↳ Standby managers act as automatic fallbacks.")" \
            _PV_BACK="$(ui_heading "🔙" "$(t "Back")")"$'\n'"$(t "Return to the configuration menu.")" \
            _PV_DEF="$(t "Select a manager to inspect its configuration.")" \
            _PV_NONE="$(t "(none)")" \
            _PV_ALWAYS="$(t "(always runs)")" \
            _PV_FOLLOW="$(t "(follow global)")" \
            _PV_ACON="$(t "ON unless forced")" \
            _PV_ACOFF="$(t "OFF unless forced")" \
            fzf --height 22 --reverse "${bind_args[@]}" \
            --delimiter=$'\t' --with-nth=1 \
            --expect="$expect_keys" \
            --header "$(t "Package Managers & Execution Order
Alt+Up/Down: Reorder | Enter: Configure")" \
            --preview 'case {2} in
                action:scan) printf "%b\n" "$_PV_SCAN" ;;
                action:catalog) printf "%b\n" "$_PV_CAT" ;;
                action:add) printf "%b\n" "$_PV_ADD" ;;
                sep_standalone) printf "%b\n" "$_PV_SOLO" ;;
                sep) printf "%b\n" "$_PV_SEP" ;;
                group:*) printf "%b\n" "$_PV_GRP" ;;
                back) printf "%b\n" "$_PV_BACK" ;;
                *)
                    f={2}
                    grp={3}
                    if [ -f "$f" ]; then
                        awk -v grp="$grp" -v pv_none="$_PV_NONE" -v pv_always="$_PV_ALWAYS" -v pv_follow="$_PV_FOLLOW" -v pv_acon="$_PV_ACON" -v pv_acoff="$_PV_ACOFF" '\''
                            function val(line) { sub(/^[^=]*=/, "", line); return (line != "" ? line : pv_none) }
                            /^NAME=/            { name=val($0) }
                            /^EMOJI=/           { emoji=val($0) }
                            /^ENABLED=/         { enabled=val($0) }
                            /^REQUIRES_CMD=/    { req=val($0) }
                            /^PRIORITY=/        { pri=val($0) }
                            /^CHECK_CMD=/       { check=val($0) }
                            /^UPDATE_CMD=/      { update=val($0) }
                            /^FLAGS=/           { flags=val($0) }
                            /^AUTO_CONFIRM=/    { ac=val($0) }
                            /^FLAGS_AUTO_CONFIRM=/ { fac=val($0) }
                            /^FLAGS_INTERACTIVE=/  { fi_f=val($0) }
                            /^FLAGS_OVERRIDE=/  { fo=val($0) }
                            /^COLOR_FLAG=/      { cf=val($0) }
                            /^EXCLUDE_FLAG=/    { ef=val($0) }
                            /^EXCLUDE_JOIN=/    { ej=val($0) }
                            /^EXCLUDE_HOLD_CMD=/   { eh=val($0) }
                            /^EXCLUDE_UNHOLD_CMD=/ { eu=val($0) }
                            END {
                                printf "=== %s %s ===\n\n", emoji, name
                                printf "  Status:        %s\n", enabled
                                printf "  Requires:      %s\n", req
                                printf "  Priority:      %s  (Alt+Up/Down)\n", pri
                                printf "  Group:         %s\n\n", grp
                                print "── Commands ──"
                                printf "  Check:         %s\n", (check ? check : pv_always)
                                printf "  Update:        %s\n\n", update
                                print "── Flags ──"
                                printf "  Persistent:    %s\n", flags
                                ac_str = (ac == pv_none ? pv_follow : (ac == "true" ? pv_acon : pv_acoff))
                                printf "  Auto-Confirm:  %s\n", ac_str
                                printf "  Confirm Flag:  %s\n", fac
                                printf "  Interactive:   %s\n", fi_f
                                printf "  Override:      %s\n", fo
                                printf "  Color:         %s\n\n", cf
                                print "── Exclusions ──"
                                printf "  Flag:          %s\n", ef
                                printf "  Join:          %s\n", ej
                                printf "  Hold Cmd:      %s\n", eh
                                printf "  Unhold Cmd:    %s\n", eu
                            }
                        '\'' "$f"
                    else
                        printf "%b\n" "$_PV_DEF"
                    fi
                    ;;
            esac' --preview-window=right:55%:wrap)

        local key choice
        { IFS= read -r key; IFS= read -r choice; } <<< "$fzf_out"
        [[ -z "$choice" || "$choice" == *$'\t'back ]] && return 0

        # Resolve selected index and metadata
        local idx=0 sel_meta=""
        for item in "${opt[@]}"; do
            if [[ "$item" == "$choice" ]]; then
                last_idx=$idx
                sel_meta="${opt_meta[$idx]}"
                break
            fi
            ((idx++))
        done

        # Handle direct Alt+Up/Down or Ctrl+Up/Down hotkeys for instant reordering
        if [[ "$key" == "alt-up" || "$key" == "ctrl-up" || "$key" == "alt-down" || "$key" == "ctrl-down" ]]; then
            local move_dir="up"
            [[ "$key" == *"down" ]] && move_dir="down"
            if [[ "$sel_meta" == group:* ]]; then
                local g_to_move="${sel_meta#group:}"
                _move_group_order "$g_to_move" "$move_dir"
                target_meta="group:$g_to_move"
            elif [[ "$sel_meta" == mgr:* ]]; then
                local m_to_move="${sel_meta#mgr:}"
                local m_i
                for ((m_i=0; m_i<${#CUSTOM_NAMES[@]}; m_i++)); do
                    if [[ "${CUSTOM_NAMES[$m_i]}" == "$m_to_move" ]]; then
                        _move_manager_in_group "$m_i" "$move_dir"
                        target_meta="mgr:$m_to_move"
                        break
                    fi
                done
            fi
            continue
        fi

        # Handle group header action (toggle, move up/down/top, or set priority)
        if [[ "$sel_meta" == group:* ]]; then
            local grp_name="${sel_meta#group:}"
            local cur="${GROUP_ENABLED[$grp_name]:-true}"
            local cur_pri
            cur_pri=$(get_group_priority "$grp_name")
            local toggle_label
            toggle_label="$(t "Disable Group")"
            [[ "$cur" != "true" ]] && toggle_label="$(t "Enable Group")"
            local cur_lbl
            cur_lbl="$(t "Enabled")"
            [[ "$cur" != "true" ]] && cur_lbl="$(t "Disabled")"

            local grp_prev
            grp_prev=$(_format_group_order_preview "$grp_name")

            local grp_actions=(
                "toggle"$'\t'"$(e 🔄)$(tf "%s (currently: %s)" "$toggle_label" "$cur_lbl")"
                "top"$'\t'"$(e 🥇)$(t "Promote Group to #1 (Run First)")"
                "up"$'\t'"$(e ⬆️)$(t "Move Group Up (Run Earlier)")"
                "down"$'\t'"$(e ⬇️)$(t "Move Group Down (Run Later)")"
                "renumber"$'\t'"$(e 🔧)$(tf "Auto-Renumber Managers in '%s' (Clean 10, 20, 30...)" "$grp_name")"
                "priority"$'\t'"$(e 🔢)$(tf "Set Custom Group Priority Number... (currently: %s)" "$cur_pri")"
                "back"$'\t'"$(e 🔙)$(t "Back")"
            )
            local gact
            gact=$(export GRP_PREV="$grp_prev"; printf "%s\n" "${grp_actions[@]}" | fzf --height 14 --reverse --delimiter=$'\t' --with-nth=2.. \
                --header "$(tf "--- Group: %s ---" "$grp_name")" \
                --preview 'printf "%s\n" "$GRP_PREV"' --preview-window=right:55%:wrap)
            unset GRP_PREV
            target_meta="group:$grp_name"
            case "${gact%%$'\t'*}" in
                toggle)
                    if [[ "$cur" == "true" ]]; then
                        GROUP_ENABLED[$grp_name]="false"
                    else
                        GROUP_ENABLED[$grp_name]="true"
                    fi
                    save_config
                    ;;
                top)
                    _move_group_order "$grp_name" "top"
                    ui_ok "$(tf "Group '%s' promoted to #1 execution priority." "$grp_name")"
                    ;;
                up)
                    _move_group_order "$grp_name" "up"
                    ui_ok "$(tf "Moved group '%s' earlier in execution order." "$grp_name")"
                    ;;
                down)
                    _move_group_order "$grp_name" "down"
                    ui_ok "$(tf "Moved group '%s' later in execution order." "$grp_name")"
                    ;;
                renumber)
                    local g_inds=()
                    mapfile -t g_inds < <(_get_group_manager_indices "$grp_name")
                    _renumber_group_managers "$grp_name" "${g_inds[@]}"
                    load_custom_managers
                    ui_ok "$(tf "Renumbered managers in '%s' cleanly without conflicts." "$grp_name")"
                    ;;
                priority)
                    echo -n "$(tf "Enter new execution priority for group '%s' (integer, higher runs first, currently %s): " "$grp_name" "$cur_pri")"
                    read -r new_pri
                    new_pri=$(trim "$new_pri")
                    if [[ -z "$new_pri" ]]; then
                        : # Keep current priority
                    elif [[ "$new_pri" =~ ^-?[0-9]+$ ]]; then
                        set_group_priority "$grp_name" "$new_pri"
                        ui_ok "$(tf "Group '%s' priority set to %s." "$grp_name" "$new_pri")"
                    else
                        ui_warn "$(t "Invalid priority. Must be an integer.")"
                    fi
                    ;;
                *) ;;
            esac
            continue
        fi

        [[ "$sel_meta" == "sep" || "$choice" == ---* ]] && continue

        if [[ "$sel_meta" == "action:scan" ]]; then
            ui_info "$(t "Probing system for installed catalog managers...")"
            _reset_mgr_probe_cache
            auto_enroll_catalog false
            echo -e "\n$(t "Press Enter to continue...")"
            read -r
            continue
        fi

        if [[ "$sel_meta" == "action:catalog" ]]; then
            browse_catalog_menu
            continue
        fi

        if [[ "$sel_meta" == "action:add" ]]; then
            add_custom_manager_wizard "${groups[@]}"
            continue
        fi

        # Parse selected manager using metadata or pure-bash array lookup
        local found=-1
        local i
        if [[ "$sel_meta" == mgr:* ]]; then
            local target_mname="${sel_meta#mgr:}"
            for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
                if [[ "${CUSTOM_NAMES[$i]}" == "$target_mname" ]]; then
                    found=$i
                    break
                fi
            done
        fi
        if [[ $found -eq -1 ]]; then
            local raw_choice="${choice#"$(e 📦)"}"
            raw_choice="${raw_choice#"📦 "}"
            raw_choice="${raw_choice#"📦"}"
            for ((i=0; i<${#CUSTOM_NAMES[@]}; i++)); do
                local mname="${CUSTOM_NAMES[$i]}"
                if [[ "$raw_choice" == *"$mname ["* || "$raw_choice" == *"$mname ("* ]]; then
                    found=$i
                    break
                fi
            done
        fi
        [[ $found -eq -1 ]] && { ui_error "$(t "Manager not found.")"; continue; }

        local conf_file="${CUSTOM_FILES[$found]}"

        while true; do
            local name="${CUSTOM_NAMES[$found]}"
            target_meta="mgr:$name"
            local emoji="${CUSTOM_EMOJIS[$found]}"
            [[ -z "$emoji" ]] && emoji="📦"
            local check_cmd="${CUSTOM_CHECKS[$found]}"
            local update_cmd="${CUSTOM_UPDATES[$found]}"
            local flags="${CUSTOM_FLAGS[$found]}"
            local auto_confirm="${CUSTOM_AUTO_CONFIRMS[$found]}"
            local flags_auto_confirm="${CUSTOM_FLAGS_AUTO_CONFIRMS[$found]}"
            local flags_interactive="${CUSTOM_FLAGS_INTERACTIVES[$found]}"
            local flags_override="${CUSTOM_FLAGS_OVERRIDES[$found]}"
            local color_flag="${CUSTOM_COLOR_FLAGS[$found]}"
            local exclude_flag="${CUSTOM_EXCLUDE_FLAGS[$found]}"
            local exclude_join="${CUSTOM_EXCLUDE_JOINS[$found]:-,}"
            local exclude_hold_cmd="${CUSTOM_EXCLUDE_HOLD_CMDS[$found]}"
            local exclude_unhold_cmd="${CUSTOM_EXCLUDE_UNHOLD_CMDS[$found]}"
            local check_exit_code="${CUSTOM_CHECK_UPDATES_EXIT_CODES[$found]}"
            local check_filter="${CUSTOM_CHECK_FILTER_PATTERNS[$found]}"
            local check_timeout_fb="${CUSTOM_CHECK_TIMEOUT_FALLBACKS[$found]}"
            local post_update_msg_id="${CUSTOM_POST_MSG_IDS[$found]}"
            local post_update_msg="${CUSTOM_POST_MSGS[$found]}"
            local check_dep_bin="${CUSTOM_CHECK_DEP_BINS[$found]}"
            local check_dep_cmd="${CUSTOM_CHECK_DEP_INSTALLS[$found]}"
            local enabled="${CUSTOM_ENABLEDS[$found]}"
            local conf_file="${CUSTOM_FILES[$found]}"
            local requires_cmd="${CUSTOM_REQUIRES_CMDS[$found]}"
            local priority="${CUSTOM_PRIORITIES[$found]}"
            local group="${CUSTOM_GROUPS[$found]}"
            local probe_cmd="${CUSTOM_PROBE_ACTIVE_CMDS[$found]}"
            local lock_file="${CUSTOM_LOCK_FILES[$found]}"
            local stall_timeout="${CUSTOM_STALL_TIMEOUTS[$found]}"

            local status_str
            status_str="$(t "Enabled")"
            [[ "$enabled" != "true" ]] && status_str="$(t "Disabled")"

            local ac_display=""
            local global_ac_str
            global_ac_str="$(t "ON")"
            [[ "$AUTO_CONFIRM" == false ]] && global_ac_str="$(t "OFF")"
            if [[ "$auto_confirm" == "true" ]]; then
                ac_display="$(t "ON unless forced")"
            elif [[ "$auto_confirm" == "false" ]]; then
                ac_display="$(t "OFF unless forced")"
            else
                ac_display="$(tf "Follow global (%s)" "$global_ac_str")"
            fi

            _save_current_mgr() {
                save_custom_manager "$name" "$emoji" "$check_cmd" "$update_cmd" \
                    "$flags_auto_confirm" "$flags_interactive" "$flags_override" \
                    "$enabled" "$conf_file" "$requires_cmd" "$priority" \
                    "$flags" "$auto_confirm" "$color_flag" \
                    "$exclude_flag" "$exclude_join" "$exclude_hold_cmd" "$exclude_unhold_cmd" \
                    "$check_exit_code" "$check_filter" "$check_timeout_fb" \
                    "$post_update_msg_id" "$post_update_msg" \
                    "$check_dep_bin" "$check_dep_cmd" \
                    "$probe_cmd" "$lock_file" "$stall_timeout"
                _reset_mgr_probe_cache
            }

            _refresh_found() {
                load_custom_managers
                local k
                for ((k=0; k<${#CUSTOM_FILES[@]}; k++)); do
                    if [[ "${CUSTOM_FILES[$k]}" == "$conf_file" ]]; then
                        found=$k
                        break
                    fi
                done
            }

            local _lbl_none _lbl_solo _lbl_always _lbl_std _lbl_follow
            _lbl_none="$(t "(none)")"
            _lbl_solo="$(t "(standalone)")"
            _lbl_always="$(t "(Always Runs)")"
            _lbl_std="$(t "(standard)")"
            _lbl_follow="$(t "(follow global)")"

            local sub_opt=(
                "toggle"$'\t'"$(e 🔄)$(tf "Toggle Status (Currently: %s)" "$status_str")"
                "autoconfirm"$'\t'"$(e 🤖)$(tf "Auto-Confirm (Currently: %s)" "$ac_display")"
                "priority"$'\t'"$(e 🔢)$(tf "Set Priority / Order (Currently: P:%s)" "$priority")"
                "group"$'\t'"$(e 📁)$(tf "Move to Group (Currently: %s)" "${group:-$_lbl_solo}")"
                "emoji"$'\t'"$(e 🎨)$(tf "Set Emoji (Currently: %s)" "$emoji")"
                "req"$'\t'"$(e 🔍)$(tf "Set Required Binary (Currently: %s)" "${requires_cmd:-$_lbl_none}")"
                "check"$'\t'"$(e 🔎)$(tf "Configure Check Updates (Currently: %s)" "${check_cmd:-$_lbl_always}")"
                "update"$'\t'"$(e 🚀)$(t "Set Update Command")"
                "flags"$'\t'"$(e 🚩)$(t "Set Flags & Extras")"
                "advanced"$'\t'"$(e ⚙️)$(t "Advanced Engine Settings (Probe, Lock, Timeout, Hold/Unhold, Post-Msg)")"
                "rename"$'\t'"$(e 🏷️)$(t "Rename Manager")"
                "delete"$'\t'"$(e 🗑️)$(t "Delete Manager")"
                "sep"$'\t'"---"
                "back"$'\t'"$(e 🔙)$(t "Back to Manager List")"
            )
            local cf_display="${flags_auto_confirm:-$_lbl_none}"
            [[ "$flags_auto_confirm" == "none" ]] && cf_display="$(t "none (non-interactive)")"
            local sub_prev_text
            sub_prev_text=$(cat <<SUB_PREV_EOF
=== $(e "$emoji") $name ===

  $(t "Status:")        $status_str
  $(t "Requires:")      ${requires_cmd:-$_lbl_none}
  $(t "Probe Cmd:")     ${probe_cmd:-$_lbl_none}
  $(t "Priority:")      $priority
  $(t "Group:")         ${group:-$_lbl_solo}

$(t "── Commands & Survey ──")
  $(t "Check:")         ${check_cmd:-$_lbl_always}
  $(t "Exit Code:")     ${check_exit_code:-$_lbl_std}
  $(t "Noise Filter:")  ${check_filter:-$_lbl_none}
  $(t "Fallback Cmd:")  ${check_timeout_fb:-$_lbl_none}
  $(t "Update:")        $update_cmd

$(t "── Flags ──")
  $(t "Persistent:")    ${flags:-$_lbl_none}
  $(t "Auto-Confirm:")  $ac_display
  $(t "Confirm Flag:")  $cf_display
  $(t "Interactive:")   ${flags_interactive:-$_lbl_none}
  $(t "Override:")      ${flags_override:-$_lbl_none}
  $(t "Color:")         ${color_flag:-$_lbl_none}

$(t "── Exclusions & Engine ──")
  $(t "Lock File:")     ${lock_file:-$_lbl_none}
  $(t "Stall Timeout:") ${stall_timeout:-$_lbl_follow}
  $(t "Flag:")          ${exclude_flag:-$_lbl_none}
  $(t "Join:")          ${exclude_join:-$_lbl_none}
  $(t "Hold Cmd:")      ${exclude_hold_cmd:-$_lbl_none}
  $(t "Unhold Cmd:")    ${exclude_unhold_cmd:-$_lbl_none}
  $(t "Post-Msg:")      ${post_update_msg:-$_lbl_none}
SUB_PREV_EOF
)
            local sub_choice
            sub_choice=$(export MGR_SUB_PREV="$sub_prev_text"; printf "%s\n" "${sub_opt[@]}" | fzf --height 22 --reverse --delimiter=$'\t' --with-nth=2.. \
                --header "$(tf "--- Manager: %s ---" "$name")" \
                --preview 'printf "%s\n" "$MGR_SUB_PREV"' --preview-window=right:55%:wrap)
            unset MGR_SUB_PREV

            local sub_key="${sub_choice%%$'\t'*}"
            [[ -z "$sub_key" || "$sub_key" == "back" ]] && break

            if [[ "$sub_key" == "toggle" ]]; then
                if [[ "$enabled" == "true" ]]; then enabled="false"; else enabled="true"; fi
                _save_current_mgr
                load_custom_managers

            elif [[ "$sub_key" == "autoconfirm" ]]; then
                local ac_opts=(
                    "global"$'\t'"$(e 🌐)$(tf "Follow global     — Inherit global setting (currently: %s)" "$global_ac_str")"
                    "on"$'\t'"$(e 🟢)$(t "ON unless forced  — Always auto-confirm with FLAGS_AUTO_CONFIRM")"
                    "off"$'\t'"$(e 🔴)$(t "OFF unless forced — Always prompt for manual confirmation")"
                )
                local ac_pick
                ac_pick=$(printf "%s\n" "${ac_opts[@]}" | fzf --height 10 --reverse --delimiter=$'\t' --with-nth=2.. \
                    --header "$(tf "--- Select Auto-Confirm Mode for %s ---" "$name")")
                local ac_key="${ac_pick%%$'\t'*}"
                if [[ "$ac_key" == "global" ]]; then
                    auto_confirm=""
                    _save_current_mgr
                    load_custom_managers
                    ui_ok "$(t "Auto-confirm mode set to: Follow global.")"
                elif [[ "$ac_key" == "on" ]]; then
                    auto_confirm="true"
                    _save_current_mgr
                    load_custom_managers
                    ui_ok "$(t "Auto-confirm mode set to: ON unless forced.")"
                elif [[ "$ac_key" == "off" ]]; then
                    auto_confirm="false"
                    _save_current_mgr
                    load_custom_managers
                    ui_ok "$(t "Auto-confirm mode set to: OFF unless forced.")"
                fi

            elif [[ "$sub_key" == "priority" ]]; then
                if [[ -n "$group" ]]; then
                    local grp_prev_p
                    grp_prev_p=$(_format_group_order_preview "$group")
                    local pri_actions=(
                        "top"$'\t'"$(e 🥇)$(tf "Promote to Active Winner (Top of '%s')" "$group")"
                        "up"$'\t'"$(e ⬆️)$(t "Move Up One Position (Higher Priority)")"
                        "down"$'\t'"$(e ⬇️)$(t "Move Down One Position (Lower Priority)")"
                        "bottom"$'\t'"$(e ⏬)$(tf "Demote to Last Fallback (Bottom of '%s')" "$group")"
                        "custom"$'\t'"$(e 🔢)$(t "Enter Custom Priority Number... (auto-resolves conflicts)")"
                        "back"$'\t'"$(e 🔙)$(t "Back")"
                    )
                    local p_act
                    p_act=$(export GRP_PREV="$grp_prev_p"; printf "%s\n" "${pri_actions[@]}" | fzf --height 14 --reverse --delimiter=$'\t' --with-nth=2.. \
                        --header "$(tf "--- Priority & Execution Order for %s (Group: %s) ---" "$name" "$group")" \
                        --preview 'printf "%s\n" "$GRP_PREV"' --preview-window=right:55%:wrap)
                    unset GRP_PREV

                    case "${p_act%%$'\t'*}" in
                        top)
                            _move_manager_in_group "$found" "top"
                            _refresh_found
                            priority="${CUSTOM_PRIORITIES[$found]}"
                            ui_ok "$(tf "Promoted '%s' to top of group '%s' (P:%s)." "$name" "$group" "$priority")"
                            ;;
                        up)
                            _move_manager_in_group "$found" "up"
                            _refresh_found
                            priority="${CUSTOM_PRIORITIES[$found]}"
                            ui_ok "$(tf "Moved '%s' up in group '%s' (P:%s)." "$name" "$group" "$priority")"
                            ;;
                        down)
                            _move_manager_in_group "$found" "down"
                            _refresh_found
                            priority="${CUSTOM_PRIORITIES[$found]}"
                            ui_ok "$(tf "Moved '%s' down in group '%s' (P:%s)." "$name" "$group" "$priority")"
                            ;;
                        bottom)
                            _move_manager_in_group "$found" "bottom"
                            _refresh_found
                            priority="${CUSTOM_PRIORITIES[$found]}"
                            ui_ok "$(tf "Moved '%s' to bottom of group '%s' (P:%s)." "$name" "$group" "$priority")"
                            ;;
                        custom)
                            echo -n "$(tf "Enter priority within group '%s' (integer, higher = preferred, current: %s): " "$group" "$priority")"
                            read -r r_pri
                            r_pri=$(trim "$r_pri")
                            if [[ -z "$r_pri" ]]; then
                                : # Keep current priority
                            elif [[ "$r_pri" =~ ^-?[0-9]+$ ]]; then
                                _set_manager_priority_conflict_free "$found" "$r_pri"
                                _refresh_found
                                priority="${CUSTOM_PRIORITIES[$found]}"
                                ui_ok "$(tf "Priority updated to %s (group order kept conflict-free)." "$priority")"
                            else
                                ui_error "$(t "Invalid priority number.")"
                            fi
                            ;;
                        *) ;;
                    esac
                else
                    echo -n "$(tf "Enter priority (integer, current: %s): " "$priority")"
                    read -r r_pri
                    r_pri=$(trim "$r_pri")
                    if [[ -z "$r_pri" ]]; then
                        : # Keep current priority
                    elif [[ "$r_pri" =~ ^-?[0-9]+$ ]]; then
                        priority="$r_pri"
                        _save_current_mgr
                        load_custom_managers
                        ui_ok "$(tf "Priority updated to %s." "$priority")"
                    else
                        ui_error "$(t "Invalid priority number.")"
                    fi
                fi

            elif [[ "$sub_key" == "emoji" ]]; then
                echo -n "$(tf "Enter emoji icon (current: %s): " "$emoji")"
                read -r r_emoji
                r_emoji=$(trim "$r_emoji")
                if [[ -n "$r_emoji" ]]; then
                    emoji="$r_emoji"
                    _save_current_mgr
                    load_custom_managers
                    ui_ok "$(t "Emoji updated.")"
                fi

            elif [[ "$sub_key" == "req" ]]; then
                printf '%s\n' "$(t "Enter binary name that must exist in PATH ('none' or 'clear' to remove, press Enter to keep):")"
                echo -n "$(tf "Required Binary [current: %s]: " "${requires_cmd:-$_lbl_none}")"
                read -r r_req
                r_req=$(trim "$r_req")
                if [[ "$r_req" == "none" || "$r_req" == "-" || "$r_req" == "clear" ]]; then
                    requires_cmd=""
                    _save_current_mgr
                    _refresh_found
                    ui_ok "$(t "Required binary check cleared.")"
                elif [[ -n "$r_req" ]]; then
                    requires_cmd="$r_req"
                    _save_current_mgr
                    _refresh_found
                    ui_ok "$(tf "Required binary check updated to: %s." "$requires_cmd")"
                fi

            elif [[ "$sub_key" == "check" ]]; then
                _edit_check_settings_menu "live"

            elif [[ "$sub_key" == "update" ]]; then
                printf '%s\n' "$(t "Enter command to apply package updates (mandatory):")"
                echo -n "$(tf "Update Command (current: %s): " "$update_cmd")"
                read -r r_update
                r_update=$(trim "$r_update")
                if [[ -n "$r_update" ]]; then
                    update_cmd="$r_update"
                    _save_current_mgr
                    load_custom_managers
                    ui_ok "$(t "Update command updated.")"
                else
                    ui_error "$(t "Update command cannot be empty.")"
                fi

            elif [[ "$sub_key" == "flags" ]]; then
                while true; do
                    local cf_disp="${flags_auto_confirm:-$_lbl_none}"
                    [[ "$flags_auto_confirm" == "none" ]] && cf_disp="$(t "none (non-interactive)")"
                    local int_disp="${flags_interactive:-$_lbl_none}"
                    local ov_disp="${flags_override:-$_lbl_none}"
                    local fl_disp="${flags:-$_lbl_none}"
                    local col_disp="${color_flag:-$_lbl_none}"
                    local exc_disp
                    exc_disp="$(tf "%s [join: %s]" "${exclude_flag:-$_lbl_none}" "${exclude_join:-,}")"

                    local flag_menu=(
                        "autoconfirm"$'\t'"$(e 🤖)$(tf "Auto-Confirm Flag / Preset    (Currently: %s)" "$cf_disp")"
                        "interactive"$'\t'"$(e 💬)$(tf "Manual Interactive Flag      (Currently: %s)" "$int_disp")"
                        "override"$'\t'"$(e 💥)$(tf "File Conflict Override Flag  (Currently: %s)" "$ov_disp")"
                        "extra"$'\t'"$(e 🚩)$(tf "Persistent Extra Flags       (Currently: %s)" "$fl_disp")"
                        "color"$'\t'"$(e 🌈)$(tf "Color Output Flag            (Currently: %s)" "$col_disp")"
                        "exclude"$'\t'"$(e 🚫)$(tf "Package Exclude Flag & Join  (Currently: %s)" "$exc_disp")"
                        "sep"$'\t'"---"
                        "back"$'\t'"$(e 🔙)$(t "Back to Manager Menu")"
                    )

                    local f_choice
                    f_choice=$(printf "%s\n" "${flag_menu[@]}" | \
                        _PV_AC="$(ui_heading "" "$(t "Auto-Confirm Flag / Preset")")"$'\n'"$(t "Flag passed during automatic/unattended runs (e.g. -y, --noconfirm, none, or yes |).\nMutually exclusive with Manual Interactive Flag.")" \
                        _PV_INT="$(ui_heading "" "$(t "Manual Interactive Flag")")"$'\n'"$(t "Flag passed during manual runs when interactive confirmation is requested (e.g. --interactive).\nMutually exclusive with Auto-Confirm Flag.")" \
                        _PV_OV="$(ui_heading "" "$(t "File Conflict Override Flag")")"$'\n'"$(t "Flag used during automatic retry when a file conflict is detected (e.g. --overwrite \"*\", --force-overwrite).")" \
                        _PV_EXT="$(ui_heading "" "$(t "Persistent Extra Flags")")"$'\n'"$(t "Flags always passed to the update command on every run (e.g. --needed --devel).")" \
                        _PV_COL="$(ui_heading "" "$(t "Color Output Flag")")"$'\n'"$(t "Flag to force colored output when Advance color output is enabled (e.g. --color=always).")" \
                        _PV_EXC="$(ui_heading "" "$(t "Package Exclude Flag & Join")")"$'\n'"$(t "Flag to exclude packages held from updates (e.g. --ignore, --exclude=).\nJoin mode specifies how multiple packages are joined (comma, space, or repeat).")" \
                        _PV_DEF="$(t "Select a flag to edit.")" \
                        fzf --height 16 --reverse --delimiter=$'\t' --with-nth=2.. \
                        --header "$(tf "--- Flags & Extras for %s ---" "$name")" \
                        --preview 'case {1} in
                            autoconfirm) printf "%b\n" "$_PV_AC" ;;
                            interactive) printf "%b\n" "$_PV_INT" ;;
                            override) printf "%b\n" "$_PV_OV" ;;
                            extra) printf "%b\n" "$_PV_EXT" ;;
                            color) printf "%b\n" "$_PV_COL" ;;
                            exclude) printf "%b\n" "$_PV_EXC" ;;
                            *) printf "%b\n" "$_PV_DEF" ;;
                        esac' --preview-window=right:50%:wrap)

                    local f_key="${f_choice%%$'\t'*}"
                    [[ -z "$f_key" || "$f_key" == "back" ]] && break

                    if [[ "$f_key" == "autoconfirm" ]]; then
                        if _select_confirm_mode "$flags_auto_confirm" "$flags_interactive"; then
                            flags_auto_confirm="$SEL_AUTO_CONFIRM"
                            flags_interactive="$SEL_INTERACTIVE"
                            auto_confirm="$SEL_AUTO_CONFIRM_MODE"
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Auto-confirm flag updated.")"
                        fi
                    elif [[ "$f_key" == "interactive" ]]; then
                        printf '%s\n' "$(t "Enter manual interactive flag (e.g. --interactive, 'clear' to remove, press Enter to keep):")"
                        echo -n "$(tf "Interactive Flag [current: %s]: " "${flags_interactive:-$_lbl_none}")"
                        read -r r_int
                        r_int=$(trim "$r_int")
                        if [[ "$r_int" == "clear" || "$r_int" == "none" || "$r_int" == "-" ]]; then
                            flags_interactive=""
                            auto_confirm=""
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Manual interactive flag cleared.")"
                        elif [[ -n "$r_int" ]]; then
                            flags_interactive="$r_int"
                            flags_auto_confirm=""  # Mutual exclusivity!
                            auto_confirm="false"
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Manual interactive flag set (auto-confirm flag cleared).")"
                        fi
                    elif [[ "$f_key" == "override" ]]; then
                        printf '%s\n' "$(t "Enter file conflict override flag (e.g. --overwrite '*', 'clear' to remove, press Enter to keep):")"
                        echo -n "$(tf "Override Flag [current: %s]: " "${flags_override:-$_lbl_none}")"
                        read -r r_over
                        r_over=$(trim "$r_over")
                        if [[ "$r_over" == "clear" || "$r_over" == "none" || "$r_over" == "-" ]]; then
                            flags_override=""
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Override flag cleared.")"
                        elif [[ -n "$r_over" ]]; then
                            flags_override="$r_over"
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "File conflict override flag updated.")"
                        fi
                    elif [[ "$f_key" == "extra" ]]; then
                        printf '%s\n' "$(t "Enter persistent extra flags (e.g. --needed --devel, 'clear' to remove, press Enter to keep):")"
                        echo -n "$(tf "Persistent Flags [current: %s]: " "${flags:-$_lbl_none}")"
                        read -r r_flags
                        r_flags=$(trim "$r_flags")
                        if [[ "$r_flags" == "clear" || "$r_flags" == "none" || "$r_flags" == "-" ]]; then
                            flags=""
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Persistent flags cleared.")"
                        elif [[ -n "$r_flags" ]]; then
                            flags="$r_flags"
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Persistent flags updated.")"
                        fi
                    elif [[ "$f_key" == "color" ]]; then
                        printf '%s\n' "$(t "Enter color output flag (e.g. --color=always, 'clear' to remove, press Enter to keep):")"
                        echo -n "$(tf "Color Flag [current: %s]: " "${color_flag:-$_lbl_none}")"
                        read -r r_color
                        r_color=$(trim "$r_color")
                        if [[ "$r_color" == "clear" || "$r_color" == "none" || "$r_color" == "-" ]]; then
                            color_flag=""
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Color flag cleared.")"
                        elif [[ -n "$r_color" ]]; then
                            color_flag="$r_color"
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Color output flag updated.")"
                        fi
                    elif [[ "$f_key" == "exclude" ]]; then
                        printf '%s\n' "$(t "Enter package exclude flag (e.g. --ignore, --exclude=, 'clear' to remove, press Enter to keep):")"
                        echo -n "$(tf "Exclude Flag [current: %s]: " "${exclude_flag:-$_lbl_none}")"
                        read -r r_excl
                        r_excl=$(trim "$r_excl")
                        if [[ "$r_excl" == "clear" || "$r_excl" == "none" || "$r_excl" == "-" ]]; then
                            exclude_flag=""
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Package exclude flag cleared.")"
                        elif [[ -z "$r_excl" && -z "$exclude_flag" ]]; then
                            : # Nothing changed, keep empty
                        else
                            [[ -n "$r_excl" ]] && exclude_flag="$r_excl"
                            if [[ -n "$exclude_flag" ]]; then
                                echo -n "$(tf "Enter exclude join mode (comma, space, or repeat) [current: %s]: " "${exclude_join:-,}")"
                                read -r r_join
                                r_join=$(trim "$r_join")
                                case "$r_join" in
                                    repeat|--repeat) exclude_join="repeat" ;;
                                    space|" ") exclude_join="space" ;;
                                    comma|",") exclude_join="," ;;
                                    *) [[ -n "$r_join" ]] && exclude_join="$r_join" ;;
                                esac
                            fi
                            _save_current_mgr
                            _refresh_found
                            ui_ok "$(t "Package exclude configuration updated.")"
                        fi
                    fi
                done

            elif [[ "$sub_key" == "advanced" ]]; then
                _edit_advanced_settings_menu "live"

            elif [[ "$sub_key" == "rename" ]]; then
                while true; do
                    echo -n "$(t "Enter new name: ")"
                    read -r new_name
                    new_name=$(trim "$new_name")
                    [[ -z "$new_name" || "$new_name" == "$name" ]] && break

                    if [[ "$new_name" == "." || "$new_name" == ".." || "$new_name" =~ [/\\:] ]]; then
                        ui_error "$(t "Manager name cannot contain slashes or colons. Choose another name.")"
                        continue
                    fi

                    local dup=false
                    local j
                    for ((j=0; j<${#CUSTOM_NAMES[@]}; j++)); do
                        if [[ "${CUSTOM_NAMES[$j],,}" == "${new_name,,}" ]]; then
                            dup=true
                            break
                        fi
                    done

                    if [[ "$dup" == true ]]; then
                        ui_error "$(tf "Manager name '%s' already exists. Choose another name." "$new_name")"
                    else
                        local old_file="$conf_file"
                        local new_dir="${conf_file%/*}"
                        local new_file="$new_dir/${new_name// /_}.conf"

                        name="$new_name"
                        conf_file="$new_file"
                        _save_current_mgr
                        if [[ "$old_file" != "$new_file" ]]; then
                            rm -f "$old_file"
                        fi

                        ui_ok "$(tf "Renamed manager to '%s'." "$new_name")"
                        break
                    fi
                done
                load_custom_managers
                break

            elif [[ "$sub_key" == "group" ]]; then
                local mv_groups
                mapfile -t mv_groups < <(get_all_groups)
                local mv_opts=()
                local _mg
                for _mg in "${mv_groups[@]}"; do
                    mv_opts+=("$_mg"$'\t'"$_mg")
                done
                mv_opts+=("__standalone__"$'\t'"$_lbl_solo")
                mv_opts+=("__new__"$'\t'"$(t "(new group)")")
                local mv_choice
                mv_choice=$(printf "%s\n" "${mv_opts[@]}" | fzf --height 10 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(tf "Move '%s' to which group?" "$name")")
                local mv_key="${mv_choice%%$'\t'*}"
                [[ -z "$mv_key" ]] && continue

                local new_group=""
                if [[ "$mv_key" == "__new__" ]]; then
                    echo -n "$(t "Enter new group name: ")"
                    read -r new_group
                    new_group=$(trim "$new_group")
                    new_group="${new_group//[\/\\\:]/}"
                    new_group=$(echo "$new_group" | tr '[:upper:]' '[:lower:]' | tr ' ' '_')
                    [[ -z "$new_group" ]] && continue
                elif [[ "$mv_key" != "__standalone__" ]]; then
                    new_group="$mv_key"
                fi

                if [[ "$new_group" == "$group" ]]; then
                    ui_info "$(tf "Manager '%s' is already in %s." "$name" "${group:-$_lbl_solo}")"
                    continue
                fi

                local new_dir="$CUSTOM_DIR"
                if [[ -n "$new_group" ]]; then
                    # Auto-resolve priority collision in target group
                    local conflict_mgr=""
                    local k
                    for ((k=0; k<${#CUSTOM_NAMES[@]}; k++)); do
                        [[ $k -eq $found ]] && continue
                        if [[ "${CUSTOM_GROUPS[$k]}" == "$new_group" && "${CUSTOM_PRIORITIES[$k]}" == "$priority" ]]; then
                            conflict_mgr="${CUSTOM_NAMES[$k]}"
                            break
                        fi
                    done
                    if [[ -n "$conflict_mgr" ]]; then
                        priority=$(_get_next_free_group_priority "$new_group" "highest")
                        ui_info "$(tf "Auto-assigned conflict-free priority P:%s in group '%s' (avoiding '%s')." "$priority" "$new_group" "$conflict_mgr")"
                    elif [[ "$priority" == "0" ]]; then
                        priority=$(_get_next_free_group_priority "$new_group" "highest")
                    fi
                    new_dir="$CUSTOM_DIR/$new_group"
                fi
                local new_file="$new_dir/${name// /_}.conf"

                local old_file="$conf_file"
                conf_file="$new_file"
                group="$new_group"
                _save_current_mgr
                if [[ "$old_file" != "$new_file" ]]; then
                    rm -f "$old_file"
                    local old_dir="${old_file%/*}"
                    [[ "$old_dir" != "$CUSTOM_DIR" && -d "$old_dir" ]] && rmdir "$old_dir" 2>/dev/null || true
                fi

                ui_ok "$(tf "Moved '%s' to %s." "$name" "${new_group:-$_lbl_solo}")"
                load_custom_managers
                break

            elif [[ "$sub_key" == "delete" ]]; then
                echo -n "$(tf "Are you sure you want to delete manager '%s'? [y/N]: " "$name")"
                read -r del_confirm
                if i18n_is_yes "$del_confirm"; then
                    local del_dir="${conf_file%/*}"
                    rm -f "$conf_file"
                    [[ "$del_dir" != "$CUSTOM_DIR" && -d "$del_dir" ]] && rmdir "$del_dir" 2>/dev/null || true
                    ui_ok "$(tf "Deleted manager '%s'." "$name")"
                    load_custom_managers
                    break
                fi
            fi
        done
    done
}

# --- CONFIG MANAGER SUBMENUS ---

_menu_snapshots() {
    local last_idx=0
    while true; do
        local s_pre="[OFF]"; [[ "$ALWAYS_PRE_SNAP" == true ]] && s_pre="[ON ]"
        local s_post="[OFF]"; [[ "$ALWAYS_POST_SNAP" == true ]] && s_post="[ON ]"
        local s_kpre="[OFF]"; [[ "$ALWAYS_KEEP_PRE" == true ]] && s_kpre="[ON ]"
        local s_kpost="[OFF]"; [[ "$ALWAYS_KEEP_POST" == true ]] && s_kpost="[ON ]"
        local s_clean="[OFF]"; [[ "$ALWAYS_CLEANUP" == true ]] && s_clean="[ON ]"
        local _lbl_none
        _lbl_none="$(t "none")"
        local s_age="[${SNAP_MIN_AGE:-$_lbl_none}]"

        local has_cp=true
        local req_cp=""
        if ! command -v checkpoint >/dev/null 2>&1; then
            has_cp=false
            local cp_warn="[!] "; [[ "$USE_EMOJI" == true ]] && cp_warn="⚠️ "
            req_cp="  ${cp_warn}$(t "requires Checkpoint")"
        fi

        local opt=(
            "pre"$'\t'"$(e 📸)$(tf "Pre-Update Snapshot        %s%s" "$s_pre" "$req_cp")"
            "post"$'\t'"$(e 📸)$(tf "Post-Update Snapshot       %s%s" "$s_post" "$req_cp")"
            "kpre"$'\t'"$(e 🔒)$(tf "Mark Pre-Snap as [KEEP]    %s%s" "$s_kpre" "$req_cp")"
            "kpost"$'\t'"$(e 🔒)$(tf "Mark Post-Snap as [KEEP]   %s%s" "$s_kpost" "$req_cp")"
            "cleanup"$'\t'"$(e 🧹)$(tf "Auto-Cleanup Old Snaps     %s%s" "$s_clean" "$req_cp")"
            "age"$'\t'"$(e ⏱️)$(tf "Snapshot Minimum Age       %s%s" "$s_age" "$req_cp")"
        )

        if [[ "$has_cp" == false ]]; then
            local s_skip="[OFF]"; [[ "$SKIP_CHECKPOINT_WARNING" == true ]] && s_skip="[ON ]"
            opt+=(
                "sep"$'\t'"---"
                "skip_warn"$'\t'"$(e 🔕)$(tf "Skip Checkpoint Warning    %s" "$s_skip")"
            )
        fi

        opt+=(
            "sep"$'\t'"---"
            "back"$'\t'"$(e 🔙)$(t "Back to Main Menu")"
        )

        local bind_args=()
        [[ $last_idx -gt 0 ]] && bind_args=(--bind "start:pos($((last_idx + 1)))")

        local choice
        choice=$(printf "%s\n" "${opt[@]}" | \
            _PV_PRE="$(ui_heading "📸" "$(t "Pre-Update Snapshot")")"$'\n'"$(t "Creates an automatic system backup right BEFORE any packages are downloaded or updated.\n\nWhy use this?\nIf an update fails halfway or corrupts your display drivers, you can revert back to your exact previous state in seconds.\n\nExample:\nA kernel update causes a black screen on boot. Reboot into your GRUB or systemd-boot menu, select the pre-update snapshot, and your computer works again.\n\nDefault: true")" \
            _PV_POST="$(ui_heading "📸" "$(t "Post-Update Snapshot")")"$'\n'"$(t "Creates an automatic system backup immediately AFTER all updates finish successfully.\n\nWhy use this?\nMarks a verified \"known-good\" checkpoint with all your newest package updates in place.\n\nDefault: true")" \
            _PV_KPRE="$(ui_heading "🔒" "$(t "Protect Pre-Snap [KEEP]")")"$'\n'"$(t "Locks pre-update backups so automated cleanup tools will NEVER delete them.\n\nWhy use this?\nNormal snapshots are deleted when the snapshot limit is reached. A [KEEP] snapshot is permanent until you manually delete it.\n\nExample:\nBefore doing a massive distribution upgrade, keeping the backup guarantees you can restore it weeks later.\n\nDefault: false")" \
            _PV_KPOST="$(ui_heading "🔒" "$(t "Protect Post-Snap [KEEP]")")"$'\n'"$(t "Locks post-update backups with the [KEEP] tag so they are never deleted by auto-cleanup.\n\nDefault: false")" \
            _PV_CLEAN="$(ui_heading "🧹" "$(t "Auto-Cleanup Old Snapshots")")"$'\n'"$(t "Automatically prunes older unkept backups when you exceed the retention limit configured in Checkpoint (default: 6).\n\nWhy use this?\nPrevents your hard drive or SSD from filling up with old backups over time. Protected [KEEP] backups are never deleted.\n\nDefault: true")" \
            _PV_AGE="$(ui_heading "⏱️" "$(t "Snapshot Minimum Age")")"$'\n'"$(t "Skips creating a new pre-snapshot if a recent backup was already created within this time window.\n\nWhy use this?\nIf you run Advance multiple times in a row, this prevents wasting disk space on redundant snapshots.\n\nSupported Formats:\n  • 30s (30 seconds)\n  • 10m (10 minutes)\n  • 2h  (2 hours)\n  • 1d  (1 day)\n\nLeave empty to always create snapshots.")" \
            _PV_SKIP="$(ui_heading "🔕" "$(t "Skip Checkpoint Warning")")"$'\n'"$(t "When Checkpoint is not installed, Advance asks whether to proceed without snapshots.\n\nTurning this ON permanently suppresses the prompt and always proceeds directly with snapshots disabled, showing a reminder instead.\n\nDefault: false")" \
            _PV_DEF="$(t "Select an option to view details and examples.")" \
            fzf --height 20 --reverse "${bind_args[@]}" --delimiter=$'\t' --with-nth=2.. \
            --header "$(t "--- Snapshots & Safety Settings ---")" \
            --preview 'case {1} in
                pre) printf "%b\n" "$_PV_PRE" ;;
                post) printf "%b\n" "$_PV_POST" ;;
                kpre) printf "%b\n" "$_PV_KPRE" ;;
                kpost) printf "%b\n" "$_PV_KPOST" ;;
                cleanup) printf "%b\n" "$_PV_CLEAN" ;;
                age) printf "%b\n" "$_PV_AGE" ;;
                skip_warn) printf "%b\n" "$_PV_SKIP" ;;
                *) printf "%b\n" "$_PV_DEF" ;;
            esac' --preview-window=right:55%:wrap)

        local c_key="${choice%%$'\t'*}"
        [[ -z "$c_key" || "$c_key" == "back" ]] && return 0

        # Save cursor position
        local idx=0
        for item in "${opt[@]}"; do
            if [[ "${item%%$'\t'*}" == "$c_key" ]]; then last_idx=$idx; break; fi
            ((idx++))
        done

        case "$c_key" in
            pre) [[ "$ALWAYS_PRE_SNAP" == true ]] && ALWAYS_PRE_SNAP=false || ALWAYS_PRE_SNAP=true ;;
            post) [[ "$ALWAYS_POST_SNAP" == true ]] && ALWAYS_POST_SNAP=false || ALWAYS_POST_SNAP=true ;;
            kpre) [[ "$ALWAYS_KEEP_PRE" == true ]] && ALWAYS_KEEP_PRE=false || ALWAYS_KEEP_PRE=true ;;
            kpost) [[ "$ALWAYS_KEEP_POST" == true ]] && ALWAYS_KEEP_POST=false || ALWAYS_KEEP_POST=true ;;
            cleanup) [[ "$ALWAYS_CLEANUP" == true ]] && ALWAYS_CLEANUP=false || ALWAYS_CLEANUP=true ;;
            age)
                local input_age
                read -p "$(tf "Enter minimum age (e.g. 10m, 2h, 1d, current: %s): " "${SNAP_MIN_AGE:-$_lbl_none}")" input_age
                input_age=$(trim "$input_age")
                SNAP_MIN_AGE="$input_age" ;;
            skip_warn) [[ "$SKIP_CHECKPOINT_WARNING" == true ]] && SKIP_CHECKPOINT_WARNING=false || SKIP_CHECKPOINT_WARNING=true ;;
        esac
    done
}

_menu_execution() {
    local last_idx=0
    while true; do
        local s_ac="[OFF]"; [[ "$AUTO_CONFIRM" != false ]] && s_ac="[ON ]"
        local s_inf="[OFF]"; [[ "$INFINITE_RETRIES" == true ]] && s_inf="[ON ]"
        local s_ret="[$AUTO_RETRIES]"
        local s_upd="[${SELF_UPDATE_CHECK^^}]"
        local s_stall="[OFF]"
        [[ -n "$STALL_TIMEOUT" && "$STALL_TIMEOUT" =~ ^[0-9]+$ && "$STALL_TIMEOUT" -gt 0 ]] && s_stall="[${STALL_TIMEOUT}s]"

        local opt=(
            "autoconfirm"$'\t'"$(e 🤖)$(tf "Global Auto-Confirm        %s" "$s_ac")"
            "stall"$'\t'"$(e ⏱️)$(tf "Stalled-Command Watchdog   %s" "$s_stall")"
            "retries"$'\t'"$(e 🔟)$(tf "Auto-Retries Limit         %s" "$s_ret")"
            "infinite"$'\t'"$(e ♾️)$(tf "Infinite Retries Mode      %s" "$s_inf")"
            "self_update"$'\t'"$(e 🔄)$(tf "Self-Update Check          %s" "$s_upd")"
            "sep"$'\t'"---"
            "back"$'\t'"$(e 🔙)$(t "Back to Main Menu")"
        )

        local bind_args=()
        [[ $last_idx -gt 0 ]] && bind_args=(--bind "start:pos($((last_idx + 1)))")

        local choice
        choice=$(printf "%s\n" "${opt[@]}" | \
            _PV_AC="$(ui_heading "🤖" "$(t "Global Auto-Confirm")")"$'\n'"$(t "When enabled, Advance automatically appends auto-confirm flags (e.g. --noconfirm, -y) to update commands for all managers set to \"Follow global\".\n\nWhen disabled, managers will prompt you interactively unless their per-manager setting is \"ON unless forced\".\n\nDefault: true (seamless updates)")" \
            _PV_STALL="$(ui_heading "⏱️" "$(t "Stalled-Command Inactivity Watchdog")")"$'\n'"$(t "Monitors running update commands for output activity and triggers a stall alert if no output is produced for this timeframe.\n\nWhy use this?\nIf a package manager freezes due to an unreachable mirror, hung TCP connection, or silent prompt, Advance will detect the stall and alert you with an audible bell and desktop notification, offering to Wait, Terminate & Escalate, or Abort.\n\nValues:\n• 0 or off: Disabled by default (commands run indefinitely until completion or Ctrl+C)\n• Duration: 180s, 3m, 300s (alerts if no output is produced for this duration)\n\nNote: Individual managers can override this in their Advanced Engine Settings.\n\nDefault: 0 (disabled)")" \
            _PV_RET="$(ui_heading "🔟" "$(t "Auto-Retries Limit")")"$'\n'"$(t "How many times Advance silently retries a failed command before stopping to ask you what to do.\n\nWhy use this?\nGreat for handling brief network glitches or mirror timeouts during package downloads without stopping.\n\nValues:\n• 0: Stop and ask immediately on error\n• 1, 2, 3...: Retry up to N times before asking\n\nDefault: 1")" \
            _PV_INF="$(ui_heading "♾️" "$(t "Infinite Retries Mode")")"$'\n'"$(t "Continuously retries failed commands until they succeed.\n\nWhy use this?\nIdeal for unattended background updates or very flaky, slow, or rural internet connections.\n\nCaution:\nIf a package has a broken dependency or conflict, this will loop until manually cancelled with Ctrl+C.\n\nDefault: false")" \
            _PV_UPD="$(ui_heading "🔄" "$(t "Self-Update Check")")"$'\n'"$(t "Controls how Advance checks for new versions and commits from GitHub.\n\nModes:\n• prompt: Interactive banner asking [Y/n/a/d] when updates are found (Default)\n• notify: Non-intrusive notification banner only (never pauses CLI)\n• auto: Silently and automatically update Advance before running tasks\n• off: Disable automatic update checks entirely\n\nDefault: prompt")" \
            _PV_DEF="$(t "Select an option to view details and examples.")" \
            fzf --height 20 --reverse "${bind_args[@]}" --delimiter=$'\t' --with-nth=2.. \
            --header "$(t "--- Execution & Error Handling ---")" \
            --preview 'case {1} in
                autoconfirm) printf "%b\n" "$_PV_AC" ;;
                stall) printf "%b\n" "$_PV_STALL" ;;
                retries) printf "%b\n" "$_PV_RET" ;;
                infinite) printf "%b\n" "$_PV_INF" ;;
                self_update) printf "%b\n" "$_PV_UPD" ;;
                *) printf "%b\n" "$_PV_DEF" ;;
            esac' --preview-window=right:55%:wrap)

        local c_key="${choice%%$'\t'*}"
        [[ -z "$c_key" || "$c_key" == "back" ]] && return 0

        local idx=0
        for item in "${opt[@]}"; do
            if [[ "${item%%$'\t'*}" == "$c_key" ]]; then last_idx=$idx; break; fi
            ((idx++))
        done

        case "$c_key" in
            autoconfirm)
                [[ "$AUTO_CONFIRM" != false ]] && AUTO_CONFIRM=false || AUTO_CONFIRM=true ;;
            stall)
                local cur_st_disp
                cur_st_disp="$(t "0 (disabled)")"
                [[ -n "$STALL_TIMEOUT" && "$STALL_TIMEOUT" =~ ^[0-9]+$ && "$STALL_TIMEOUT" -gt 0 ]] && cur_st_disp="${STALL_TIMEOUT}s"
                printf '%s\n' "$(tf "Enter default inactivity timeout (e.g. 180s, 3m, 0 to disable) [current: %s]:" "$cur_st_disp")"
                local input_st
                read -r input_st
                input_st=$(trim "$input_st")
                if [[ "$input_st" == "0" || "$input_st" == "off" || "$input_st" == "disable"* ]]; then
                    STALL_TIMEOUT=0
                    save_config
                    ui_ok "$(t "Default stalled-command watchdog disabled.")"
                elif [[ -n "$input_st" ]]; then
                    local parsed_st
                    parsed_st=$(parse_duration "$input_st")
                    if [[ "$parsed_st" =~ ^[0-9]+$ ]]; then
                        STALL_TIMEOUT="$parsed_st"
                        save_config
                        ui_ok "$(tf "Default stalled-command watchdog set to %ss." "$STALL_TIMEOUT")"
                    else
                        ui_warn "$(t "Invalid duration format. Example: 180s, 3m, 300.")"
                    fi
                fi
                ;;
            retries)
                local input_retries
                read -p "$(tf "Enter retry limit (0 for always ask, current: %s): " "$AUTO_RETRIES")" input_retries
                input_retries=$(trim "$input_retries")
                [[ "$input_retries" =~ ^[0-9]+$ ]] && AUTO_RETRIES="$input_retries" ;;
            infinite)
                [[ "$INFINITE_RETRIES" == true ]] && INFINITE_RETRIES=false || INFINITE_RETRIES=true ;;
            self_update)
                local modes=(
                    "prompt"$'\t'"$(e 💬)$(t "prompt  — Interactive banner: ask [Y/n/a/d] when update is available (Default)")"
                    "notify"$'\t'"$(e 🔔)$(t "notify  — Notification banner only (never pauses execution)")"
                    "auto"$'\t'"$(e ⚡)$(t "auto    — Automatically update before running tasks")"
                    "off"$'\t'"$(e 🚫)$(t "off     — Disable automatic self-update checks")"
                )
                local m_choice
                m_choice=$(printf "%s\n" "${modes[@]}" | fzf --height 10 --reverse --delimiter=$'\t' --with-nth=2.. \
                    --header "$(tf "Select Self-Update Check Mode (Current: %s)" "$SELF_UPDATE_CHECK")")
                case "${m_choice%%$'\t'*}" in
                    prompt) SELF_UPDATE_CHECK="prompt" ;;
                    notify) SELF_UPDATE_CHECK="notify" ;;
                    auto)   SELF_UPDATE_CHECK="auto" ;;
                    off)    SELF_UPDATE_CHECK="off" ;;
                esac
                ;;
        esac
    done
}

_menu_appearance() {
    local last_idx=0
    while true; do
        local s_em="[OFF]"; [[ "$USE_EMOJI" == true ]] && s_em="[ON ]"
        local s_col="[OFF]"; [[ "$USE_COLOR" == true ]] && s_col="[ON ]"
        local s_lang="[${UI_LANG:-auto}]"

        local opt=(
            "emoji"$'\t'"$(e 🎨)$(tf "Terminal Icons / Emojis    %s" "$s_em")"
            "color"$'\t'"$(e 🌈)$(tf "ANSI Syntax Colors         %s" "$s_col")"
            "lang"$'\t'"$(e 🌐)$(tf "Language                   %s" "$s_lang")"
            "reset_msg"$'\t'"$(e 🔄)$(t "Reset Dismissed Messages")"
            "sep"$'\t'"---"
            "back"$'\t'"$(e 🔙)$(t "Back to Main Menu")"
        )

        local bind_args=()
        [[ $last_idx -gt 0 ]] && bind_args=(--bind "start:pos($((last_idx + 1)))")

        local choice
        choice=$(printf "%s\n" "${opt[@]}" | \
            _PV_EMOJI="$(ui_heading "🎨" "$(t "Terminal Icons / Emojis")")"$'\n'"$(t "Displays friendly graphical icons (📦, 🖥️, ✅, ⚠️, ❌) next to tasks and headers.\n\nWhen to turn off:\nIf your terminal font does not support emojis and shows them as empty rectangles [▯] or question marks [?].\n\nDefault: true")" \
            _PV_COLOR="$(ui_heading "🌈" "$(t "ANSI Syntax Colors")")"$'\n'"$(t "Color-codes commands, statuses, and headers (green for success, red for errors, cyan for info).\n\nWhen to turn off:\nIf using a monochrome terminal or piping output to plain text files.\n\nDefault: true")" \
            _PV_LANG="$(ui_heading "🌐" "$(t "Interface Language")")"$'\n'"$(t "Select the display language for Advance menus and messages.\n\n• auto: Follow your system locale (LC_ALL / LANG)\n• en:   English\n• Other installed locales (e.g. it)\n\nDefault: auto")" \
            _PV_RESET="$(ui_heading "🔄" "$(t "Reset Dismissed Messages")")"$'\n'"$(t "Advance displays helpful tips and suggestions that can be permanently dismissed by pressing 'D'.\n\nSelecting this option clears the list of dismissed messages so they can appear again if triggered.")" \
            _PV_DEF="$(t "Select an option to view details and examples.")" \
            fzf --height 20 --reverse "${bind_args[@]}" --delimiter=$'\t' --with-nth=2.. \
            --header "$(t "--- Interface & Appearance ---")" \
            --preview 'case {1} in
                emoji) printf "%b\n" "$_PV_EMOJI" ;;
                color) printf "%b\n" "$_PV_COLOR" ;;
                lang) printf "%b\n" "$_PV_LANG" ;;
                reset_msg) printf "%b\n" "$_PV_RESET" ;;
                *) printf "%b\n" "$_PV_DEF" ;;
            esac' --preview-window=right:55%:wrap)

        local c_key="${choice%%$'\t'*}"
        [[ -z "$c_key" || "$c_key" == "back" ]] && return 0

        local idx=0
        for item in "${opt[@]}"; do
            if [[ "${item%%$'\t'*}" == "$c_key" ]]; then last_idx=$idx; break; fi
            ((idx++))
        done

        case "$c_key" in
            emoji) [[ "$USE_EMOJI" == true ]] && USE_EMOJI=false || USE_EMOJI=true ;;
            color) [[ "$USE_COLOR" == true ]] && USE_COLOR=false || USE_COLOR=true; setup_colors ;;
            lang)
                local -a lang_opts=()
                local lcode
                while IFS= read -r lcode; do
                    [[ -z "$lcode" ]] && continue
                    case "$lcode" in
                        auto) lang_opts+=("auto"$'\t'"$(t "auto — Follow system locale")") ;;
                        en)   lang_opts+=("en"$'\t'"$(t "en   — English")") ;;
                        it)   lang_opts+=("it"$'\t'"$(t "it   — Italiano")") ;;
                        *)    lang_opts+=("$lcode"$'\t'"$lcode") ;;
                    esac
                done < <(i18n_available_langs)
                local l_pick
                l_pick=$(printf "%s\n" "${lang_opts[@]}" | fzf --height 10 --reverse --delimiter=$'\t' --with-nth=2.. \
                    --header "$(tf "Select Interface Language (Current: %s)" "${UI_LANG:-auto}")")
                local l_key="${l_pick%%$'\t'*}"
                if [[ -n "$l_key" ]]; then
                    UI_LANG="$l_key"
                    i18n_init "$UI_LANG"
                fi
                ;;
            reset_msg)
                local d_file="$DISMISSED_FILE"
                if [[ -f "$d_file" ]]; then
                    rm -f "$d_file"
                    ui_ok "$(t "Dismissed messages have been reset.")"
                else
                    ui_info "$(t "No dismissed messages to reset.")"
                fi
                sleep 1 ;;
        esac
    done
}

# --- CONFIG MANAGER (CATEGORIZED HUB) ---
manage_config() {
    if ! ensure_fzf; then return 1; fi
    local init_emoji=$USE_EMOJI; local init_color=$USE_COLOR
    local init_lang="${UI_LANG:-auto}"
    local init_pre=$ALWAYS_PRE_SNAP; local init_post=$ALWAYS_POST_SNAP; local init_cleanup=$ALWAYS_CLEANUP
    local init_kpre=$ALWAYS_KEEP_PRE; local init_kpost=$ALWAYS_KEEP_POST
    local init_retries=$AUTO_RETRIES; local init_inf=$INFINITE_RETRIES
    local init_snap_age=$SNAP_MIN_AGE
    local init_auto_confirm=$AUTO_CONFIRM
    local init_skip_checkpoint_warning=$SKIP_CHECKPOINT_WARNING
    local init_self_update_check=$SELF_UPDATE_CHECK
    local last_idx=0
    local mgr_summary
    mgr_summary=$(get_active_managers_summary)
    local _prev_cache_key=""
    local prev_changelog="" prev_dev="" prev_save="" prev_discard=""

    while true; do
        local _lbl_none
        _lbl_none="$(t "(none)")"
        local _cur_prev_key="${UI_LANG:-auto}:${USE_EMOJI}:${USE_COLOR}"
        if [[ "$_cur_prev_key" != "$_prev_cache_key" ]]; then
            _prev_cache_key="$_cur_prev_key"
            prev_changelog=$(cat <<EOF
$(ui_heading "📜" "$(t "View Changelog / What's New")")
$(t "Browse version release notes and update history.")

$(t "Select this item to open the interactive version browser.")

$(display_changelog "latest" 2>/dev/null || true)
EOF
)
            prev_dev=$(cat <<EOF
$(ui_heading "🚧" "$(t "Features in Development (Upcoming)")")
$(t "Upcoming user-facing features planned for future releases.")

$(display_changelog "Unreleased" 2>/dev/null || true)
EOF
)
            prev_save=$(cat <<EOF
$(ui_heading "💾" "$(t "Save and Return")")
$(tf "Permanently write all changes made during this session to your configuration file (%s)." "$(tilde_path "$CONFIG_FILE")")
EOF
)
            prev_discard=$(cat <<EOF
$(ui_heading "❌" "$(t "Discard and Exit")")
$(t "Revert all settings back to their original values from when this menu was opened and exit.")
EOF
)
        fi

        local opt=(
            "pkgs"$'\t'"$(e 📦)$(t "Package Managers")"
            "snaps"$'\t'"$(e 📸)$(t "Snapshots & Safety (Checkpoint)")"
            "exec"$'\t'"$(e ⚡)$(t "Execution & Error Handling")"
            "ui"$'\t'"$(e 🎨)$(t "Interface & Appearance")"
            "changelog"$'\t'"$(e 📜)$(t "View Changelog / What's New")"
            "dev"$'\t'"$(e 🚧)$(t "Features in Development [Preview]")"
            "sep"$'\t'"---"
            "save"$'\t'"$(e ✅)$(t "Save and Return")"
            "discard"$'\t'"$(e ❌)$(t "Discard and Exit")"
        )

        local prev_pkgs prev_snaps prev_exec prev_ui
        prev_pkgs=$(cat <<EOF
$(ui_heading "📦" "$(t "Package Managers")")
$(t "Linux uses package managers to install and update apps and system tools.")

$(t "Here you can:")
$(t "• Enable or disable specific managers")
$(t "• Reorder group & manager priorities (Alt+Up / Alt+Down)")
$(t "• Add new community or custom updater scripts")

$(t "Active Execution Plan:")
$mgr_summary
EOF
)
        prev_snaps=$(cat <<EOF
$(ui_heading "📸" "$(t "Snapshots & Safety")")
$(t "Snapshots are instant system savepoints. If an update breaks your display drivers or Wi-Fi, you can revert back to how your system was before the update in seconds.")

$(t "Requires Checkpoint utility.")

$(t "Current Settings:")
• $(t "Pre-Update Backup:")  $ALWAYS_PRE_SNAP
• $(t "Post-Update Backup:") $ALWAYS_POST_SNAP
• $(t "Protect Pre-Snap:")   $ALWAYS_KEEP_PRE
• $(t "Protect Post-Snap:")  $ALWAYS_KEEP_POST
• $(t "Auto-Cleanup Old:")   $ALWAYS_CLEANUP
• $(t "Snapshot Min Age:")   ${SNAP_MIN_AGE:-$_lbl_none}
EOF
)
        prev_exec=$(cat <<EOF
$(ui_heading "⚡" "$(t "Execution & Error Handling")")
$(t "Controls how Advance handles network drops, download errors, and auto-confirmation.")

$(t "Current Settings:")
• $(t "Global Auto-Confirm:") $AUTO_CONFIRM
• $(t "Auto-Retries Limit:")  $AUTO_RETRIES
• $(t "Infinite Retries:")    $INFINITE_RETRIES
• $(t "Self-Update Check:")   $SELF_UPDATE_CHECK
EOF
)
        prev_ui=$(cat <<EOF
$(ui_heading "🎨" "$(t "Interface & Appearance")")
$(t "Customize visual styling in your terminal window.")

$(t "Current Settings:")
• $(t "Icons / Emojis:")     $USE_EMOJI
• $(t "Syntax Colors:")      $USE_COLOR
• $(t "Language:")           ${UI_LANG:-auto}
EOF
)

        local bind_args=()
        [[ $last_idx -gt 0 ]] && bind_args=(--bind "start:pos($((last_idx + 1)))")

        local choice
        choice=$(
            export CFG_PREV_PKGS="$prev_pkgs"
            export CFG_PREV_SNAPS="$prev_snaps"
            export CFG_PREV_EXEC="$prev_exec"
            export CFG_PREV_UI="$prev_ui"
            export CFG_PREV_CHANGELOG="$prev_changelog"
            export CFG_PREV_DEV="$prev_dev"
            export CFG_PREV_SAVE="$prev_save"
            export CFG_PREV_DISCARD="$prev_discard"
            CFG_PREV_DEF="$(t "Select a category to view details and options.")"
            export CFG_PREV_DEF
            printf "%s\n" "${opt[@]}" | fzf --height 20 --reverse "${bind_args[@]}" --delimiter=$'\t' --with-nth=2.. \
                --header "$(t "--- Advance Configuration Hub ---")" \
                --preview 'case {1} in
                    pkgs) printf "%s\n" "$CFG_PREV_PKGS" ;;
                    snaps) printf "%s\n" "$CFG_PREV_SNAPS" ;;
                    exec) printf "%s\n" "$CFG_PREV_EXEC" ;;
                    ui) printf "%s\n" "$CFG_PREV_UI" ;;
                    changelog) printf "%s\n" "$CFG_PREV_CHANGELOG" ;;
                    dev) printf "%s\n" "$CFG_PREV_DEV" ;;
                    save) printf "%s\n" "$CFG_PREV_SAVE" ;;
                    discard) printf "%s\n" "$CFG_PREV_DISCARD" ;;
                    *) printf "%s\n" "$CFG_PREV_DEF" ;;
                esac' --preview-window=right:55%:wrap
        )

        local c_key="${choice%%$'\t'*}"
        [[ -z "$c_key" ]] && c_key="discard"

        local idx=0
        for item in "${opt[@]}"; do
            if [[ "${item%%$'\t'*}" == "$c_key" ]]; then last_idx=$idx; break; fi
            ((++idx))
        done

        case "$c_key" in
            pkgs)
                manage_custom_managers_menu
                mgr_summary=$(get_active_managers_summary)
                ;;
            snaps) _menu_snapshots ;;
            exec) _menu_execution ;;
            ui) _menu_appearance ;;
            changelog)
                browse_changelog_interactive
                local r=$?
                if [[ $r -eq 2 ]]; then
                    echo ""
                    read -rp "$(t "Press Enter to return to configuration menu...")" _dummy
                fi
                ;;
            dev)
                echo ""
                display_changelog "Unreleased"
                echo ""
                read -rp "$(t "Press Enter to return to configuration menu...")" _dummy
                ;;
            save) save_config; ui_ok "$(t "Configuration saved successfully.")"; break ;;
            discard)
                USE_EMOJI=$init_emoji; USE_COLOR=$init_color
                if [[ "${UI_LANG:-auto}" != "$init_lang" ]]; then
                    UI_LANG="$init_lang"
                    i18n_init "$UI_LANG"
                fi
                ALWAYS_PRE_SNAP=$init_pre; ALWAYS_POST_SNAP=$init_post; ALWAYS_CLEANUP=$init_cleanup
                ALWAYS_KEEP_PRE=$init_kpre; ALWAYS_KEEP_POST=$init_kpost; AUTO_RETRIES=$init_retries; INFINITE_RETRIES=$init_inf
                SNAP_MIN_AGE=$init_snap_age; AUTO_CONFIRM=$init_auto_confirm; SKIP_CHECKPOINT_WARNING=$init_skip_checkpoint_warning
                SELF_UPDATE_CHECK=$init_self_update_check
                ui_info "$(t "Changes discarded.")"; break ;;
            *) continue ;;
        esac
    done
}

_self_update_tarball() {
    local force_repair="${1:-false}"
    if ! command -v tar >/dev/null 2>&1; then
        ui_error "$(t "Self-update requires tar.")"
        return 1
    fi
    if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
        ui_error "$(t "Self-update requires either curl or wget.")"
        return 1
    fi

    local ch_file="$SOURCE_DIR/.install-channel"
    local ch_channel="public" ch_archive="" ch_raw=""
    while IFS='=' read -r k v || [[ -n "$k" ]]; do
        case "$k" in
            CHANNEL) ch_channel="$v" ;;
            ARCHIVE_URL) ch_archive="$v" ;;
            RAW_SCRIPT_URL) ch_raw="$v" ;;
        esac
    done < "$ch_file"
    if [[ "$ch_channel" != "public" ]]; then
        ui_error "$(tf "Unsupported install channel '%s' in %s." "$ch_channel" "$ch_file")"
        return 1
    fi

    local archive_url="${ADVANCE_ARCHIVE_URL:-${ch_archive:-https://github.com/Stiggimy/advance/archive/refs/heads/master.tar.gz}}"
    local raw_url="${ADVANCE_RAW_SCRIPT_URL:-${ch_raw:-https://raw.githubusercontent.com/Stiggimy/advance/master/advance}}"
    local cache_dir="${ADVANCE_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/advance}"
    local install_pending="$cache_dir/self_update.install-pending"
    local lock_file="$cache_dir/self_update.lock"
    local old_ver="$VERSION" old_build="${BUILD:-0}"

    (
        if command -v flock >/dev/null 2>&1; then
            mkdir -p "$cache_dir" || exit 1
            exec 9>"$lock_file"
            flock -n 9 || {
                ui_error "$(t "Another Advance self-update is already in progress.")"
                exit 1
            }
        fi

        local needs_repair="$force_repair"
        local launcher="$HOME/.local/bin/advance"
        if [[ "$needs_repair" != true && -L "$launcher" && "$(readlink -f "$launcher" 2>/dev/null || true)" == "$SOURCE_DIR/advance" ]]; then
            local data_dir="${ADVANCE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/advance}"
            local man_file="${XDG_DATA_HOME:-$HOME/.local/share}/man/man1/advance.1"
            if [[ ! -d "$data_dir/catalog" || ! -f "$man_file" || ! -d "$data_dir/lib" ]]; then
                needs_repair=true
            fi
        fi

        ui_info "$(t "Checking for Advance updates...")"
        local parent_dir
        parent_dir=$(dirname "$SOURCE_DIR")
        local staging
        staging=$(mktemp -d "$parent_dir/.update.XXXXXXXX") || exit 1
        trap 'rm -rf -- "$staging"' EXIT

        local rem_ver="" rem_build="" is_newer=false
        if _http_download_file "$raw_url" "$staging/remote_script"; then
            rem_ver=$(grep '^VERSION=' "$staging/remote_script" 2>/dev/null | head -n 1 | cut -d'"' -f2)
            rem_build=$(grep '^BUILD=' "$staging/remote_script" 2>/dev/null | head -n 1 | cut -d'"' -f2)
            if _version_is_newer "$old_ver" "$old_build" "$rem_ver" "$rem_build"; then
                is_newer=true
            fi
        elif [[ "$needs_repair" != true && ! -f "$install_pending" ]]; then
            exit 1
        fi

        if [[ "$is_newer" != true && ! -f "$install_pending" && "$needs_repair" != true ]]; then
            exit 10
        fi

        if [[ "$is_newer" == true ]]; then
            if [[ -n "$rem_build" ]]; then
                ui_info "$(tf "Downloading Advance v%s (build %s)..." "$rem_ver" "$rem_build")"
            else
                ui_info "$(tf "Downloading Advance v%s..." "$rem_ver")"
            fi
            _http_download_file "$archive_url" "$staging/archive.tar.gz" || exit $?
            mkdir -p "$staging/extract"
            tar -xzf "$staging/archive.tar.gz" -C "$staging/extract" || {
                ui_error "$(t "Failed to extract Advance update archive.")"
                exit 1
            }
            local extracted
            extracted=$(find "$staging/extract" -mindepth 1 -maxdepth 1 -type d | head -n 1)
            if [[ -z "$extracted" || ! -f "$extracted/advance" || ! -f "$extracted/install.sh" ]]; then
                ui_error "$(t "Downloaded archive is missing required Advance files.")"
                exit 1
            fi
            {
                echo "CHANNEL=public"
                echo "METHOD=tarball"
                echo "ARCHIVE_URL=$archive_url"
                echo "RAW_SCRIPT_URL=$raw_url"
            } > "$extracted/.install-channel"
            chmod +x "$extracted/advance" "$extracted/install.sh"
            [[ -f "$extracted/uninstall.sh" ]] && chmod +x "$extracted/uninstall.sh"
            [[ -f "$extracted/bootstrap.sh" ]] && chmod +x "$extracted/bootstrap.sh"

            mv -- "$SOURCE_DIR" "$staging/prev" || exit 1
            if ! mv -T -- "$extracted" "$SOURCE_DIR"; then
                mv -- "$staging/prev" "$SOURCE_DIR" 2>/dev/null || true
                ui_error "$(tf "Failed to replace %s; restored previous installation." "$SOURCE_DIR")"
                exit 1
            fi
        elif [[ -f "$install_pending" ]]; then
            ui_info "$(t "Retrying pending installation...")"
        else
            ui_info "$(t "Repairing Advance installation...")"
        fi

        local cur_ver cur_build
        cur_ver=$(grep '^VERSION=' "$SOURCE_DIR/advance" 2>/dev/null | head -n 1 | cut -d'"' -f2)
        cur_build=$(grep '^BUILD=' "$SOURCE_DIR/advance" 2>/dev/null | head -n 1 | cut -d'"' -f2)
        if ! mkdir -p "$(dirname "$install_pending")" || ! printf '%s+%s\n' "${cur_ver:-$old_ver}" "${cur_build:-$old_build}" > "$install_pending"; then
            ui_error "$(t "Cannot record pending installation. Self-update stopped before running the installer.")"
            exit 1
        fi
        local install_status=0
        (cd "$SOURCE_DIR" && ./install.sh --quiet) || install_status=$?
        if [[ "$install_status" -ne 0 ]]; then
            ui_error "$(t "Update download completed, but installation failed. Retry self-update to finish installation.")"
            exit "$install_status"
        fi
        if ! rm -f "$install_pending"; then
            ui_error "$(t "Installation completed, but pending-install state could not be cleared.")"
            exit 1
        fi
    )
    local sub_code=$?
    if [[ $sub_code -eq 10 ]]; then
        ui_ok "$(tf "Advance is already up to date (v%s)." "$VERSION")"
        rm -f "$cache_dir/self_update.cache"
        _self_update_companion "$force_repair"
        return $?
    elif [[ $sub_code -ne 0 ]]; then
        return "$sub_code"
    fi

    local new_ver new_build
    new_ver=$(grep '^VERSION=' "$SOURCE_DIR/advance" 2>/dev/null | head -n 1 | cut -d'"' -f2)
    new_build=$(grep '^BUILD=' "$SOURCE_DIR/advance" 2>/dev/null | head -n 1 | cut -d'"' -f2)
    new_ver="${new_ver:-$VERSION}"
    new_build="${new_build:-$old_build}"

    if [[ "$old_ver" != "$new_ver" || "$old_build" != "$new_build" ]]; then
        echo ""
        ui_ok "$(tf "Advance updated successfully to v%s!" "$new_ver")"
        echo ""
        ui_info "${C_BOLD}$(tf "What's New in v%s:" "$new_ver")${C_RESET}"
        display_changelog "$new_ver" || display_changelog "latest"
        echo ""
    else
        ui_ok "$(tf "Advance installation repaired (v%s)." "$new_ver")"
    fi
    rm -f "$cache_dir/self_update.cache"

    _self_update_companion "$force_repair"
}

self_update() {
    local force_repair=false
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -r|--repair) force_repair=true; shift ;;
            *) ui_error "$(tf "Unknown self-update option: %s" "$1")"; return 1 ;;
        esac
    done

    detect_source_dir
    if [[ ! -d "$SOURCE_DIR" ]]; then
        ui_error "$(t "Source repo not found.")"
        ui_info "$(tf "Reinstall public Advance with: %s" "curl -fsSL https://raw.githubusercontent.com/Stiggimy/advance/master/bootstrap.sh | bash")"
        return 1
    fi
    if [[ ! -x "$SOURCE_DIR/install.sh" ]]; then
        ui_error "$(tf "No installer found in %s." "$SOURCE_DIR")"
        ui_info "$(t "This copy of Advance was installed by a package manager; update it with your system package manager instead.")"
        return 1
    fi

    if [[ -f "$SOURCE_DIR/.install-channel" && ! -e "$SOURCE_DIR/.git" ]]; then
        _self_update_tarball "$force_repair"
        return $?
    fi

    if ! command -v git >/dev/null 2>&1; then
        ui_error "$(t "Git is required for self-update.")"
        return 1
    fi
    # Let Git test its configured destination and transport directly. General
    # connectivity probes can fail even when the repository is reachable.
    local cache_dir="${ADVANCE_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/advance}"
    local install_pending="$cache_dir/self_update.install-pending"
    local lock_file="$cache_dir/self_update.lock"
    local old_ver="$VERSION"
    local old_commit
    if ! old_commit=$(git -C "$SOURCE_DIR" rev-parse --verify HEAD 2>/dev/null); then
        ui_error "$(t "Self-update requires a Git checkout with a valid commit.")"
        return 1
    fi
    (
        cd "$SOURCE_DIR" || exit 1
        if command -v flock >/dev/null 2>&1; then
            mkdir -p "$cache_dir" || exit 1
            exec 9>"$lock_file"
            flock -n 9 || {
                ui_error "$(t "Another Advance self-update is already in progress.")"
                exit 1
            }
        fi
        local branch
        if ! branch=$(git symbolic-ref --quiet --short HEAD); then
            ui_error "$(t "Self-update cannot update a detached HEAD. Switch to the branch you want to update first.")"
            ui_info "$(tf "Run: git -C \"%s\" checkout master" "$SOURCE_DIR")"
            exit 1
        fi
        if ! git diff --quiet HEAD --; then
            ui_error "$(t "Self-update stopped: uncommitted tracked changes exist. Commit or stash your changes, then retry.")"
            git status --short --untracked-files=no >&2 || true
            if [[ -t 0 && -t 1 ]]; then
                echo -n -e "${C_BOLD}$(t "Stash these local changes automatically and continue updating? [y/N]: ")${C_RESET}"
                local stash_choice=""
                read -r -n 1 stash_choice
                echo ""
                if i18n_is_yes "$stash_choice"; then
                    local stash_label
                    stash_label="advance self-update auto-stash $(date +%Y-%m-%d_%H%M%S)"
                    if git stash push -m "$stash_label"; then
                        ui_ok "$(tf "Stashed local changes as '%s'." "$stash_label")"
                        ui_info "$(tf "Restore them later with: git -C \"%s\" stash pop" "$SOURCE_DIR")"
                    else
                        ui_error "$(t "Could not stash local changes. Self-update stopped.")"
                        exit 1
                    fi
                else
                    ui_info "$(t "Self-update cancelled. Local changes were preserved.")"
                    exit 1
                fi
            else
                ui_info "$(tf "To save them and retry: git -C \"%s\" stash push -m \"before self-update\"" "$SOURCE_DIR")"
                exit 1
            fi
        fi
        if ! git remote get-url origin >/dev/null 2>&1; then
            ui_error "$(t "Self-update requires a configured origin remote. No remote was changed.")"
            ui_info "$(tf "For public installs, run: git -C \"%s\" remote add origin %s" "$SOURCE_DIR" "https://github.com/Stiggimy/advance.git")"
            exit 1
        fi
        ui_info "$(tf "Checking for updates in %s (origin/%s)..." "$SOURCE_DIR" "$branch")"
        local pull_rc=0
        _self_update_git -c advice.diverging=false pull --progress --ff-only origin "$branch" || pull_rc=$?
        if [[ "$pull_rc" -ne 0 ]]; then
            local ahead_cnt=0
            ahead_cnt=$(git rev-list --count "origin/$branch..HEAD" 2>/dev/null || echo 0)
            if [[ "$ahead_cnt" -gt 0 ]]; then
                ui_info "$(tf "Your local branch has %s commit(s) not on origin/%s." "$ahead_cnt" "$branch")"
                ui_info "$(tf "Review with: git -C \"%s\" log --oneline origin/%s..HEAD" "$SOURCE_DIR" "$branch")"
                ui_info "$(tf "To discard local commits and match origin/%s: git -C \"%s\" reset --hard origin/%s" "$branch" "$SOURCE_DIR" "$branch")"
            fi
            exit "$pull_rc"
        fi
        if ! git rev-parse --abbrev-ref --symbolic-full-name "@{u}" >/dev/null 2>&1; then
            git branch --set-upstream-to="origin/$branch" "$branch" >/dev/null 2>&1 || true
        fi
        local cur_commit
        cur_commit=$(git rev-parse HEAD 2>/dev/null || true)

        local needs_repair="$force_repair"
        local launcher="$HOME/.local/bin/advance"
        if [[ "$needs_repair" != true && -L "$launcher" && "$(readlink -f "$launcher" 2>/dev/null || true)" == "$SOURCE_DIR/advance" ]]; then
            local data_dir="${ADVANCE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/advance}"
            local man_file="${XDG_DATA_HOME:-$HOME/.local/share}/man/man1/advance.1"
            if [[ ! -d "$data_dir/catalog" || ! -f "$man_file" || ! -d "$data_dir/lib" ]]; then
                needs_repair=true
            fi
        fi

        if [[ -n "$old_commit" && "$old_commit" == "$cur_commit" && ! -f "$install_pending" && "$needs_repair" != true ]]; then
            exit 10
        fi
        if [[ "$old_commit" == "$cur_commit" ]]; then
            if [[ -f "$install_pending" ]]; then
                ui_info "$(t "Retrying pending installation...")"
            else
                ui_info "$(t "Repairing Advance installation...")"
            fi
        fi
        if ! mkdir -p "$(dirname "$install_pending")" || ! printf '%s\n' "$cur_commit" > "$install_pending"; then
            ui_error "$(t "Cannot record pending installation. Self-update stopped before running the installer.")"
            exit 1
        fi
        local install_status=0
        ./install.sh --quiet || install_status=$?
        if [[ "$install_status" -ne 0 ]]; then
            ui_error "$(t "Git update completed, but installation failed. Retry self-update to finish installation.")"
            exit "$install_status"
        fi
        if ! rm -f "$install_pending"; then
            ui_error "$(t "Installation completed, but pending-install state could not be cleared.")"
            exit 1
        fi
    )
    local sub_code=$?
    if [[ $sub_code -eq 10 ]]; then
        ui_ok "$(tf "Advance is already up to date (v%s)." "$VERSION")"
        rm -f "$cache_dir/self_update.cache"
        _self_update_companion "$force_repair"
        return $?
    elif [[ $sub_code -ne 0 ]]; then
        return "$sub_code"
    fi

    local new_commit
    new_commit=$(git -C "$SOURCE_DIR" rev-parse HEAD 2>/dev/null || true)
    local new_ver
    new_ver=$(grep '^VERSION=' "$SOURCE_DIR/advance" 2>/dev/null | head -n 1 | cut -d'"' -f2)
    new_ver="${new_ver:-$VERSION}"

    if [[ "$old_ver" != "$new_ver" || ("$old_commit" != "$new_commit" && -n "$old_commit") ]]; then
        echo ""
        ui_ok "$(tf "Advance updated successfully to v%s!" "$new_ver")"
        echo ""
        ui_info "${C_BOLD}$(tf "What's New in v%s:" "$new_ver")${C_RESET}"
        display_changelog "$new_ver" || display_changelog "latest"
        echo ""
    else
        ui_ok "$(tf "Advance installation repaired (v%s)." "$new_ver")"
    fi
    rm -f "$cache_dir/self_update.cache"

    _self_update_companion "$force_repair"
}

_self_update_companion() {
    local force_repair="${1:-false}"
    if ! command -v checkpoint >/dev/null 2>&1; then
        return 0
    fi
    echo ""
    ui_info "$(t "Updating companion tool (checkpoint)...")"
    local -a args=(self-update)
    [[ "$force_repair" == true ]] && args+=(--repair)
    if ! checkpoint "${args[@]}"; then
        ui_error "$(t "Advance is up to date, but Checkpoint self-update failed. Retry with: checkpoint self-update")"
        return 1
    fi
    return 0
}

manage_schedule() {
    if ! ensure_fzf; then return 1; fi

    local presets=(
        "morning"$'\t'"$(e 🌅)$(t "Morning: Daily at 09:00")"
        "evening"$'\t'"$(e 🌆)$(t "Evening: Daily at 18:00")"
        "daily"$'\t'"$(e 📅)$(t "Daily: Every night at 00:00")"
        "weekly"$'\t'"$(e 📆)$(t "Weekly: Every Sunday at 00:00")"
        "startup"$'\t'"$(e ⚡)$(t "Startup: 5 minutes after boot")"
        "custom"$'\t'"$(e ⚙️)$(t "Custom Calendar/Interval...")"
        "sep"$'\t'"---"
        "disable"$'\t'"$(e ❌)$(t "Disable/Remove active schedule")"
        "back"$'\t'"$(e 🔙)$(t "Back")"
    )

    local choice
    choice=$(printf "%s\n" "${presets[@]}" | fzf --height 15 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(t "--- Auto-Update Scheduler ---")")
    local c_key="${choice%%$'\t'*}"
    [[ -z "$c_key" || "$c_key" == "back" || "$c_key" == "sep" ]] && return 0

    local timer_setting=""

    if [[ "$c_key" == "disable" ]]; then
        systemctl --user disable --now advance-update.timer >/dev/null 2>&1
        rm -f "$XDG_CONFIG_HOME/systemd/user/advance-update.timer"
        rm -f "$XDG_CONFIG_HOME/systemd/user/advance-update.service"
        systemctl --user daemon-reload >/dev/null 2>&1
        ui_ok "$(t "Auto-update schedule disabled and removed.")"
        return 0
    fi

    if [[ "$c_key" == "morning" ]]; then
        timer_setting="OnCalendar=*-*-* 09:00:00"
    elif [[ "$c_key" == "evening" ]]; then
        timer_setting="OnCalendar=*-*-* 18:00:00"
    elif [[ "$c_key" == "daily" ]]; then
        timer_setting="OnCalendar=daily"
    elif [[ "$c_key" == "weekly" ]]; then
        timer_setting="OnCalendar=weekly"
    elif [[ "$c_key" == "startup" ]]; then
        timer_setting="OnBootSec=5min"
    elif [[ "$c_key" == "custom" ]]; then
        local custom_opts=(
            "dow"$'\t'"$(t "Days of Week")"
            "dom"$'\t'"$(t "Days of Month")"
            "repeat"$'\t'"$(t "Repeating Interval (Hourly, Daily, Monthly, Yearly)")"
            "raw"$'\t'"$(t "Raw Systemd Timer Expression")"
        )
        local custom_choice
        custom_choice=$(printf "%s\n" "${custom_opts[@]}" | fzf --height 12 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(t "--- Custom Schedule Builder ---")")
        local custom_key="${custom_choice%%$'\t'*}"
        [[ -z "$custom_key" ]] && return 0

        if [[ "$custom_key" == "dow" ]]; then
            local days=(
                "Mon"$'\t'"$(t "Monday")"
                "Tue"$'\t'"$(t "Tuesday")"
                "Wed"$'\t'"$(t "Wednesday")"
                "Thu"$'\t'"$(t "Thursday")"
                "Fri"$'\t'"$(t "Friday")"
                "Sat"$'\t'"$(t "Saturday")"
                "Sun"$'\t'"$(t "Sunday")"
            )
            local sel_days
            sel_days=$(printf "%s\n" "${days[@]}" | fzf -m --height 12 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(t "Select days (TAB: toggle, ENTER: confirm)")")
            [[ -z "$sel_days" ]] && return 0
            local day_abbrs=() dline
            while IFS= read -r dline; do
                [[ -n "$dline" ]] && day_abbrs+=("${dline%%$'\t'*}")
            done <<< "$sel_days"
            local days_str
            days_str=$(echo "${day_abbrs[@]}" | tr ' ' ',')

            echo -n "$(t "Enter hour of execution (0-23) [4]: ")"
            read -r hour
            [[ -z "$hour" ]] && hour="4"
            timer_setting="OnCalendar=${days_str} ${hour}:00:00"

        elif [[ "$custom_key" == "dom" ]]; then
            echo -n "$(t "Enter days of month (comma-separated, e.g. 1,15) [1]: ")"
            read -r dom
            [[ -z "$dom" ]] && dom="1"
            echo -n "$(t "Enter hour of execution (0-23) [4]: ")"
            read -r hour
            [[ -z "$hour" ]] && hour="4"
            timer_setting="OnCalendar=*-*-${dom} ${hour}:00:00"

        elif [[ "$custom_key" == "repeat" ]]; then
            local units=(
                "hours"$'\t'"$(t "Hours")"
                "days"$'\t'"$(t "Days")"
                "months"$'\t'"$(t "Months")"
                "years"$'\t'"$(t "Years")"
            )
            local unit
            unit=$(printf "%s\n" "${units[@]}" | fzf --height 8 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(t "Select repeating unit")")
            local unit_key="${unit%%$'\t'*}"
            [[ -z "$unit_key" ]] && return 0

            if [[ "$unit_key" == "hours" ]]; then
                local hrs=(
                    "2"$'\t'"$(t "Every 2 hours")"
                    "4"$'\t'"$(t "Every 4 hours")"
                    "6"$'\t'"$(t "Every 6 hours")"
                    "12"$'\t'"$(t "Every 12 hours")"
                )
                local hr_sel
                hr_sel=$(printf "%s\n" "${hrs[@]}" | fzf --height 8 --reverse --delimiter=$'\t' --with-nth=2.. --header "$(t "Select interval")")
                local num="${hr_sel%%$'\t'*}"
                [[ -z "$num" ]] && return 0
                timer_setting="OnCalendar=*-*-* 00/${num}:00:00"
            elif [[ "$unit_key" == "days" ]]; then
                echo -n "$(t "Enter repeating interval in days (e.g. 3 for every 3 days) [1]: ")"
                read -r num
                [[ -z "$num" ]] && num="1"
                echo -n "$(t "Enter hour of execution (0-23) [4]: ")"
                read -r hour
                [[ -z "$hour" ]] && hour="4"
                timer_setting="OnCalendar=*-*-01/${num} ${hour}:00:00"
            elif [[ "$unit_key" == "months" ]]; then
                echo -n "$(t "Enter repeating interval in months (e.g. 2 for every 2 months) [1]: ")"
                read -r num
                [[ -z "$num" ]] && num="1"
                echo -n "$(t "Enter hour of execution (0-23) [4]: ")"
                read -r hour
                [[ -z "$hour" ]] && hour="4"
                timer_setting="OnCalendar=*-01/${num}-* ${hour}:00:00"
            elif [[ "$unit_key" == "years" ]]; then
                echo -n "$(t "Enter repeating interval in years (e.g. 1 for every year) [1]: ")"
                read -r num
                [[ -z "$num" ]] && num="1"
                echo -n "$(t "Enter hour of execution (0-23) [4]: ")"
                read -r hour
                [[ -z "$hour" ]] && hour="4"
                timer_setting="OnCalendar=*-01-01 ${hour}:00:00"
            fi

        elif [[ "$custom_key" == "raw" ]]; then
            printf '%s\n' "$(t "Enter a systemd timer trigger expression.")"
            printf '%s\n' "$(t "Examples: OnCalendar=*-*-* 04:00:00, OnBootSec=15min")"
            echo -n "$(t "Expression: ")"
            read -r raw_exp
            raw_exp=$(echo "$raw_exp" | xargs)
            [[ -z "$raw_exp" ]] && return 0
            if [[ "$raw_exp" != OnCalendar=* && "$raw_exp" != OnBootSec=* && "$raw_exp" != OnActiveSec=* ]]; then
                ui_error "$(t "Expression must start with OnCalendar=, OnBootSec=, or OnActiveSec=")"
                return 1
            fi
            timer_setting="$raw_exp"
        fi
    fi

    [[ -z "$timer_setting" ]] && { ui_error "$(t "Invalid schedule settings.")"; return 1; }

    local service_file="$XDG_CONFIG_HOME/systemd/user/advance-update.service"
    local timer_file="$XDG_CONFIG_HOME/systemd/user/advance-update.timer"
    local advance_bin
    advance_bin=$(command -v advance 2>/dev/null || readlink -f "$0" 2>/dev/null || echo "$0")

    mkdir -p "$XDG_CONFIG_HOME/systemd/user"

    cat <<EOF > "$service_file"
[Unit]
Description=Universal System Update Manager (Advance)
Documentation=man:advance(1)

[Service]
Type=oneshot
ExecStart=$advance_bin
EOF

    cat <<EOF > "$timer_file"
[Unit]
Description=Universal System Update Manager Timer (Advance)

[Timer]
$timer_setting
Persistent=true

[Install]
WantedBy=timers.target
EOF

    systemctl --user daemon-reload
    if systemctl --user enable --now advance-update.timer >/dev/null 2>&1; then
        ui_ok "$(t "Auto-update schedule configured successfully!")"
        ui_info "$(t "Timer Details:")"
        systemctl --user status advance-update.timer | grep -E "Trigger:|Active:" || true
    else
        ui_error "$(t "Failed to enable systemd timer. Check systemd logs.")"
    fi
}

