# Centos BootC

This is a small project on howto create a bootc image and installing it on a server and then
maintaining it once it has been deployed

There will be 3 machines involved in this project

- ws: A Fedora workstation (fc45) that runs the Qemu and the other virtual machines. This machine
	will create the container image and the disk image. Running Podman as the container software.

- bootc: The Centos 10 server (virtual) that will run from the bootc image this is the whole goal of
	this project.

- registry: A Centos 10 server (virtual) that will run the registry that will have the container 
	images. An updated container image will be placed here that the bootc machine can access it and
	upgrade itself. The registry itself is runing using Podman. 

Normally a git repository should be involved but in this case it is skipped. The production should
ia git repository with the Containerfile, config.toml, ... and all other needed files, information
and dependencies that the bootc requires to do it job. When git gets updated a new image should be
created in AWS or simulareand if it passes all tests is should be uploaded to the registry. The 
bootc can now manually or automatically be upgraded and after a mnaual reboot the new version should
be running on the bootc machine.

Both the Qemu and Podman is out of scope for this project it is assumed to be running.

In the below documentation I have not provide any IP addresses of my network, I have placed 
"...ip..." where an IP address should be used.

I choose /var/tmp becase I neede a space that would not interfear with anything else.

When building the container images and disk image sudo was used because of the default location that
podman images exists for root (/var/lib/containers/storage) and building the qcow2 disk image worked
best with root. You could use a regulare user but that would require a differnet approch and ... 


## Start

- Create the project: 

		user@ws ~ $ cd /var/tmp
		user@ws tmp $ mkdir -p centos_bootc/{files/ssh,output}
		user@ws tmp $ cd centos_bootc
		user@ws centos_bootc $ touch .gitignore
		user@ws centos_bootc $ touch README.md 			# this file	
		user@ws centos_bootc $ config.toml
		user@ws centos_bootc $ tree -a .
		.
		├── Containerfile
		├── config.toml
		├── README.md
		├── .gitignore
		├── files/
		│   └── ssh/
		└── output/


## Build image

- Pull the image: 'sudo podman pull quay.io/centos-bootc/centos-bootc:stream10'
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

- Build the image: 'sudo podman build -f Containerfile -t localhost/centos-bootc:1.0'
- The image should now exists in the default image location for root

		user@ws centos-bootc $ sudo podman images
		REPOSITORY                            TAG              IMAGE ID      CREATED         SIZE
		localhost/centos-bootc                1.0              d025d8bea7a9  45 minutes ago  1.74 GB
		...

## Create image

### Prepair ssh

- Create a new ssh key for this specific image: 
	'ssh-keygen -t ed25519 -C "centos-bootc-admin" -f /tmp/bootc'

- Copy over the public key and other information to the config.toml file

		user@ws ~ $ sudo cat /tmp/bootc.pub 
		ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRsCbsnRyns8hC/7g2Sc+AKJh+muc8B/lKdmNgENNJA centos-bootc-admin

		Add the user, wheel group and public key to config.toml
		---
		[[customizations.user]]
		name = "admin"
		groups = ["wheel"]
		key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRsCbsnRyns8hC/7g2Sc+AKJh+muc8B/lKdmNgENNJA centos-bootc-admin"


### Create the qcow2 image

- Pull the bootc-build-image as root

		user@ws ~ $ sudo podman pull quay.io/centos-bootc/bootc-image-builder:latest'
	
- Build the qcow2 image

		user@ws ~ $ podman run \
			--rm \
			-it \
			--privileged \
			--pull=newer \
			--security-opt label=type:unconfined_t \
			-v "$(pwd)/config.toml:/config.toml:ro,Z" \
			-v "$(pwd)/output:/output:Z" \
			-v /var/lib/containers/storage:/var/lib/containers/storage \
			quay.io/centos-bootc/bootc-image-builder:latest \
			--type qcow2 \
			--config /config.toml \
			localhost/centos-bootc:1.0
		[/] Disk image building step
		[5 / 5] Pipeline qcow2 [---------------------------------->] 100.00%
		[2 / 2] Stage org.osbuild.qemu [-------------------------->] 100.00%

		Explain
		---
		- --privileged	Allows the builder to perform disk operations
		- --type qcow2	Creates a QEMU disk
		- --config	Applies our SSH user configuration
		- /output	Destination for the generated image

		In the output folder something gets added
		---
		- manifest-qcow2.json
		- qcow/disk.qcow2 (>1GB)


## Install bootc server using qcow2 disk image

In virt-manager import the "disk.qcow2" sidk image set 2 CPUs and 4GB of memory and add any network 
preference, currenly it will use DHCP to get an IP address.

Boot it and you should be able to loin to using the private key

	user@ws centos-bootc $ ssh -i /tmp/bootc admin@...ip...

We are able to login but there is a major issue the admin user can not become root. This needs to
be fixed


### Fix sudo for root in bootc

Add the following to the Container file

	/var/tmp/centos_bootc/Containerfile
	---
	...
	# Configure passwordless sudo for wheel members
	RUN echo '%wheel ALL=(ALL) NOPASSWD: ALL' \
		> /etc/sudoers.d/00-wheel-nopasswd \
		&& chmod 0440 /etc/sudoers.d/00-wheel-nopasswd \
		&& visudo -cf /etc/sudoers.d/00-wheel-nopasswd
	...

This makes sure that the users in the wheel group are able to become root.

Build a new container image

	user@ws centos-bootc $ podman build -f Containerfile -t localhost/centos-bootc:1.1

Build a new qcow2 disk image

	First lets save the old qcow2 disk image
	---
	user@ws centos-bootc $ cp output output1.0
	user@ws centos-bootc $ mkdir output
	user@ws centos-bootc $ podman run --rm -it \
		--privileged \
		--pull=newer \
		--security-opt label=type:unconfined_t \
		-v "$(pwd)/config.toml:/config.toml:ro,Z" \
		-v "$(pwd)/output:/output:Z" \
		-v /var/lib/containers/storage:/var/lib/containers/storage \
		quay.io/centos-bootc/bootc-image-builder:latest \
		--type qcow2 \ 
		--config /config.toml \
		localhost/centos-bootc:1.1
	...

Create a new machine in virt-manager by importing the new disk image in output

Now you should be able to connect to it and become root without any password

	user@ws centos-bootc $ ssh -i /tmp/bootc admin@...ip...
	[admin@localhost ~]$ sudo -i
	[root@localhost ~]# bootc status
	● Booted image: localhost/centos-bootc:1.1
		    Digest: sha256:c8015ae8ecf47378d04c427ff5a3ef84a034ebbc93b626d1ec1ddc192776afbd (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)


## Update bootc

The next part is to make sure that we can update the running bootc without the need to create a new
disk image and then reinstall it in virt-manager.


### Registry server

We need to setup a registry from where the bootc can download the updated container image. The
registry will be setup in the registry machine.

Start the container

	admin@registry ~ $ sudo podman run -d \
		--hostname bootc-registry \
		--name bootc-registry \
		--restart always \
		-p 5000:5000 \
		-v /var/lib/bootc-registry:/var/lib/registry:Z 
		docker.io/library/registry:2

Verify that the running registry can be accessed, on the registry machine

	Testing from localhost (registry machine)
	---
	user@registry centos-bootc $ curl http://localhost:5000/v2/
	{}

	Explain
	---
	The awnser should be an empty JSON if we can connect
	Otherwise we would get a "Failed to connect ..."

The next step is to verify it from bootc machine and using the IP of the registry server

	admin@localhost ~ $ curl http://...ip...:5000/v2/
	curl: (7) Failed to connect to ...ip...:5000 after 0 ms: Could not connect to server	

A port on the firewall on the registry machines needs to be open

	What zone are we currently using
	---
	admin@centos ~ $ sudo firewall-cmd --get-active-zones
	public (default)
	  interfaces: enp1s0
	trusted
	  sources: 10.88.0.0/16

	Open port 5000 in the public zone
	---
	admin@registry ~ $ sudo firewall-cmd --zone=public --add-port=5000/tcp
	success

Now we can test again from the bootc machine

	admin@localhost ~ $ curl http://...ip...:5000/v2/
	{}

It works lets make the firewall change permanent 

	admin@registry ~ $ sudo firewall-cmd --runtime-to-permanent 
	success


### Add registry server to container image

Add to the following file to the project 
"files/etc/containers/registries.conf.d/bootc-registry.conf"

Add the following information to it

	[[registry]]
	location = "...ip...:5000"
	insecure = true

The new file needs to be added to the Containerfile to make sure it gets added at the build.

	Containerfile
	---
	...
	# Registry access
	COPY files/etc/containers/registries.conf.d/bootc-registry.conf /etc/containers/registries.conf.d/bootc-registry.conf
	...

We also should use a better hostname for bootc then localhost

	Add to the Container file the following
	---
	# Set the hostname
	RUN echo "centos-bootc" > /etc/hostname

Now the container image needs to be rebuilt with the new information

	user@ws centos-bootc $ sudo podman build -f Containerfile -t localhost/centos-bootc:1.2	
	STEP 1/8: FROM quay.io/centos-bootc/centos-bootc:stream10
	...
	Successfully tagged localhost/centos-bootc:1.2

Verify that the new container image have the new file with the correct content

	user@ws centos-bootc $ sudo podman run --rm localhost/centos-bootc:1.2 \
  		cat /etc/containers/registries.conf.d/bootc-registry.conf
	[[registry]]
	location = "...ip...:5000"
	insecure = true

Now we need to make sure that the container image does have the correct registry name and not
localhost as the registry address.

	First we retag the container image
	---
	user@ws centos-bootc $ suto podman tag localhost/centos-bootc:1.2 \
		...ip...:5000/centos-bootc/server:1.2

The tag name have so far changes from 1.0 to 1.1 and now 1.2 this will not work in the future when
we want do do a simple upgrade of the bootc image and not a switch. Lets simple prepair for it now.

	Retag again
	---
	user@ws centos-bootc $ sudo podman tag ...ip...:5000/centos-bootc/server:1.2 \
	 ...ip...:5000/centos-bootc/server:stable

Both container imagers with the tag 1.2 and stable are the same container image they only have
different tags .


## Upload the container images to the registry server

Now we can upload both container images to the registry on the registry machine, no username or 
password is needed, we are using plain http with no security at all (--tls-verify=false).

	Container image with tag 1.2
	---
	user@ws centos_bootc # sudo podman push --tls-verify=false ...ip...:5000/centos-bootc/server:1.2
	  ...ip...:5000/centos-bootc/server:1.2
	Getting image source signatures
	Copying blob 80b827d155fa done   | 
	Copying blob 80b827d155fa done   | 
	...
	Writing manifest to image destination

	Container image with tag stable
	---
	user@ws centos_bootc # sudo podman push --tls-verify=false ...ip...:5000/centos-bootc/server:stable
	  ...ip...:5000/centos-bootc/server:stable
	Getting image source signatures
	Copying blob a9feefbab073 skipped: already exists  
	Copying blob eb6e904ca8be skipped: already exists  
	Copying blob 419eea676993 skipped: already exists
	...
	Writing manifest to image destination

Verify the upload to the registry server

	root@ws centos_bootc # curl http://...ip...:5000/v2/centos-bootc/server/tags/list
	{"name":"centos-bootc/server","tags":["1.2","stable"]}


## Update bootc server

We can if we want create a new qcow2 image using the "stable" (since both the container images with 
tag 1.2 and stable is the same) the container image and installing it as previously in a new
machine.

Or we could change our current running bootc image to use the new "stable" container image

	admin@centos-bootc ~ $ sudo bootc status
	● Booted image: localhost/centos-bootc:1.1
		    Digest: sha256:c8015ae8ecf47378d04c427ff5a3ef84a034ebbc93b626d1ec1ddc192776afbd (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)


First we need to create the same directory that contains the registry information in the currect
bootc machine version 1.1 that is currently running does not have that information. It can simply
be addded not that we are able to become root or use sudo.

	Create "/etc/containers/registries.conf.d/bootc-registry.conf" 
	and add the same content as before
	---
	admin@centos-bootc ~ $ sudo tee /etc/containers/registries.conf.d/bootc-registry.conf <<'EOF'
	[[registry]]
	location = "...ip...:5000"
	insecure = true
	EOF

	Verify
	---
	admin@centos-bootc ~ $ sudo cat /etc/containers/registries.conf.d/bootc-registry.conf
	[[registry]]
	location = "...ip...:5000"
	insecure = true

First lets switch to the "1.2" version before we go to the "stable" version.

	Using 'bootc switch ...' we are able to switch to a different container image and it becomes
	staged, ready for intstallation
	---
	admin@centos-bootc ~ $ sudo bootc switch ...ip...:5000/centos-bootc/server:1.2
	layers already present: 70; layers needed: 1 (258 bytes)
	Fetched layers: 258 B in 0 seconds (647 Bs)
	  Deploying: done (1 second)
	Queued for next boot: ...ip...:5000/centos-bootc/server:1.2
	  Version: 10
	  Digest: sha256:27f479d36e886872089773c470ae46f89241f3790e48183a5a12300c47e927be

Verify that the "1.2" version is staged

	admin@centos-bootc ~ $ sudo bootc status
	  Staged image:  ...ip...:5000/centos-bootc/server:1.2
		    Digest: sha256:27f479d36e886872089773c470ae46f89241f3790e48183a5a12300c47e927be (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	● Booted image: localhost/centos-bootc:1.1
		    Digest: sha256:c8015ae8ecf47378d04c427ff5a3ef84a034ebbc93b626d1ec1ddc192776afbd (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	Explain
	---
	Current version used: "Booted image: localhost/centos-bootc:1.1"
	Staged version: Staged image: "...ip...:5000/centos-bootc/server:1.2"

To update to the new version simply reboot the bootc and the staged image should be installed.

	admin@centos-bootc ~ $ systemctl reboot

The ssh will disconnect and you can later connect again and not be able to verify that the bootc
container has been upgraded and is being used.

	admin@centos-bootc ~ $ sudo bootc status
	● Booted image: ...ip...:5000/centos-bootc/server:1.2
		    Digest: sha256:27f479d36e886872089773c470ae46f89241f3790e48183a5a12300c47e927be (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	  Rollback image: localhost/centos-bootc:1.1
		      Digest: sha256:c8015ae8ecf47378d04c427ff5a3ef84a034ebbc93b626d1ec1ddc192776afbd (amd64)
		     Version: 10 (2026-11-13T22:09:41Z)

	Explain
	---
	Current version used: "Booted image: ...ip...:5000/centos-bootc/server:1.2"
	Rollback image, the old version: "Rollback image: localhost/centos-bootc:1.1"


### Upgrade to stable version

Lets switch and upgrade to the "stable" version

	admin@centos-bootc ~ $ sudo bootc switch ...ip...:5000/centos-bootc/server:stable
	layers already present: 68; layers needed: 4 (34.1 MB)
	Fetched layers: 32.53 MiB in 1 second (26.25 MiB/s)
	  Deploying: done (2 seconds)
	  Queued for next boot: ...ip...:5000/centos-bootc/server:stable
	  Version: 10
	  Digest: sha256:1c0d68d6e9b5730ddf6db15f701547d12a0a8c3795ebc5c0699bc79213a49408
	admin@centos-bootc ~ $ sudo bootc status
	  Staged image: ...ip...:5000/centos-bootc/server:stable
		    Digest: sha256:1c0d68d6e9b5730ddf6db15f701547d12a0a8c3795ebc5c0699bc79213a49408 (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	● Booted image: ...ip...:5000/centos-bootc/server:1.2
		    Digest: sha256:27f479d36e886872089773c470ae46f89241f3790e48183a5a12300c47e927be (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	  Rollback image: localhost/centos-bootc:1.1
		      Digest: sha256:c8015ae8ecf47378d04c427ff5a3ef84a034ebbc93b626d1ec1ddc192776afbd (amd64)
		     Version: 10 (2026-11-13T22:09:41Z)
	admin@bootc ~ $ sudo systemctl reboot

	Verify after reconnecting ssh
	---
	admin@centos-bootc ~ $ sudo bootc status
	● Booted image: ...ip...:5000/centos-bootc/server:stable
		    Digest: sha256:1c0d68d6e9b5730ddf6db15f701547d12a0a8c3795ebc5c0699bc79213a49408 (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	  Rollback image: ...ip...:5000/centos-bootc/server:1.2
		      Digest: sha256:27f479d36e886872089773c470ae46f89241f3790e48183a5a12300c47e927be (amd64)
		     Version: 10 (2026-11-13T22:09:41Z)


### Update the container image now only the "stable" version

Lets add 'htop' to our container

	Add the following lines to the Containerfile
	---
	RUN dnf -y install epel-release 
	RUN dnf -y install htop

	Build the container image
	---
	admin@ws centos_bootc # sudo podman build -f Containerfile -t localhost/centos-bootc:stable
	STEP 1/11: FROM quay.io/centos-bootc/centos-bootc:stream10
	...
	Successfully tagged localhost/centos-bootc:stable
	ca89d10cbc705977d4dec27a2b48e49e1e473943d0b0bca5cdc556c07f71be30

	Change the tag the container image
	---
	admin@ws centos_bootc # podman tag localhost/centos-bootc:stable ...ip...:5000/centos-bootc/server:stable

	Push it to the registry
	---
	podman push --tls-verify=false ...ip...:5000/centos-bootc/server:stable 
	Getting image source signatures
	Copying blob 61c28db6b9bc skipped: already exists
	...
	Copying config ca89d10cbc done   | 
	Writing manifest to image destination

Now the new container image have been placed in the registry machine

	What are we running in bootc
	---
	admin@centos-bootc ~ $ sudo bootc status
	● Booted image: ...ip...:5000/centos-bootc/server:stable
		    Digest: sha256:1c0d68d6e9b5730ddf6db15f701547d12a0a8c3795ebc5c0699bc79213a49408 (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	  Rollback image: ...ip...:5000/centos-bootc/server:1.2
		      Digest: sha256:27f479d36e886872089773c470ae46f89241f3790e48183a5a12300c47e927be (amd64)
		     Version: 10 (2026-11-13T22:09:41Z)


	What is waiting in the registry if we upgrade
	The 'curl' command below is very special, nothing that needs to be remembered
	---
	admin@centos-bootc ~ $ curl -sI -H 'Accept: application/vnd.oci.image.manifest.v1+json' http://...ip...:5000/v2/centos-bootc/server/manifests/stable | grep Docker-Content-Digest
	Docker-Content-Digest: sha256:46d450beda16232d321a56c54f62db94f19960619546806b0daf1655582cf6c5


Lets upgrade the stable version

	Before we upgrade lets see about 'htop'
	---
	admin@centos-bootc ~ $ htop
	-bash: htop: command not found
	admin@centos-bootc ~ $ sudo htop
	sudo: htop: command not found

	It seems no 'htop' command exists

	Upgrade, we can now upse the 'upgrade' option not the 'switch' option
	---
	admin@centos-bootc ~ $ sudo bootc upgrade
	layers already present: 69; layers needed: 5 (69.3 MB)
	Fetched layers: 66.05 MiB in 1 second (47.51 MiB/s)                                                                                                                                                                   Deploying: done (1 second)                                                                                                                                                                                        Pruned images: 1 (layers: 70, objsize: 39.3 kB)
	Queued for next boot: ...ip...:5000/centos-bootc/server:stable
	  Version: 10
	  Digest: sha256:46d450beda16232d321a56c54f62db94f19960619546806b0daf1655582cf6c5
	Total new layers: 73    Size: 1.0 GB
	Removed layers:   3     Size: 639 bytes
	Added layers:     5     Size: 69.3 MB

	What is waiting for us after the doing the upgrade and before the reboot when the container
	image gets switched to the new version of "stable"
	---
	admin@centos-bootc ~ $ sudo bootc status
	  Staged image: ...ip...:5000/centos-bootc/server:stable
		    Digest: sha256:46d450beda16232d321a56c54f62db94f19960619546806b0daf1655582cf6c5 (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	● Booted image: ...ip...:5000/centos-bootc/server:stable
		    Digest: sha256:1c0d68d6e9b5730ddf6db15f701547d12a0a8c3795ebc5c0699bc79213a49408 (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)
	 UpdateVersion: 10 (2026-11-13T22:09:41Z)
	  UpdateDigest: sha256:46d450beda16232d321a56c54f62db94f19960619546806b0daf1655582cf6c5

	  Rollback image: ...ip...:5000/centos-bootc/server:1.2
		      Digest: sha256:27f479d36e886872089773c470ae46f89241f3790e48183a5a12300c47e927be (amd64)
		     Version: 10 (2026-11-13T22:09:41Z)

	Reboot to finish the upgrade
	---
	admin@centos-bootc ~ $ sudo systemctl reboot

If wee look at the previous command where we looked in the registry we could see that
an image with the Digest: "sha256: 46d450beda16232d321a56c54f62db94f19960619546806b0daf1655582cf6c5"
was waiting for in the registry.

After we did the 'upgrade' command otion the latest "stable" version was fetched from the registry
it has the same Digest: "sha256:46d450beda16232d321a56c54f62db94f19960619546806b0daf1655582cf6c5"
that was waiting for us.

After the reboot the upgrade has been completed

	Lets see after the upgrade
	---
	admin@bootc $ sudo bootc status
	● Booted image: ...ip...:5000/centos-bootc/server:stable
		    Digest: sha256:46d450beda16232d321a56c54f62db94f19960619546806b0daf1655582cf6c5 (amd64)
		   Version: 10 (2026-11-13T22:09:41Z)

	  Rollback image: ...ip...:5000/centos-bootc/server:stable
		      Digest: sha256:1c0d68d6e9b5730ddf6db15f701547d12a0a8c3795ebc5c0699bc79213a49408 (amd64)
		     Version: 10 (2026-11-13T22:09:41Z)
	   UpdateVersion: 10 (2026-11-13T22:09:41Z)
		UpdateDigest: sha256:46d450beda16232d321a56c54f62db94f19960619546806b0daf1655582cf6c5

	'htop' is now installed
	---
	admin@bootc $ htop -V
	htop 3.3.0

And we can see thet the booted image have the same Digest as the one in the registry and that was
staged.





## Files

I may have missed something in the different files, this is how they look after ending this project

Containerfile

	FROM quay.io/centos-bootc/centos-bootc:stream10

	# Basic server administration tools
	RUN dnf -y install openssh-server openssh-clients vim-enhanced curl wget bash-completion bind-utils chrony qemu-guest-agent tmux && dnf clean all

	# Install htop
	RUN dnf -y install epel-release
	RUN dnf -y install htop

	# Enable services at boot
	RUN systemctl enable sshd.service \
		&& systemctl enable chronyd.service \
		&& systemctl enable qemu-guest-agent.service

	# Set the system timezone
	RUN ln -sf /usr/share/zoneinfo/Europe/Stockholm /etc/localtime

	# Set the hostname
	RUN echo "centos-bootc" > /etc/hostname

	# Configure passwordless sudo for wheel members
	RUN echo '%wheel ALL=(ALL) NOPASSWD: ALL' \
		> /etc/sudoers.d/00-wheel-nopasswd \
		&& chmod 0440 /etc/sudoers.d/00-wheel-nopasswd \
		&& visudo -cf /etc/sudoers.d/00-wheel-nopasswd

	# Registry access
	COPY files/etc/containers/registries.conf.d/bootc-registry.conf /etc/containers/registries.conf.d/bootc-registry.conf

	# Identify our custom image
	LABEL org.opencontainers.image.title="CentOS Stream 10 bootc server"
	LABEL org.opencontainers.image.description="My first custom CentOS bootc server"

config.taml

	[[customizations.user]]
	name = "admin"
	groups = ["wheel"]
	key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRsCbsnRyns8hC/7g2Sc+AKJh+muc8B/lKdmNgENNJA centos-bootc-admin"

files/etc/containers/registries.conf.d/bootc-registry.conf

	[[registry]]
	location = "...ip...:5000"
	insecure = true


