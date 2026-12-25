{ pkgs, ... }:

let
    # nixpkgs' mcp-nixos pins `mcp = final.mcp_1` in its own package set (mcp v2
    # breaks fastmcp-slim), and that pin is what moves with every flake.lock
    # update. In the 27.05.2026 nixpkgs `mcp_1` is 1.30.0, which added an
    # `issuer` field to `OAuthClientInformationFull` (SEP-2352); fastmcp 3.4.7's
    # storage snapshot predates it, so its installCheck fails on
    #
    #   tests/server/auth/test_oauth_proxy_storage.py::TestOAuthProxyStorage::test_storage_data_structure
    #
    # (1 failed, 5787 passed) and with it the whole rebuild. Runtime is
    # unaffected (the extra key is `null` on every stored client), so disable
    # that one test rather than pinning mcp back. `mcp = final.mcp_1` has to be
    # repeated here: without it the overridden fastmcp resolves against stock
    # mcp v2 and evaluates as broken.
    #
    # Drop this whole `let` and go back to `${pkgs.mcp-nixos}/bin/mcp-nixos`
    # once nixpkgs bumps fastmcp or adds the test to its disabledTests.
    pythonPackages = pkgs.python3Packages.overrideScope (final: prev: {
        mcp = final.mcp_1;
        fastmcp = prev.fastmcp.overridePythonAttrs (old: {
            disabledTests = (old.disabledTests or [ ]) ++ [ "test_storage_data_structure" ];
        });
    });

    mcp-nixos = pkgs.mcp-nixos.override { python3Packages = pythonPackages; };
in {
    command = "${mcp-nixos}/bin/mcp-nixos";
}
