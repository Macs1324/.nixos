# The Cucumber language server, missing from nixpkgs. The standalone server
# parses with tree-sitter's WebAssembly build, so the native tree-sitter
# bindings in its dependency tree are never loaded: install scripts are
# skipped, which also stops tree-sitter-cli downloading a binary.
{pkgs}:
pkgs.buildNpmPackage rec {
  pname = "cucumber-language-server";
  version = "1.7.0";

  src = pkgs.fetchFromGitHub {
    owner = "cucumber";
    repo = "language-server";
    rev = "v${version}";
    hash = "sha256-GGPajuy1pOidi7Ux+i7CfLjsRT7vsLQRj1IzTXBWPQY=";
  };

  npmDepsHash = "sha256-sjoj7OLZcvFf0g/6kjhWgt/bUNKbbvYqBszNDYHxf4A=";
  npmFlags = ["--ignore-scripts"];

  meta = {
    description = "Cucumber language server";
    homepage = "https://github.com/cucumber/language-server";
    license = pkgs.lib.licenses.mit;
    mainProgram = "cucumber-language-server";
  };
}
