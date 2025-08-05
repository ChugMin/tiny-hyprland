#!/usr/bin/env bash
#  ┓ ┏┳┓┳┓┳┓┓ ┏┓┳┓┳┓  ┏┓┏┓┏┓┏┳┓┏┓┳┓┏┓
#  ┣┫┗┫┃┃┃┣┫┃ ┣┫┃┃┃┃━━┣┫┣ ┗┓ ┃ ┃┃┣┫┣ 
#  ┛┗┗┻┣┛┛┗┛┗┛┛┗┛┗┗┛  ┛┗┗┛┗┛ ┻ ┗┛┛┗┗┛
#                                      

# Hyprland Wallpaper Restore with Fuzzel - Auto-restore last wallpaper + Fuzzel selection
# Features:
#   ✔ Auto-restore last wallpaper on Hyprland startup (overrides default)
#   ✔ Fuzzel wallpaper selection interface
#   ✔ Multi-monitor support with per-monitor wallpaper memory
#   ✔ Matugen color scheme generation
#   ✔ ImageMagick processing for Rofi themes
#   ✔ Persistent wallpaper state across reboots
#   ✔ Thumbnail cache for Fuzzel with icons
#
# Dependencies:
#   → Core: hyprland, fuzzel, jq, xxhsum
#   → Media: swww, imagemagick, matugen

# Configuration
wall_dir="$HOME/walls"
cache_dir="$HOME/.cache/wallcache"
state_dir="$HOME/.cache/hypr-wallpaper"
scripts_dir="$HOME/.config/hypr/scripts"
rofi_images_dir="$HOME/.config/rofi/images"

# Create directories
mkdir -p "$cache_dir" "$state_dir" "$rofi_images_dir" "$wall_dir"

# State files
current_wallpaper_file="$state_dir/current_wallpaper"
monitor_state_file="$state_dir/monitor_wallpapers"

# SWWW Configuration
FPS=60
TYPE="any"
DURATION=2
SWWW_PARAMS="--transition-fps $FPS --transition-type $TYPE --transition-duration $DURATION"

# Default theme mode
MATUGEN_MODE="dark"

# Function to log messages
log_message() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$state_dir/wallpaper.log"
}

# Function to save wallpaper state
save_wallpaper_state() {
    local wallpaper_path="$1"
    local monitor="$2"
    
    # Save current wallpaper globally
    echo "$wallpaper_path" > "$current_wallpaper_file"
    
    # Save per-monitor wallpaper
    if [ -n "$monitor" ]; then
        # Remove existing entry for this monitor and add new one
        if [ -f "$monitor_state_file" ]; then
            grep -v "^$monitor:" "$monitor_state_file" > "$monitor_state_file.tmp" 2>/dev/null || true
            mv "$monitor_state_file.tmp" "$monitor_state_file"
        fi
        echo "$monitor:$wallpaper_path" >> "$monitor_state_file"
    fi
    
    log_message "Saved wallpaper state: $wallpaper_path for monitor: ${monitor:-all}"
}

# Function to get last wallpaper for monitor
get_last_wallpaper() {
    local monitor="$1"
    
    if [ -n "$monitor" ] && [ -f "$monitor_state_file" ]; then
        # Try to get monitor-specific wallpaper
        local monitor_wallpaper=$(grep "^$monitor:" "$monitor_state_file" | cut -d':' -f2- | tail -n1)
        if [ -n "$monitor_wallpaper" ] && [ -f "$monitor_wallpaper" ]; then
            echo "$monitor_wallpaper"
            return
        fi
    fi
    
    # Fallback to global last wallpaper
    if [ -f "$current_wallpaper_file" ]; then
        local last_wallpaper=$(cat "$current_wallpaper_file")
        if [ -f "$last_wallpaper" ]; then
            echo "$last_wallpaper"
            return
        fi
    fi
    
    # Final fallback: find any wallpaper in the directory
    find "$wall_dir" -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.gif" -o -iname "*.webp" \) | head -n1
}

# Function to initialize swww daemon
init_swww() {
    local max_attempts=15
    local attempt=1
    
    # Kill any existing swww processes first
    pkill -f swww-daemon 2>/dev/null || true
    sleep 1
    
    while [ $attempt -le $max_attempts ]; do
        if swww query >/dev/null 2>&1; then
            log_message "SWWW daemon is running"
            return 0
        fi
        
        log_message "Starting SWWW daemon (attempt $attempt/$max_attempts)"
        swww-daemon --format xrgb >/dev/null 2>&1 &
        sleep 3
        
        ((attempt++))
    done
    
    log_message "Failed to start SWWW daemon after $max_attempts attempts"
    return 1
}

# Function to wait for Hyprland to be ready
wait_for_hyprland() {
    local max_attempts=30
    local attempt=1
    
    log_message "Waiting for Hyprland to be ready..."
    
    while [ $attempt -le $max_attempts ]; do
        if hyprctl monitors -j >/dev/null 2>&1; then
            local monitor_count=$(hyprctl monitors -j | jq length 2>/dev/null)
            if [ "$monitor_count" -gt 0 ] 2>/dev/null; then
                log_message "Hyprland is ready with $monitor_count monitor(s)"
                return 0
            fi
        fi
        
        sleep 2
        ((attempt++))
    done
    
    log_message "Hyprland did not become ready after $max_attempts attempts"
    return 1
}

# Function to restore wallpapers on startup
restore_wallpapers() {
    log_message "Starting wallpaper restoration process"
    
    # Wait for Hyprland to be fully ready
    if ! wait_for_hyprland; then
        log_message "Cannot restore wallpapers: Hyprland not ready"
        return 1
    fi
    
    # Additional wait to ensure stability
    sleep 5
    
    # Initialize swww daemon
    if ! init_swww; then
        log_message "Cannot restore wallpapers: SWWW daemon failed to start"
        return 1
    fi
    
    # Get all monitors
    local monitors=$(hyprctl monitors -j | jq -r '.[].name' 2>/dev/null)
    
    if [ -z "$monitors" ]; then
        log_message "No monitors found"
        return 1
    fi
    
    log_message "Found monitors: $(echo $monitors | tr '\n' ' ')"
    
    # Restore wallpaper for each monitor
    local wallpaper_set=false
    while IFS= read -r monitor; do
        local wallpaper=$(get_last_wallpaper "$monitor")
        
        if [ -n "$wallpaper" ] && [ -f "$wallpaper" ]; then
            log_message "Restoring wallpaper for monitor $monitor: $wallpaper"
            if swww img -o "$monitor" "$wallpaper" $SWWW_PARAMS 2>/dev/null; then
                wallpaper_set=true
                log_message "Successfully set wallpaper for monitor $monitor"
            else
                log_message "Failed to set wallpaper for monitor $monitor"
            fi
        else
            log_message "No valid wallpaper found for monitor $monitor"
        fi
    done <<< "$monitors"
    
    # Generate theme for the primary wallpaper
    if [ "$wallpaper_set" = true ]; then
        local primary_wallpaper=$(get_last_wallpaper)
        if [ -n "$primary_wallpaper" ] && [ -f "$primary_wallpaper" ]; then
            sleep 2
            generate_matugen_theme "$primary_wallpaper"
            ln -sf "$primary_wallpaper" "$HOME/.local/share/bg"
            log_message "Generated themes for: $primary_wallpaper"
        fi
    fi
    
    log_message "Wallpaper restoration completed"
}

# Function to get optimal parallel jobs
get_optimal_jobs() {
    local cores=$(nproc)
    (( cores <= 2 )) && echo 2 || echo $(( (cores > 4) ? 4 : cores-1 ))
}

# Function to process image thumbnails
process_image() {
    local imagen="$1"
    local nombre_archivo=$(basename "$imagen")
    local cache_file="${cache_dir}/${nombre_archivo}"
    local checksum_file="${cache_dir}/.${nombre_archivo}.xxh64"
    local lock_file="${cache_dir}/.lock_${nombre_archivo}"

    local current_checksum=$(xxh64sum "$imagen" | cut -d' ' -f1)

    (
        flock -x 200
        if [ ! -f "$cache_file" ] || [ ! -f "$checksum_file" ] || [ "$current_checksum" != "$(cat "$checksum_file" 2>/dev/null)" ]; then
            magick "$imagen" -resize 500x500^ -gravity center -extent 500x500 "$cache_file" 2>/dev/null
            echo "$current_checksum" > "$checksum_file"
        fi
        rm -f "$lock_file"
    ) 200>"$lock_file"
}

# Function to generate cache for all wallpapers
generate_cache() {
    echo "Generating wallpaper cache..."
    
    # Clean old locks
    rm -f "${cache_dir}"/.lock_* 2>/dev/null || true
    
    # Export functions and variables for parallel processing
    export -f process_image
    export cache_dir
    
    local PARALLEL_JOBS=$(get_optimal_jobs)
    
    # Process files in parallel
    find "$wall_dir" -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.gif" -o -iname "*.webp" -o -iname "*.bmp" -o -iname "*.tiff" \) -print0 | \
        xargs -0 -P "$PARALLEL_JOBS" -I {} bash -c 'process_image "{}"'
    
    # Clean orphaned cache files
    for cached in "$cache_dir"/*; do
        [ -f "$cached" ] || continue
        [[ "$(basename "$cached")" =~ ^\. ]] && continue
        
        original="${wall_dir}/$(basename "$cached")"
        if [ ! -f "$original" ]; then
            nombre_archivo=$(basename "$cached")
            rm -f "$cached" \
                "${cache_dir}/.${nombre_archivo}.xxh64" \
                "${cache_dir}/.lock_${nombre_archivo}"
        fi
    done
    
    # Clean remaining locks
    rm -f "${cache_dir}"/.lock_* 2>/dev/null || true
}

# Function to show wallpaper selection via Fuzzel
show_fuzzel_selector() {
    # Generate cache first
    generate_cache
    
    # Get all wallpaper files
    local wallpapers=$(find "$wall_dir" -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.gif" -o -iname "*.webp" -o -iname "*.bmp" -o -iname "*.tiff" \) -printf "%f\n" | sort -V)
    
    if [ -z "$wallpapers" ]; then
        notify-send -e "WallSelect" "No wallpapers found in $wall_dir" -i dialog-warning
        return 1
    fi
    
    # Kill existing fuzzel instance
    pkill fuzzel 2>/dev/null || true
    sleep 0.1
    
    # Show fuzzel selector
    local selection=$(echo "$wallpapers" | fuzzel --dmenu --prompt="Select Wallpaper: " --width=60 --lines=15 --icon-theme=Papirus )
    
    if [ -n "$selection" ]; then
        set_wallpaper "${wall_dir}/${selection}"
    fi
}

# Function to set wallpaper
set_wallpaper() {
    local wallpaper_path="$1"
    
    # Handle relative path
    if [[ "$wallpaper_path" != /* ]]; then
        wallpaper_path="${wall_dir}/${wallpaper_path}"
    fi
    
    # Verify file exists and is an image
    if [ ! -f "$wallpaper_path" ]; then
        notify-send -e "WallSelect Error" "File not found: $wallpaper_path" -i dialog-error
        return 1
    fi
    
    if ! file "$wallpaper_path" | grep -qi "image"; then
        notify-send -e "WallSelect Error" "Selected file is not a valid image" -i dialog-error
        return 1
    fi
    
    # Get focused monitor
    local focused_monitor=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')
    
    # Initialize swww if not running
    if ! swww query >/dev/null 2>&1; then
        if ! init_swww; then
            notify-send -e "WallSelect Error" "Failed to initialize SWWW daemon" -i dialog-error
            return 1
        fi
    fi
    
    # Set wallpaper
    swww img -o "$focused_monitor" "$wallpaper_path" $SWWW_PARAMS
    
    # Save state
    save_wallpaper_state "$wallpaper_path" "$focused_monitor"
    
    # Generate theme
    sleep 0.5
    generate_matugen_theme "$wallpaper_path"
    
    # Create symlink for current wallpaper
    ln -sf "$wallpaper_path" "$HOME/.local/share/bg"
    
    notify-send -e "WallSelect" "Wallpaper changed successfully" -i "$HOME/.local/share/bg"
    log_message "Wallpaper set: $wallpaper_path on monitor: $focused_monitor"
}

# Function to generate Matugen theme and ImageMagick processing
generate_matugen_theme() {
    local wallpaper_path="$1"
    
    # Generate matugen colors
    if [ "$MATUGEN_MODE" = "light" ]; then
        matugen image "$wallpaper_path" -m "light" >/dev/null 2>&1
    else
        matugen image "$wallpaper_path" -m "dark" >/dev/null 2>&1
    fi
    
    # Set GTK theme
    gsettings set org.gnome.desktop.interface gtk-theme ""
    gsettings set org.gnome.desktop.interface gtk-theme adw-gtk3
    
    # ImageMagick processing for Rofi themes (background processes)
    magick "$wallpaper_path" -strip -resize 1000 -gravity center -extent 1000 -blur "30x30" -quality 90 "$rofi_images_dir/currentWalBlur.thumb" 2>/dev/null &
    magick "$wallpaper_path" -strip -resize 1000 -gravity center -extent 1000 -quality 90 "$rofi_images_dir/currentWal.thumb" 2>/dev/null &
    magick "$wallpaper_path" -strip -thumbnail 500x500^ -gravity center -extent 500x500 "$rofi_images_dir/currentWal.sqre" 2>/dev/null &
    
    wait
    
    # Create quad image with polygon overlay
    magick "$rofi_images_dir/currentWal.sqre" \
        \( -size 500x500 xc:white -fill "rgba(0,0,0,0.7)" -draw "polygon 400,500 500,500 500,0 450,0" -fill black -draw "polygon 500,500 500,0 450,500" \) \
        -alpha Off -compose CopyOpacity -composite "$rofi_images_dir/currentWalQuad.quad" 2>/dev/null
}

# Function to install autostart
install_autostart() {
    local autostart_dir="$HOME/.config/autostart"
    local autostart_file="$autostart_dir/wallpaper-restore.desktop"
    local script_path=$(realpath "$0")
    
    mkdir -p "$autostart_dir"
    
    cat > "$autostart_file" << EOF
[Desktop Entry]
Type=Application
Name=Wallpaper Restore
Comment=Restore last wallpaper on Hyprland startup
Exec=$script_path --restore
Icon=preferences-desktop-wallpaper
Hidden=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
StartupNotify=false
EOF
    
    echo "Autostart entry created at $autostart_file"
    echo "Wallpapers will be restored automatically on next login."
}

# Function to uninstall Thunar action (cleanup)
uninstall_thunar_action() {
    local action_file="$HOME/.local/share/file-manager/actions/wallpaper.desktop"
    
    if [ -f "$action_file" ]; then
        rm "$action_file"
        echo "Thunar action removed from $action_file"
        echo "Restart Thunar to complete removal."
    else
        echo "No Thunar action found to remove."
    fi
}

# Function to show usage
show_usage() {
    cat << EOF
Usage: $0 [OPTIONS] [WALLPAPER_PATH]

MODES:
    --restore               Restore last wallpapers (for startup)
    --list                  Show Fuzzel wallpaper selector
    --set FILE              Set specific wallpaper file
    --install-autostart     Install autostart entry for wallpaper restoration
    --uninstall-thunar      Remove any existing Thunar action (cleanup)
    
OPTIONS:
    -h, --help              Show this help message
    --light                 Use light theme for Matugen
    --dark                  Use dark theme for Matugen (default)
    -d, --dir DIR           Set wallpaper directory (default: $wall_dir)
    
SETUP:
    1. Run: $0 --install-autostart
    2. Add keybind in Hyprland: bind = \$mainMod, W, exec, $0 --list
    3. Reboot or run: $0 --restore
    
USAGE:
    - Press Super+W (or your keybind) to open Fuzzel wallpaper selector
    - Wallpapers will be restored automatically on system startup
    - No default Hyprland wallpaper will show - always restores your last choice
    
FILES:
    Current wallpaper: $current_wallpaper_file
    Monitor states: $monitor_state_file
    Logs: $state_dir/wallpaper.log
EOF
}

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_usage
            exit 0
            ;;
        --restore)
            restore_wallpapers
            exit 0
            ;;
        -l|--list)
            show_fuzzel_selector
            exit 0
            ;;
        -s|--set)
            if [ -z "$2" ]; then
                echo "Error: --set requires a file path"
                exit 1
            fi
            set_wallpaper "$2"
            exit 0
            ;;
        -d|--dir)
            if [ -z "$2" ]; then
                echo "Error: --dir requires a directory path"
                exit 1
            fi
            wall_dir="$2"
            shift
            ;;
        --install-autostart)
            install_autostart
            exit 0
            ;;
        --uninstall-thunar)
            uninstall_thunar_action
            exit 0
            ;;
        --light)
            MATUGEN_MODE="light"
            ;;
        --dark)
            MATUGEN_MODE="dark"
            ;;
        *)
            # If argument doesn't start with -, treat as wallpaper file
            if [[ "$1" != -* ]]; then
                set_wallpaper "$1"
                exit 0
            else
                echo "Unknown option: $1"
                show_usage
                exit 1
            fi
            ;;
    esac
    shift
done

# Default action if no arguments provided
show_usage
