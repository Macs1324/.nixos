{...}: {
  plugins = {
    rustaceanvim = {
      enable = true;
      # clippy when the project's toolchain has it, decided as the server
      # starts.
      settings.server.settings.__raw = "require('macs.languages').rust_settings";
    };
    crates = {
      enable = true;
      lazyLoad.settings.event = [
        {
          event = "BufRead";
          pattern = "Cargo.toml";
        }
      ];
    };
  };
  # A project's own rust-analyzer wins.
  dependencies.rust-analyzer.packageFallback = true;
}
