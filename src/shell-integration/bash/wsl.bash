# Najm: start the bash integration in a WSL shell, from its first prompt.
#
# Najm cannot add arguments to the bash that wsl.exe starts, so it hands WSL
# a PROMPT_COMMAND that sources this file (src/termio/wsl_env.zig,
# `forwardIntegration`). A ~/.bashrc that sets PROMPT_COMMAND outright wins,
# and the shell then runs without the integration, as it did before.

# Take the call to this file back out, and keep what ~/.bashrc put around it.
# Programs started from here must not inherit it.
__najm_call='[ ! -r "$NAJM_WSL_BASH" ]||. "$NAJM_WSL_BASH"'
if [[ $(builtin declare -p PROMPT_COMMAND 2>/dev/null) == "declare -a"* ]]; then
  for __najm_i in "${!PROMPT_COMMAND[@]}"; do
    PROMPT_COMMAND[__najm_i]="${PROMPT_COMMAND[__najm_i]//"$__najm_call"/:}"
  done
  builtin unset __najm_i
else
  PROMPT_COMMAND="${PROMPT_COMMAND//"$__najm_call"/:}"
  [[ "$PROMPT_COMMAND" == ":" ]] && PROMPT_COMMAND=""
fi
builtin export -n PROMPT_COMMAND
builtin unset NAJM_WSL_BASH __najm_call

builtin source "${BASH_SOURCE[0]%/*}/ghostty.bash"
# This runs as the first prompt is made, which the integration marks from the
# next one on.
builtin declare -F __ghostty_hook >/dev/null && __ghostty_hook 2>/dev/null
