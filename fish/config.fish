if status is-interactive
    if test "$TERM" != "screen" -a -z "$TMUX"
        if tmux list-sessions >/dev/null 2>&1
            exec tmux attach
        else
            exec tmux
        end
    end
end

starship init fish | source
set -U fish_greeting

