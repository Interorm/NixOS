# Sunshine game streaming (Moonlight host) on the workstation.
{
    ...
}: {
    services.sunshine = {
        enable = true;

        # Fake monitor on a free GPU output so streaming works with the real
        # display switched off.  Check the free connector with
        #   for p in /sys/class/drm/*/status; do
        #     echo "$(basename "$(dirname "$p")"): $(cat "$p")"
        #   done
        # and adjust here if the GPU enumerates the outputs differently.
        virtualDisplay = {
            enable = true;
            connector = "DP-3";
        };
    };
}
