{
    pkgs, config, lib,
    ...
}: {
	nixpkgs.config.allowUnfree = true;

	environment.systemPackages = with pkgs; [ docker ];

	virtualisation.docker.enable = true;
	virtualisation.oci-containers.backend = "docker";

	# Enable NVIDIA Container Toolkit if NVIDIA drivers are installed
	hardware.nvidia-container-toolkit.enable =
		config.hardware.nvidia.datacenter.enable
		|| lib.elem "nvidia" config.services.xserver.videoDrivers;

	
	networking.firewall.trustedInterfaces = ["docker0"];
}