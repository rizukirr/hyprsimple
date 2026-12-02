echo "Rename scripts to match the naming rule, and update ~/.config/hypr to the new names"

# old:new, without the .sh. An old name only counts where the character before
# it is not part of a name, because toggle-wifi-powersave.sh contains
# wifi-powersave.sh and a plain match would rename it a second time.
renames=(
  toggle_cpu_mode:toggle-cpu-mode
  bluetooth-toggle:toggle-bluetooth
  live-wallpaper-toggle:toggle-live-wallpaper
  monitor-mirror-toggle:toggle-monitor-mirror
  virtual-mirror-toggle:toggle-virtual-mirror
  wifi-powersave:toggle-wifi-powersave
  hyprsimple-hw-battery:hw-battery
  hyprsimple-hw-intel-laptop:hw-intel-laptop
  hyprsimple-hw-nvidia:hw-nvidia
  search_by_keyword:search-by-keyword
)

BIN="$HOME/.local/bin"
CONF="$HOME/.config/hypr"

pattern="(^|[^A-Za-z0-9_.-])($(printf '%s\\.sh|' "${renames[@]%%:*}" | sed 's/|$//'))"

# Regular files only. grep -r does not follow a symlink it meets while
# recursing, so the hyprsimple link into default/hypr is never read, and
# backups this migration left on an earlier run are not rewritten.
files_with_old_names() {
  [[ -d $CONF ]] || return 0
  grep -rlE --exclude='*.bak.*' -- "$pattern" "$CONF" 2>/dev/null || true
}

old_copies() {
  local pair
  for pair in "${renames[@]}"; do
    [[ -e $BIN/${pair%%:*}.sh ]] && printf '%s\n' "$BIN/${pair%%:*}.sh"
  done
  return 0
}

mapfile -t files < <(files_with_old_names)
mapfile -t copies < <(old_copies)
(( ${#files[@]} == 0 && ${#copies[@]} == 0 )) && exit 0

expr=""
for pair in "${renames[@]}"; do
  expr+="s/(^|[^A-Za-z0-9_.-])${pair%%:*}\\.sh/\\1${pair##*:}.sh/g;"
done

for file in "${files[@]}"; do
  backup="$file.bak.$(date +%s)"
  cp -p "$file" "$backup" || exit 1
  sed -i -E "$expr" "$file" || exit 1
  echo "Updated $file to the new script names. Your version is saved as $backup."
  diff "$backup" "$file" || true
done

for copy in "${copies[@]}"; do
  rm -f "$copy"
done

mapfile -t left_files < <(files_with_old_names)
mapfile -t left_copies < <(old_copies)
if (( ${#left_files[@]} > 0 || ${#left_copies[@]} > 0 )); then
  echo "Still naming old scripts: ${left_files[*]} ${left_copies[*]}" >&2
  exit 1
fi
exit 0
