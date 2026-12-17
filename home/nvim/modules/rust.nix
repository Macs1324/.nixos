{
  config,
  lib,
  ...
}: {
  plugins = {
    rustaceanvim = {
      enable = true;
      settings.server = {
        # clippy when the project's toolchain has it, decided as the server
        # starts.
        settings.__raw = "require('macs.languages').rust_settings";
        # A project's own rust-analyzer wins, but not a rustup proxy that has
        # none to run.
        cmd.__raw = "require('macs.languages').rust_analyzer_cmd(${
          lib.nixvim.toLuaObject (lib.getExe config.dependencies.rust-analyzer.package)
        })";
      };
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
  dependencies.rust-analyzer.packageFallback = true;
}
