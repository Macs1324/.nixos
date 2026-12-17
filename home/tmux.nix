{
  config,
  lib,
  ...
}: let
  colors = config.lib.stylix.colors.withHashtag;
  # Programs that already use Ctrl-h/j/k/l themselves. The names are what
  # tmux reports; Nix-wrapped ones run as .<name>-wrapped. Claude is not one:
  # its pane is left with Ctrl-h/j/k/l like a shell (Shift-Enter is its
  # newline; prefix Ctrl-<key> still sends the key).
  keepsKeys = "^[.]?(n?vim?(diff)?|view|fzf|lazygit|atuin)(-wrapped)?$";
  # Ctrl-<key> goes to the program when it uses the key or when no pane lies in
  # that direction; otherwise tmux moves. prefix Ctrl-<key> always sends it.
  directions = {
    h = {
      select = "L";
      edge = "left";
    };
    j = {
      select = "D";
      edge = "bottom";
    };
    k = {
      select = "U";
      edge = "top";
    };
    l = {
      select = "R";
      edge = "right";
    };
  };
  binds = lib.concatStringsSep "\n" (lib.mapAttrsToList (key: d: ''
      bind -n C-${key} if -F '#{||:#{m/r:${keepsKeys},#{pane_current_command}},#{pane_at_${d.edge}}}' 'send-keys C-${key}' 'select-pane -${d.select}'
      bind C-${key} send-keys C-${key}
    '')
    directions);
in {
  programs.tmux = {
    enable = true;
    terminal = "tmux-256color";
    mouse = true;
    # The login shell is bash, and its hand-off to nu (nushell.nix) only fires
    # at SHLVL 1, which a tmux pane never is.
    shell = lib.getExe config.programs.nushell.package;
    extraConfig = ''
      # Truecolor and modified keys (Shift+Enter etc.) from the outer terminal.
      # Ghostty speaks modifyOtherKeys; kitty doesn't, so it sends CSI u itself
      # (see the shift+enter map in terminals.nix).
      set -as terminal-features 'xterm*:RGB:extkeys'
      # Undercurl/coloured underlines and OSC 8 links; kitty supports both.
      set -as terminal-features 'xterm*:usstyle:hyperlinks'
      # Forward focus in/out to panes (nvim FocusGained/autoread).
      set -g focus-events on
      # Claude Code drops to 256 colours under $TMUX unless told truecolor
      # passes through, which the RGB feature above makes true.
      set-environment -g CLAUDE_CODE_TMUX_TRUECOLOR 1
      # A Claude started in a pane connects to the nvim open on the same
      # directory by itself (no /ide needed).
      set-environment -g CLAUDE_CODE_AUTO_CONNECT_IDE 1
      set -s extended-keys on
      set -s extended-keys-format csi-u

      # Let kitty graphics (kitten icat, fastfetch) reach the outer terminal.
      set -g allow-passthrough on

      # kitty keys its tmux-only bindings off this title prefix.
      set -g set-titles on
      set -g set-titles-string 'tmux #S:#W'

      # Ctrl-h/j/k/l cross between nvim splits and tmux panes (vim-tmux-navigator
      # on the nvim side). No wrapping: with no pane that way, or in a program
      # that uses the key itself, the key goes to the program.
      ${binds}

      # Same palette and shape as lualine: transparent bar, coloured blocks
      # with dark text, no separators.
      set -g status-position bottom
      set -g status-style 'bg=default,fg=${colors.base05}'
      # nvim (vim-tpipeline) writes its status line to these two files and hides
      # its own, so one bar serves both; they are empty when nvim is not focused.
      set -g status-left-length 99
      set -g status-right-length 99
      set -g status-left '#[bg=${colors.base0D},fg=${colors.base00},bold] #S #[default] #(cat #{socket_path}-\#{session_id}-vimbridge)'
      set -g status-right '#(cat #{socket_path}-\#{session_id}-vimbridge-R)'
      set -g status-justify absolute-centre
      set -g window-status-format ' #I #W '
      set -g window-status-current-format '#[fg=${colors.base0D},bold] #I #W '
      set -g window-status-separator ""
      set -g window-status-style 'fg=${colors.base04}'
      set -g pane-border-style 'fg=${colors.base02}'
      set -g pane-active-border-style 'fg=${colors.base0D}'
      set -g message-style 'bg=default,fg=${colors.base0D}'
    '';
  };
  # Running servers keep the config they started with; load the new one into
  # each so a rebuild takes effect without restarting tmux. Servers that are
  # gone or unreachable are skipped silently.
  home.activation.reloadTmux = lib.hm.dag.entryAfter ["linkGeneration"] ''
    tmux=${lib.getExe config.programs.tmux.package}
    for dir in "''${TMUX_TMPDIR:-}" "''${XDG_RUNTIME_DIR:-}" /tmp; do
      [ -n "$dir" ] && [ -d "$dir" ] || continue
      for sock in "$dir/tmux-$(id -u)"/*; do
        [ -S "$sock" ] || continue
        "$tmux" -S "$sock" has-session >/dev/null 2>&1 || continue
        run "$tmux" -S "$sock" source-file ${config.xdg.configFile."tmux/tmux.conf".source} >/dev/null 2>&1 || true
      done
    done
  '';
}
