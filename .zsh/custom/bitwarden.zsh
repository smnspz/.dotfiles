# Bitwarden CLI session cached in the macOS Keychain.
#
# `bw unlock` and `bw login` store the session key in the Keychain; `bw lock` and
# `bw logout` remove it. Any other `bw` call reads the key back automatically, so
# BW_SESSION never has to live in a dotfile. A cached key that no longer opens the
# vault (timeout, lock from another shell) is dropped on first use.

if (( ! $+commands[security] )) || [[ ! -x ${commands[bw]:-} ]]; then
  return 0
fi

typeset -g _bw_bin=${commands[bw]}
typeset -g _bw_keychain_service=bitwarden-cli-session
typeset -g _bw_keychain_account=${USER}

_bw_keychain_get() {
  security find-generic-password \
    -s "$_bw_keychain_service" -a "$_bw_keychain_account" -w 2>/dev/null
}

_bw_keychain_put() {
  security add-generic-password -U -T /usr/bin/security \
    -s "$_bw_keychain_service" -a "$_bw_keychain_account" -w "$1" >/dev/null 2>&1
}

_bw_keychain_drop() {
  security delete-generic-password \
    -s "$_bw_keychain_service" -a "$_bw_keychain_account" >/dev/null 2>&1
}

# Restore BW_SESSION from the Keychain, verifying the key still unlocks the vault.
_bw_session_restore() {
  [[ -n ${BW_SESSION:-} ]] && return 0

  local cached
  cached=$(_bw_keychain_get) || return 0
  [[ -n $cached ]] || return 0

  if [[ $(BW_SESSION=$cached "$_bw_bin" status 2>/dev/null) == *'"status":"unlocked"'* ]]; then
    export BW_SESSION=$cached
  else
    _bw_keychain_drop
    print -u2 'bw: stored session is no longer valid, run `bw unlock`'
  fi
}

bw() {
  case ${1-} in
    unlock|login)
      local session
      local -a args=("$@")
      [[ " ${args[*]} " == *' --raw '* ]] || args+=(--raw)
      session=$("$_bw_bin" "${args[@]}") || return
      session=${session//[$'\r\n']/}
      if [[ -z $session ]]; then
        print -u2 'bw: no session key returned'
        return 1
      fi
      export BW_SESSION=$session
      if _bw_keychain_put "$session"; then
        print -u2 'bw: session stored in Keychain'
      else
        print -u2 'bw: could not store session in Keychain'
      fi
      ;;
    lock|logout)
      local rc
      "$_bw_bin" "$@"
      rc=$?
      if (( rc == 0 )); then
        unset BW_SESSION
        _bw_keychain_drop
      fi
      return $rc
      ;;
    *)
      _bw_session_restore
      "$_bw_bin" "$@"
      ;;
  esac
}
