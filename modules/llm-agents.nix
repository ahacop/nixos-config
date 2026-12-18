{ inputs, ... }:
let
  # Single source of truth for the LLM agent CLIs pulled from the numtide
  # llm-agents flake. The home-manager part below installs them, and the
  # Makefile reads the llmAgents output below to check versions, so the list
  # lives in exactly one place.
  llmAgentNames = [
    "ccusage"
    "claude-code"
    "codex"
    "crit"
    "herdr"
    "hunk"
    "opencode2"
    "pi"
    "plannotator"
  ];
  llmAgentPkgs = inputs.llm-agents.packages;
in
{
  # Installs the CLIs for the user.
  flake.modules.homeManager.llm-agents =
    { pkgs, ... }:
    {
      home.packages = map (n: llmAgentPkgs.${pkgs.stdenv.hostPlatform.system}.${n}) llmAgentNames;
    };

  # Installed llm-agents CLIs as an attrset of package name -> main-program
  # (binary) name, e.g. { claude-code = "claude"; ... }, derived from
  # llmAgentNames via each package's meta.mainProgram, which is the same on
  # every system, so it is read from aarch64-linux. `make check-versions`
  # reads this to map packages to binaries and to know which packages to
  # look up upstream, so the tool list only lives in llmAgentNames above.
  flake.llmAgents = builtins.listToAttrs (
    map (n: {
      name = n;
      value = llmAgentPkgs.aarch64-linux.${n}.meta.mainProgram or n;
    }) llmAgentNames
  );
}
