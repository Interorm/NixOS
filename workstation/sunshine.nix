# Sunshine game streaming (Moonlight host) on the workstation.
{
    ...
}: {
    services.sunshine = {
        enable = true;

        # Fake monitor on a free GPU output so streaming works with the real
        # display switched off.  The Radeon iGPU is blacklisted in
        # workstation/default.nix (amdgpu), so only the RTX 5090 registers
        # DRM connectors.  Check its free connector with
        #   for p in /sys/class/drm/card*-*/status; do
        #     c=$(basename "$(dirname "$p")")
        #     echo "${c#*-}: $(cat "$p")"
        #   done
        # and adjust here if the 5090 enumerates the outputs differently.
        virtualDisplay = {
            enable = true;
            connector = "DP-3";
        };
    };
}
