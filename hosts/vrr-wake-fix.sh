# After the machine wakes from sleep, switch one monitor to another refresh rate
# and straight back, with adaptive sync turned off while that happens. NVIDIA's
# driver (internal bug 6112860, seen on 620.73.04) leaves adaptive sync
# half-armed after a wake, so the monitor goes black as soon as variable refresh
# engages; a mode change resets it until the next sleep.
#
#   vrr-wake-fix          wait for wakes and fix after each one (the service)
#   vrr-wake-fix --now    run the toggle once, right now
#
# Remove this (and its service) once a fixed driver ships.

output=${VRR_WAKE_FIX_OUTPUT:-DP-2}
pending=${XDG_STATE_HOME:-$HOME/.local/state}/vrr-wake-fix/pending

# kscreen-doctor's names for KWin's vrrPolicy values 0, 1 and 2.
policy_names=(never always automatic)

log() { printf '%s\n' "$*"; }

# Prints "current-mode<TAB>alternate-mode<TAB>vrr-policy" for the monitor, or
# nothing while it is not connected and enabled. The alternate is the next
# refresh rate down at the same resolution ("-" if there is none).
probe() {
  timeout 20 kscreen-doctor -j 2>/dev/null | jq -r --arg o "$output" '
    .outputs[] | select(.name == $o and .connected and .enabled) | . as $out
    | ($out.modes[] | select(.id == $out.currentModeId)) as $cur
    | ([$out.modes[]
        | select(.size == $cur.size and .refreshRate < ($cur.refreshRate - 1))]
       | max_by(.refreshRate)) as $alt
    | [$cur.name, ($alt.name // "-"), ($out.vrrPolicy | tostring)] | @tsv' \
    2>/dev/null || true
}

# Switch the monitor to mode $1 and confirm KWin reports it as current.
set_mode() {
  local want=$1 cur _rest _try
  for _try in 1 2 3 4 5; do
    timeout 20 kscreen-doctor "output.$output.mode.$want" >/dev/null 2>&1 || true
    sleep 1
    cur=""
    IFS=$'\t' read -r cur _rest < <(probe) || true
    if [[ $cur == "$want" ]]; then
      return 0
    fi
    sleep 2
  done
  return 1
}

# Set the monitor's adaptive sync policy to $1 (0, 1 or 2) and confirm it.
set_policy() {
  local want=$1 vrr _cur _alt _try
  for _try in 1 2 3 4 5; do
    timeout 20 kscreen-doctor "output.$output.vrrpolicy.${policy_names[$want]}" \
      >/dev/null 2>&1 || true
    sleep 1
    vrr=""
    IFS=$'\t' read -r _cur _alt vrr < <(probe) || true
    if [[ $vrr == "$want" ]]; then
      return 0
    fi
    sleep 2
  done
  return 1
}

# Put back the mode and adaptive sync policy recorded in the pending file: the
# mode first, so that change also happens with adaptive sync still off.
restore() {
  local mode="" policy=""
  IFS=$'\t' read -r mode policy < "$pending" || true
  if [[ -z $mode ]]; then
    rm -f "$pending"
    return 0
  fi
  set_mode "$mode" || return 1
  case $policy in
    0 | 1 | 2) set_policy "$policy" || return 1 ;;
  esac
  rm -f "$pending"
}

fix() {
  local cur="" alt="" vrr="" _i
  # KWin only gets the GPU back a moment after logind announces the wake.
  for _i in $(seq 30); do
    IFS=$'\t' read -r cur alt vrr < <(probe) || true
    if [[ -n $cur ]]; then
      break
    fi
    sleep 2
  done
  if [[ -z $cur ]]; then
    log "$output is not connected and enabled; nothing done"
    return 0
  fi
  case $vrr in
    1 | 2) ;;
    *)
      log "adaptive sync is not enabled on $output; nothing to do"
      return 0
      ;;
  esac
  if [[ $alt == - ]]; then
    log "$output has no second refresh rate at this resolution; nothing done"
    return 0
  fi

  # Remember the real mode and policy on disk, so an interrupted toggle is put
  # right on the next start instead of leaving the monitor on the wrong ones.
  mkdir -p "$(dirname "$pending")"
  printf '%s\t%s\n' "$cur" "$vrr" > "$pending"

  # On 2026-12-01 the toggle ran with adaptive sync on "Always", which keeps
  # variable refresh on through the mode changes, and the monitor stayed black.
  # Every report of the toggle working had it off at that moment, so make sure
  # it is off here whatever the policy.
  set_policy 0 || log "could not turn adaptive sync off on $output for the toggle"
  if set_mode "$alt"; then
    sleep 3
  else
    log "could not switch $output to $alt"
  fi
  if restore; then
    log "re-modeset $output: $cur -> $alt -> $cur, adaptive sync back to ${policy_names[$vrr]}"
  else
    log "could not put $output back to $cur / ${policy_names[$vrr]}; will retry at next start"
    return 1
  fi
}

if [[ ${1:-} == --now ]]; then
  fix
  exit
fi

if [[ -s $pending ]]; then
  if restore; then
    log "restored $output after an interrupted toggle"
  fi
fi

log "watching for wake; will re-modeset $output"
gdbus monitor --system --dest org.freedesktop.login1 --object-path /org/freedesktop/login1 |
  while IFS= read -r line; do
    if [[ $line == *"login1.Manager.PrepareForSleep (false"* ]]; then
      log "woke from sleep"
      sleep 3
      fix || true
    fi
  done
