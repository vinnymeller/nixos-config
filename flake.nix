{
  description = "Vinny's NixOS Configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    nixpkgs-master.url = "github:NixOS/nixpkgs/master";

    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-25.05";

    wrapper-modules = {
      url = "github:BirdeeHub/nix-wrapper-modules";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    claude-plugins-official = {
      url = "github:anthropics/claude-plugins-official";
      flake = false;
    };

    # private; only used by claude-code-work (see overlays/agents)
    camoag-os = {
      url = "git+ssh://git@github.com/camoag/camoag-os";
      flake = false;
    };

    systems.url = "github:nix-systems/default";

    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/main";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        flake-compat.follows = "flake-compat";
      };
    };

    crane = {
      url = "github:ipetkov/crane";
    };

    flake-compat = {
      url = "github:edolstra/flake-compat";
      flake = false;
    };

    flake-parts.url = "github:hercules-ci/flake-parts";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        crane.follows = "crane";
        rust-overlay.follows = "rust-overlay";
      };
    };

    blueprint = {
      url = "github:numtide/blueprint";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
      };
    };

    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };
    ragenix = {
      url = "github:yaxitech/ragenix";
      inputs = {
        agenix.follows = "agenix";
        nixpkgs.follows = "nixpkgs";
        flake-utils.follows = "flake-utils";
        crane.follows = "crane";
        rust-overlay.follows = "rust-overlay";
      };
    };

    github-nix-ci = {
      url = "github:vinnymeller/github-nix-ci";
    };

    twm = {
      url = "github:vinnymeller/twm";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        flake-utils.follows = "flake-utils";
        rust-overlay.follows = "rust-overlay";
      };
    };

    neovim-nightly-overlay = {
      url = "github:nix-community/neovim-nightly-overlay";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        flake-parts.follows = "flake-parts";
      };
    };

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        flake-compat.follows = "flake-compat";
      };
    };

    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # use their nixpkgs to pull from cache
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs = {
        flake-parts.follows = "flake-parts";
        systems.follows = "systems";
      };
    };

    hyprland = {
      url = "github:hyprwm/Hyprland";
      inputs = {
        pre-commit-hooks.follows = "git-hooks";
      };
    };

    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      home-manager,
      systems,
      ...
    }:
    let
      inherit (self) outputs;
      inherit (nixpkgs) lib;

      mkPkgs =
        system:
        {
          config ? { },
          overlays ? [ ],
        }:
        import nixpkgs {
          localSystem = system;
          overlays = builtins.attrValues self.overlays ++ overlays;
          config = {
            allowUnfree = true;
          }
          // config;
        };

      vlib = import ./lib {
        lib = nixpkgs.lib;
        hmLib = home-manager.lib;
      };

      perSystem =
        f:
        let
          _results = lib.genAttrs (import systems) f;
          _outputs = builtins.attrNames (builtins.head (builtins.attrValues _results));
        in
        lib.genAttrs _outputs (name: lib.mapAttrs (_: systemResults: systemResults.${name}) _results);
    in
    {

      lib.vlib = vlib;

      overlays = import ./overlays { inherit inputs vlib; };

      nixosConfigurations = {
        vinnix = import ./hosts/vinnix {
          inherit inputs outputs;
          inherit (self.lib) vlib;
          pkgs = mkPkgs "x86_64-linux" { config.cudaSupport = true; };
        };
        vindows = import ./hosts/home-wsl {
          inherit inputs outputs;
          inherit (self.lib) vlib;
          pkgs = mkPkgs "x86_64-linux" { };
        };
      };

      homeConfigurations = {
        vinny = import ./hosts/camovinny {
          inherit inputs outputs;
          inherit (self.lib) vlib;
          # work laptop: everything that installs claude-code gets the work plugins
          pkgs = mkPkgs "aarch64-darwin" {
            overlays = [ (final: prev: { claude-code = final.claude-code-work; }) ];
          };
        };
        "vinny@mini" = import ./hosts/mini {
          inherit inputs outputs;
          inherit (self.lib) vlib;
          pkgs = mkPkgs "aarch64-darwin" { };
        };
      };
    }
    // perSystem (
      system:
      let
        pkgs = mkPkgs system { };
      in
      {
        formatter = pkgs.nixfmt-tree;
        packages = {
          inherit (pkgs)
            neovim
            claude-code
            claude-code-work
            claude-context-archive
            claude-intent-gate
            claude-intent-keeper
            ;
        };
        devShells = import ./shell.nix { inherit pkgs; };
        checks =
          lib.mapAttrs' (name: nixos: lib.nameValuePair "eval-${name}" nixos.config.system.build.toplevel) (
            lib.filterAttrs (_: nixos: nixos.pkgs.stdenv.hostPlatform.system == system) self.nixosConfigurations
          )
          // {
            claude-context-archive = import ./overlays/agents/contextArchiveTest.nix { inherit pkgs; };
            claude-intent-gate = import ./overlays/agents/intentGateTest.nix { inherit pkgs; };
            tailnet-dns-sync = import ./pkgs/tailnet-dns-sync/test.nix { inherit pkgs; };
          }
          // lib.optionalAttrs (self.nixosConfigurations.vinnix.pkgs.stdenv.hostPlatform.system == system) {
            vinnix-caddy = import ./hosts/vinnix/caddyTest.nix {
              inherit pkgs;
              nixos = self.nixosConfigurations.vinnix;
            };
            vinnix-media-share = import ./hosts/vinnix/mediaShareTest.nix {
              inherit pkgs;
              nixos = self.nixosConfigurations.vinnix;
            };
            vinnix-wifi = import ./hosts/vinnix/wifiTest.nix {
              inherit pkgs;
              nixos = self.nixosConfigurations.vinnix;
            };
          };
      }
    );
}
