#!/usr/bin/env fish

if not contains -- "$HOME/.local/bin" $PATH
    set -gx PATH "$HOME/.local/bin" $PATH
end

source ~/.local/share/dotrun/shell/fish/configs.sh 2>/dev/null

if status is-interactive
    source ~/.local/share/dotrun/shell/fish/aliases.sh 2>/dev/null
    if not set -q _DR_FISH_COMPLETION_LOADED
        source ~/.local/share/dotrun/shell/fish/dr_completion.fish
        and set -g _DR_FISH_COMPLETION_LOADED 1
    end

    if not functions -q dr
        function dr
            switch "$argv[1]"
                case -r reload
                    if source ~/.local/share/dotrun/shell/fish/init.fish
                        echo "Reloaded DotRun."
                    else
                        echo "Error: Could not reload DotRun's Fish init.fish" >&2
                        return 1
                    end
                case '*'
                    command dr $argv
            end
        end
    end
end
