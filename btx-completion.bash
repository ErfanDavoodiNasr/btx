_btx_completion() {
  local cur prev cmd opts cmds top_opts
  COMPREPLY=()
  cur=${COMP_WORDS[COMP_CWORD]}
  prev=${COMP_WORDS[COMP_CWORD-1]}
  cmd=${COMP_WORDS[1]}
  cmds="build run test install clean"
  top_opts="-h --help"

  if [ $COMP_CWORD -eq 1 ]; then
    COMPREPLY=( $(compgen -W "$cmds $top_opts" -- "$cur") )
    return 0
  fi

  if [ "$prev" = "-o" ] || [ "$prev" = "--out" ] || [ "$prev" = "-t" ] || [ "$prev" = "--target-dir" ]; then
    COMPREPLY=( $(compgen -d -- "$cur") )
    return 0
  fi

  case "$cmd" in
    build|install)
      opts="-st --skip-tests -g --group -j --jobs -t --target-dir -o --out --tar --tar-gz --zip --rar -h --help"
      if [ "${cur#-}" = "$cur" ]; then
        COMPREPLY=( $(compgen -d -- "$cur") $(compgen -W "$opts" -- "$cur") )
        return 0
      fi
      COMPREPLY=( $(compgen -W "$opts" -- "$cur") )
      return 0
      ;;
    run)
      opts="-st --skip-tests -g --group -j --jobs -t --target-dir -h --help"
      if [ "${cur#-}" = "$cur" ]; then
        COMPREPLY=( $(compgen -d -- "$cur") $(compgen -W "$opts" -- "$cur") )
        return 0
      fi
      COMPREPLY=( $(compgen -W "$opts" -- "$cur") )
      return 0
      ;;
    test|clean)
      opts="-g --group -j --jobs -h --help"
      if [ "${cur#-}" = "$cur" ]; then
        COMPREPLY=( $(compgen -d -- "$cur") $(compgen -W "$opts" -- "$cur") )
        return 0
      fi
      COMPREPLY=( $(compgen -W "$opts" -- "$cur") )
      return 0
      ;;
  esac
}

complete -F _btx_completion btx
