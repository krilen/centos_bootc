# Centos BootC

This is a small project on howto create a bootc image and installing it on a server and then
maintaining it.

This repo is the source.

Currently running Fedora 45 (using podman) and the server that I wish to install the bootc image
is on the same Fedora runing in qemu.

## Start

- Podman needs to be installed: 'dnf install podman -y'
- Create project: 'mkdir -p ~/centos_bootc/{files/ssh,output}'

		centos-bootc/
		├── Containerfile
		├── config.toml
		├── files/
		│   └── ssh/
		├── output/
		└── README.md




## Build image

- Pull the image: 'podman pull quay.io/centos-bootc/centos-bootc:stream10'
- Create the Containerfile.

		FROM quay.io/centos-bootc/centos-bootc:stream10

		# Basic server administration tools
		RUN dnf -y install openssh-server openssh-clients vim-enhanced curl wget bash-completion bind-utils chrony qemu-guest-agent && dnf clean all

		# Enable services at boot
		RUN systemctl enable sshd.service \
			&& systemctl enable chronyd.service \
			&& systemctl enable qemu-guest-agent.service

		# Set the system timezone
		RUN ln -sf /usr/share/zoneinfo/Europe/Stockholm /etc/localtime

		# Identify our custom image
		LABEL org.opencontainers.image.title="CentOS Stream 10 bootc server"
		LABEL org.opencontainers.image.description="My first custom CentOS bootc server"

	Some pointers

	- FROM defines the operating system we inherit.
	- RUN dnf install adds software to the operating system image.
	- systemctl enable configures services to start when the installed server boots.
	- LABEL adds useful image metadata.

- Build the image: 'podman build -f Containerfile -t localhost/centos-bootc:1.0'



## Create image






## Install server






## Update server

