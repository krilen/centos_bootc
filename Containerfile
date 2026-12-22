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


