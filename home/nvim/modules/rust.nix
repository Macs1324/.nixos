{...}: {
  plugins = {
    rustaceanvim = {
      enable = true;
      settings.server.default_settings.rust-analyzer.check.command = "clippy";
    };
    crates.enable = true;
  };
  # A project's own rust-analyzer wins.
  dependencies.rust-analyzer.packageFallback = true;
}
