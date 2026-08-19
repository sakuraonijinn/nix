# mtkclient — MediaTek flashing/reverse-engineering toolchain (bkerler/mtkclient).
# Not present in nixpkgs, so vendored here as a Python derivation, pinned to a
# specific upstream commit. GUI (pyside6) and emulation extras are intentionally
# left out — this box is headless and only needs the `mtk` CLI.
# Import this module on any host that should expose `mtk`.
{ config, lib, pkgs, ... }:

{
  nixpkgs.overlays = [ (final: prev: {
    mtkclient = final.python3.pkgs.buildPythonPackage {
      pname = "mtkclient";
      version = "2.1.4";
      src = final.fetchFromGitHub {
        owner = "bkerler";
        repo = "mtkclient";
        rev = "0542a8729993000661e2325e838217ee754d1632";
        sha256 = "sha256-sl6u9HbJmUCuAeKhd1qwpceBqa88nekgpTVXvZ6Rd4o=";
      };
      pyproject = true;
      nativeBuildInputs = [ final.python3.pkgs.hatchling ];
      propagatedBuildInputs = with final.python3.pkgs; [
        pyusb
        pycryptodome
        pycryptodomex
        colorama
        pyserial
        tqdm
      ];
      # GUI deps (pyside6/shiboken6) and mfusepy are not needed for the
      # headless mtk CLI — skip the runtime dependency check.
      dontCheckRuntimeDeps = true;
      # mtkclient's wheel force-includes mtk.py/stage2.py/Tools/* into the
      # package namespace at build time; nothing to import-check at build.
      pythonImportsCheck = [ ];
    };
  }) ];
}
